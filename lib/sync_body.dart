import 'dart:io';
import 'package:flutter/material.dart';
import 'package:img_syncer/storage/storage.dart';
import 'package:img_syncer/util.dart';
import 'package:path/path.dart';
import 'package:img_syncer/state_model.dart';
import 'package:provider/provider.dart';
import 'package:rxdart/rxdart.dart';
import 'package:img_syncer/choose_album_route.dart';
import 'package:img_syncer/setting_storage_route.dart';
import 'package:img_syncer/global.dart';
import 'package:img_syncer/settings_route.dart';
import 'package:img_syncer/background_sync_route.dart';
import 'package:img_syncer/design_tokens.dart';
import 'package:img_syncer/widgets/thumbnail_skeleton.dart';
import 'package:img_syncer/sync/background_runner.dart';
import 'package:img_syncer/notifications/local_notifier.dart';
import 'package:img_syncer/telegram_route.dart';
import 'package:img_syncer/telegram_service.dart';
import 'package:img_syncer/wdfotos_settings.dart';

export 'package:img_syncer/sync/background_runner.dart'
    show shouldSyncAsset;

class SyncBody extends StatefulWidget {
  const SyncBody({
    Key? key,
    required this.localFolder,
  }) : super(key: key);

  final String localFolder;

  @override
  SyncBodyState createState() => SyncBodyState();
}

class SyncBodyState extends State<SyncBody> {
  final ScrollController _scrollController = ScrollController();
  final _scrollSubject = PublishSubject<double>();

  @protected
  int pageSize = 20;
  Map<String, String> uploadFailedMap = {};
  bool syncing = false;
  double scrollOffset = 0;

  @override
  void initState() {
    super.initState();
    _scrollSubject.stream
        .debounceTime(const Duration(milliseconds: 150))
        .listen((scrollPosition) {
      if (_scrollController.position.pixels >=
          _scrollController.position.maxScrollExtent - 1500) {
        // loadMore();
      }
      setState(() {
        scrollOffset = scrollPosition;
      });
    });
    _scrollController.addListener(() {
      _scrollSubject.add(_scrollController.position.pixels);
    });
  }

  @override
  void didUpdateWidget(SyncBody oldWidget) {
    super.didUpdateWidget(oldWidget);
  }

  @override
  void dispose() {
    super.dispose();
    _scrollController.dispose();
    _scrollSubject.close();
  }

  // Flexible buttons: long labels (e.g. Spanish) wrap to two lines
  // instead of overflowing their half-screen button.
  Widget _settingButton(BuildContext ctx, IconData icon, String label,
      VoidCallback onPressed, bool left) {
    return Expanded(
      child: Container(
        height: 72,
        padding: EdgeInsets.fromLTRB(
            left ? AppSpacing.paddingStandard : AppSpacing.paddingSmall,
            AppSpacing.sm,
            left ? AppSpacing.paddingSmall : AppSpacing.paddingStandard,
            AppSpacing.sm),
        child: FilledButton.tonal(
          style: FilledButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadius.buttonFull),
            ),
          ),
          onPressed: onPressed,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 22),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  label,
                  maxLines: 2,
                  softWrap: true,
                  textAlign: TextAlign.center,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget settingRows(BuildContext ctx) {
    return Column(
      children: [
        Row(
          children: [
            _settingButton(ctx, Icons.folder_outlined, l10n.localFolder, () {
              Navigator.push(
                ctx,
                MaterialPageRoute(
                    builder: (context) => const ChooseAlbumRoute()),
              );
            }, true),
            _settingButton(ctx, Icons.cloud_outlined, l10n.cloudStorage, () {
              Navigator.push(
                  ctx,
                  MaterialPageRoute(
                    builder: (context) => const SettingStorageRoute(),
                  ));
            }, false),
          ],
        ),
        if (Platform.isIOS || Platform.isAndroid || isDebug)
          Row(
            children: [
              if (Platform.isAndroid || Platform.isIOS)
                _settingButton(ctx,
                    Icons.cloud_sync_outlined, l10n.backgroundSync, () {
                  Navigator.push(
                    ctx,
                    MaterialPageRoute(
                        builder: (context) =>
                            const BackgroundSyncSettingRoute()),
                  );
                }, true),
              _settingButton(ctx, Icons.settings_outlined, l10n.settings, () {
                Navigator.push(
                  ctx,
                  MaterialPageRoute(
                      builder: (context) => const SettingsRoute()),
                );
              }, false),
            ],
          ),
      ],
    );
  }

  void syncPhotos() async {
    stateModel.needStopSync = false;
    if (syncing) {
      return;
    }
    setState(() {
      syncing = true;
    });
    uploadFailedMap.clear();
    final Map<String, bool> uploadedIds = {};
    for (final id in stateModel.syncedIDs) {
      uploadedIds[id] = true;
    }
    final all = assetModel.localAssets;
    // Las subidas van siempre a la nube predeterminada.
    await WdFotosSettings.applyDefault();
    await keepScreenOn(true);
    if (WdFotosSettings.defaultStorage?.isTelegram ?? false) {
      // Predeterminada Telegram: solo lo nuevo según el histórico JSON.
      try {
        final result = await TelegramService.uploadAssets(
          all,
          onlyNew: true,
          shouldStop: () => stateModel.needStopSync,
          onProgress: (done, total, failed) {
            if (mounted) {
              stateModel.setSyncProgress(total, done, failed);
            }
            SyncNotifier.showProgress(done, total);
          },
        );
        await SyncNotifier.showComplete(result.uploaded, result.failed);
        SnackBarManager.showSnackBar(
            '${l10n.telegramDone}: ${result.uploaded} / ${result.skipped} / ${result.failed}');
        await refreshUnsynchronizedPhotos();
      } catch (e) {
        SnackBarManager.showSnackBar(telegramErrorText(e));
      } finally {
        await keepScreenOn(false);
        if (mounted) {
          setState(() {
            syncing = false;
          });
        }
        stateModel.setSyncProgress(0, 0, 0);
      }
      return;
    }
    await runSyncOnce(
      storage: storageClient,
      assets: all,
      uploadedIds: uploadedIds,
      parallelCount: settingModel.parallelUploads,
      callbacks: SyncCallbacks(
        onProgress: (completed, total, failed) {
          if (mounted) {
            stateModel.setSyncProgress(total, completed, failed);
          }
          SyncNotifier.showProgress(completed, total);
        },
        onAssetFailed: (assetId, error) {
          if (mounted) {
            uploadFailedMap[assetId] = error;
          }
        },
      ),
      shouldStop: () => stateModel.needStopSync,
    );
    await keepScreenOn(false);
    await SyncNotifier.showComplete(
        stateModel.syncCompleted, stateModel.syncFailed);
    if (mounted) {
      setState(() {
        syncing = false;
      });
    }
    stateModel.setSyncProgress(0, 0, 0);
  }

  void stopSync() {
    stateModel.needStopSync = true;
  }

  Widget columnBuilder(BuildContext context, StateModel model, Widget? child) {
    final Map<String, bool> uploadedIds = {};
    for (final id in stateModel.syncedIDs) {
      uploadedIds[id] = true;
    }
    final all = assetModel.localAssets;
    List<Widget> listChildren = [];
    double currentScrollOffset = 0;
    for (var asset in all) {
      // columnBuilder 为同步函数，使用 localTitle 获取扩展名；
      // 若 localTitle 为空则扩展名为空字符串，filterTypeMap 不会匹配到空串，
      // 等效于跳过类型过滤（与原有行为一致）。
      final ext = asset.localTitle != null
          ? extension(asset.localTitle!)
          : '';
      if (!shouldSyncAsset(asset, asset.local!.id, uploadedIds, ext)) {
        continue;
      }
      final totalHeight = MediaQuery.of(context).size.height;
      bool needLoadThumbnail = false;
      if (currentScrollOffset > scrollOffset - (2 * totalHeight) &&
          currentScrollOffset < scrollOffset + (3 * totalHeight)) {
        needLoadThumbnail = true;
        if (!asset.loadThumbnailFinished()) {
          asset.thumbnailDataAsync().then((value) {
            if (mounted) setState(() {});
          });
        }
        if (!asset.hasGotTitle()) {
          asset.getLocalFile().then((value) {
            if (mounted) setState(() {});
          });
        }
      }
      Widget child = ListTile(
        leading: SizedBox(
          width: 60,
          height: 60,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(AppRadius.small),
            child: needLoadThumbnail && asset.loadThumbnailFinished()
                ? Image(image: asset.thumbnailProvider(), fit: BoxFit.cover)
                : ThumbnailSkeleton(width: 60, height: 60),
          ),
        ),
        title: needLoadThumbnail
            ? FutureBuilder(
                future: asset.name(),
                builder: (context, name) => Text(
                  name.data ?? "",
                  overflow: TextOverflow.ellipsis,
                ),
              )
            : null,
        subtitle: needLoadThumbnail
            ? Consumer<StateModel>(
                builder: (context, stateModel, child) {
                  final percent = stateModel.getUploadPercent(asset.local!.id);
                  if (percent > 0) {
                    return Container(
                      padding: const EdgeInsets.fromLTRB(0, 0, 10, 0),
                      child: LinearProgressIndicator(value: percent),
                    );
                  }
                  if (!stateModel.syncedIDs.contains(asset.local!.id)) {
                    if (uploadFailedMap.containsKey(asset.local!.id)) {
                      return Text(
                        "${l10n.uploadFailed}: ${uploadFailedMap[asset.local!.id]}",
                        style: TextStyle(
                            color: Theme.of(context).colorScheme.error),
                      );
                    }
                    return Text(l10n.notUploaded,
                        style: TextStyle(
                            color: Theme.of(context).colorScheme.secondary));
                  }
                  return Text(
                    l10n.uploaded,
                    style: TextStyle(
                        color: Theme.of(context).colorScheme.primary),
                  );
                },
              )
            : Container(),
      );
      listChildren.add(child);
      currentScrollOffset += 72; // ListTile's height
    }
    return Scaffold(
      appBar: AppBar(
        title: Align(
          alignment: Alignment.centerLeft,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              l10n.cloudSync,
              maxLines: 1,
              softWrap: false,
              style: Theme.of(context).textTheme.headlineMedium,
            ),
          ),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.settings_outlined),
            tooltip: l10n.syncSettings,
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                    builder: (context) => const SettingsRoute()),
              );
            },
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(0, 0, AppSpacing.xs, AppSpacing.xs),
            alignment: Alignment.bottomRight,
            constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.5),
            child: Text(
              syncing
                  ? "${stateModel.syncCompleted}/${stateModel.syncTotal} (${(stateModel.syncPercent * 100).toInt()}%)"
                  : "${listChildren.length} ${l10n.notSync}",
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.end,
              style: TextStyle(
                  color:
                      Theme.of(context).colorScheme.secondary.withAlpha(172)),
            ),
          ),
        ],
      ),
      floatingActionButton: Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          FloatingActionButton(
            heroTag: "refresh",
            tooltip: l10n.refreshUnsynchronizedPhotos,
            elevation: 2,
            onPressed: () => syncing ||
                    model.refreshingUnsynchronized ||
                    model.isDownloading() ||
                    model.isUploading()
                ? null
                : refreshUnsynchronized(),
            child: model.refreshingUnsynchronized
                ? CircularProgress()
                : const Icon(Icons.refresh),
          ),
          Container(
            padding: const EdgeInsets.only(left: AppSpacing.md),
            child: FloatingActionButton.extended(
                heroTag: "sync",
                elevation: 2,
                onPressed: () {
                  if (!settingModel.isRemoteStorageSetted) {
                    Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (context) => const SettingStorageRoute(),
                        ));
                    return;
                  }
                  if (syncing ||
                      model.refreshingUnsynchronized ||
                      model.isDownloading() ||
                      model.isUploading()) {
                    stopSync();
                  } else {
                    syncPhotos();
                  }
                },
                icon: syncing ? CircularProgress() : const Icon(Icons.sync),
                label: Text(syncing ? l10n.stop : l10n.sync)),
          ),
        ],
      ),
      body: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          settingRows(context),
          Row(
            children: [
              Container(
                padding: const EdgeInsets.fromLTRB(AppSpacing.md, 0, AppSpacing.sm, 0),
                child: Text(
                  l10n.unsynchronizedPhotos,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
              const Flexible(
                child: Divider(
                  height: 10,
                  thickness: 1,
                  indent: 0,
                  endIndent: AppSpacing.md,
                ),
              ),
            ],
          ),
          if (!settingModel.isRemoteStorageSetted)
            Container(
              height: 250,
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xl),
              child: Center(
                heightFactor: 10,
                child: Text(l10n.setRemoteStroage,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant)),
              ),
            ),
          model.refreshingUnsynchronized && listChildren.isEmpty
              ? Container(
                  height: 250,
                  padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xl),
                  child: Center(
                    heightFactor: 10,
                    child: Text(l10n.refreshingPleaseWait,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: Theme.of(context).colorScheme.onSurfaceVariant)),
                  ),
                )
              : Flexible(
                  child: ListView(
                  controller: _scrollController,
                  children: listChildren,
                )),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<StateModel>(
      builder: columnBuilder,
    );
  }

  Widget CircularProgress() {
    final cs = Theme.of(this.context).colorScheme;
    return SizedBox(
      height: 20,
      width: 20,
      child: CircularProgressIndicator(
        valueColor: AlwaysStoppedAnimation<Color>(cs.onPrimary),
        strokeWidth: 2,
      ),
    );
  }

  Future<void> refreshUnsynchronized() async {
    await WdFotosSettings.applyDefault();
    if (!settingModel.isRemoteStorageSetted) {
      stateModel.setSyncedPhotos([]);
      return;
    }
    uploadFailedMap.clear();
    await refreshUnsynchronizedPhotos();
  }
}
