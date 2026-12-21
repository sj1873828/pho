import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:img_syncer/design_tokens.dart';
import 'package:img_syncer/proto/img_syncer.pb.dart';
import 'package:img_syncer/state_model.dart';
import 'package:img_syncer/storage/storage.dart';
import 'package:img_syncer/util.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:img_syncer/gallery_viewer_route.dart';
import 'package:img_syncer/asset.dart';
import 'package:img_syncer/event_bus.dart';
import 'dart:async';
import 'package:rxdart/rxdart.dart';
import 'package:provider/provider.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';
import 'package:img_syncer/global.dart';
import 'package:path_provider/path_provider.dart';
import 'package:gal/gal.dart';
import 'package:img_syncer/choose_album_route.dart';
import 'package:img_syncer/setting_storage_route.dart';
import 'package:img_syncer/wdfotos_settings.dart';
import 'package:img_syncer/wdfotos_icon.dart';
import 'package:img_syncer/wdfotos_data.dart';
import 'package:img_syncer/swipe_route.dart';
import 'package:img_syncer/telegram_route.dart';
import 'package:img_syncer/telegram_service.dart';
import 'package:img_syncer/widgets/thumbnail_skeleton.dart';
import 'package:shared_preferences/shared_preferences.dart';

class GalleryBody extends StatefulWidget {
  GalleryBody({
    Key? key,
    required this.useLocal,
    this.showAppBar = true,
    this.width,
  }) : super(key: key);
  final bool useLocal;
  bool showAppBar = true;
  double? width;

  @override
  GalleryBodyState createState() => GalleryBodyState();
}

enum LocateType { year, month, day }

class LocateInfo {
  LocateInfo({
    this.location = 0,
    this.count = 0,
  });
  double location;
  int count;
}

class GalleryBodyState extends State<GalleryBody>
    with AutomaticKeepAliveClientMixin {
  bool _showToTopBtn = false;
  @override
  bool get wantKeepAlive => true;
  final ScrollController _scrollController = ScrollController();
  final _scrollSubject = PublishSubject<double>();
  int columCount = 4;
  double scrollOffset = 0;
  double maxScrollOffset = 0;
  bool dragging = false;

  final Map<int, bool> _selectedIndices = {};

  final GlobalKey<RefreshIndicatorState> _refreshIndicatorKey =
      GlobalKey<RefreshIndicatorState>();
  PersistentBottomSheetController? _bottomSheetController;

  Map<DateTime, LocateInfo> _dateLocateMap = {};
  LocateType _locateType = LocateType.month;

  double locaterOffset = 0;
  String? _storageTag; // carpeta elegida en las etiquetas (solo Local)
  // Fuente elegida en Nube: null = automática. Causa de que Ángel no
  // viera lo subido a Telegram en 1.0.4: el histórico solo se mostraba
  // si Telegram era la nube de visionado o la predeterminada; si su
  // nube era otra, no había forma de llegar. Ahora, si Telegram está
  // configurado, Nube ofrece selector [nube actual | Telegram].
  bool? _showTelegramCloud;
  bool get _telegramCloudActive =>
      !widget.useLocal &&
      WdFotosSettings.telegramConfigured &&
      (_showTelegramCloud ??
          ((WdFotosSettings.viewStorage?.isTelegram ?? false) ||
              (WdFotosSettings.defaultStorage?.isTelegram ?? false)));

  /// Carpeta del dispositivo de una foto local (p. ej. DCIM/Camera).
  String _folderOf(Asset a) {
    var rel = (a.local?.relativePath ?? '').trim();
    while (rel.endsWith('/')) {
      rel = rel.substring(0, rel.length - 1);
    }
    if (rel.isNotEmpty) return rel;
    final path = a.localFile?.path;
    if (path != null && path.contains('/')) {
      final parts = path.split('/');
      if (parts.length >= 2) return parts[parts.length - 2];
    }
    return settingModel.localFolder;
  }

  bool _isVisible(Asset a) {
    if (settingModel.onlyEncrypted) {
      if (!a.isEncrypted) return false;
    } else if (a.isEncrypted && !settingModel.showEncryptedAlways) {
      return false;
    }
    if (widget.useLocal &&
        settingModel.showStorageTags &&
        _storageTag != null &&
        _folderOf(a) != _storageTag) {
      return false;
    }
    return true;
  }

  @override
  void initState() {
    super.initState();
    _scrollSubject.stream
        .debounceTime(const Duration(milliseconds: 150))
        .listen((scrollPosition) {
      if (_scrollController.position.pixels >=
          _scrollController.position.maxScrollExtent - 4000) {
        // getPhotos();
      }
      setState(() {
        scrollOffset = scrollPosition;
      });
    });
    _scrollSubject.stream.listen((scrollPosition) {
      if (dragging) {
        return;
      }
      if (maxScrollOffset == 0 || maxScrollOffset < scrollPosition) {
        return;
      }
      final totalHeight = MediaQuery.of(context).size.height;
      final paddingTop = MediaQuery.of(context).padding.top + 70;
      const paddingBottom = 130;
      // final paddingBottom = MediaQuery.of(context).padding.bottom + 67;
      final avaliabileHeight = totalHeight - paddingBottom - paddingTop;
      if ((locaterOffset -
                  (paddingTop +
                      (scrollPosition / maxScrollOffset) * avaliabileHeight))
              .abs() <
          5) {
        return;
      }
      setState(() {
        locaterOffset =
            paddingTop + (scrollPosition / maxScrollOffset) * avaliabileHeight;
      });
    });
    _scrollController.addListener(() {
      _scrollSubject.add(_scrollController.position.pixels);
      if (_scrollController.offset > 1000 && !_showToTopBtn) {
        setState(() {
          _showToTopBtn = true;
        });
      } else if (_scrollController.offset <= 1000 && _showToTopBtn) {
        setState(() {
          _showToTopBtn = false;
        });
      }
    });
    columCount = _columns;
    if (settingModel.isTvMode && columCount < 6) columCount = 6;
    settingModel.addListener(_onSettingChanged);
  }

  int get _columns => widget.useLocal
      ? settingModel.localColumns
      : settingModel.cloudColumns;

  void _onSettingChanged() {
    final target = settingModel.isTvMode && _columns < 6 ? 6 : _columns;
    if (!settingModel.showStorageTags && _storageTag != null) {
      _storageTag = null;
    }
    if (mounted) setState(() {});
    if (target != columCount) {
      _scrollController.animateTo(
        0,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeInOut,
      );
      setState(() {
        columCount = target;
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final paddingTop = MediaQuery.of(context).padding.top + 70;
    if (locaterOffset < paddingTop) {
      setState(() {
        locaterOffset = paddingTop;
      });
    }
  }

  @override
  void dispose() {
    settingModel.removeListener(_onSettingChanged);
    super.dispose();
    _scrollController.dispose();
    _scrollSubject.close();
  }

  void _scrollToTop() {
    _scrollController.animateTo(
      0,
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeInOut,
    );
  }

  bool _isRefreshing = false;
  Future<void> refresh() async {
    if (stateModel.isDownloading() || stateModel.isUploading()) {
      return;
    }
    if (_isRefreshing) {
      return;
    }
    _isRefreshing = true;
    if (widget.useLocal) {
      assetModel.refreshLocal(false);
    } else if (_telegramCloudActive) {
      // Histórico local siempre, con o sin réplica WebDAV.
      await TelegramService.refreshDb();
      if (mounted) setState(() {});
    } else {
      await WdFotosSettings.applyView();
      assetModel.refreshRemote(false);
    }
    _isRefreshing = false;
  }

  void toggleSelection(int index) {
    if (_selectedIndices[index] == null) {
      _selectedIndices[index] = true;
    } else {
      _selectedIndices[index] = !_selectedIndices[index]!;
    }
    updateSelection();
  }

  void updateSelection() {
    var hasSelected = false;
    _selectedIndices.forEach((key, value) {
      if (value) {
        hasSelected = true;
      }
    });
    stateModel.setSelectionMode(hasSelected);
    setState(() {});

    if (!hasSelected && _bottomSheetController != null) {
      _bottomSheetController?.close(); // 关闭BottomSheet
      _bottomSheetController = null;
    } else {
      if (hasSelected && _bottomSheetController == null) {
        _showBottomSheet(context); // 显示BottomSheet
      }
    }
    setState(() {});
  }

  void clearSelection() {
    _selectedIndices.clear();
    stateModel.setSelectionMode(false);
    // Anular antes de cerrar: el future `closed` de la hoja llama a
    // clearSelection y, si el controlador seguía puesto, la barra
    // de acciones quedaba visible para siempre sobre las pestañas.
    final controller = _bottomSheetController;
    _bottomSheetController = null;
    controller?.close();
    if (mounted) setState(() {});
  }

  void _showDeleteDialog(BuildContext context) {
    showDialog<String>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: Text(l10n.deleteThisPhotos),
        content: Text(l10n.cantBeUndone),
        actions: <Widget>[
          TextButton(
            onPressed: () {
              var toDelete = <Asset>[];
              try {
                final all = widget.useLocal
                    ? assetModel.localAssets
                    : assetModel.remoteAssets;
                _selectedIndices.forEach((key, value) async {
                  if (value) {
                    toDelete.add(all[key]);
                  }
                });
                if (widget.useLocal) {
                  PhotoManager.editor
                      .deleteWithIds(toDelete.map((e) => e.local!.id).toList())
                      .then((value) {
                    for (var asset in toDelete) {
                      assetModel.removeLocalAsset(asset);
                    }
                  });
                } else {
                  storage.cli
                      .delete(DeleteRequest(
                    paths: toDelete.map((e) => e.remote!.path).toList(),
                  ))
                      .then((rsp) async {
                    for (var asset in toDelete) {
                      assetModel.removeRemoteAsset(asset);
                      final id = await findLocalIDByAsset(asset);
                      if (id != null) {
                        stateModel.removeSyncedPhotos([id]);
                      }
                    }
                    stateModel.saveSyncedIDs();
                  });
                }
              } catch (e) {
                SnackBarManager.showSnackBar(e.toString());
              }
              SnackBarManager.showSnackBar(
                  '${l10n.delete} ${toDelete.length} ${l10n.photos}.');
              clearSelection();
              setState(() {});
              Navigator.of(context).pop();
            },
            child: Text(l10n.yes),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(l10n.cancel),
          ),
        ],
      ),
    );
  }

  void _shareAsset() async {
    if (!stateModel.isSelectionMode) {
      return;
    }
    final all =
        widget.useLocal ? assetModel.localAssets : assetModel.remoteAssets;
    final assets = <Asset>[];
    _selectedIndices.forEach((key, isSelected) {
      if (isSelected) {
        assets.add(all[key]);
      }
    });
    List<XFile> xfiles = [];
    for (var asset in assets) {
      final tempFilePath = await asset.downloadToTmpFilePath();
      xfiles.add(XFile(tempFilePath,
          name: await asset.originName(), mimeType: await asset.mimeType()));
    }
    clearSelection();
    Share.shareXFiles(xfiles);
  }

  void downloadSelected() async {
    if (widget.useLocal || !stateModel.isSelectionMode) {
      return;
    }
    if (!isDesktop() && settingModel.localFolderAbsPath == null) {
      SnackBarManager.showSnackBar(l10n.setLocalFirst);
      return;
    }
    final all =
        widget.useLocal ? assetModel.localAssets : assetModel.remoteAssets;
    final assets = <Asset>[];
    _selectedIndices.forEach((key, isSelected) {
      if (isSelected) {
        assets.add(all[key]);
      }
    });
    clearSelection();
    int count = 0;
    await keepScreenOn(true);
    try {
      String? path;
      if (isDesktop()) {
        path = await FilePicker.platform.getDirectoryPath();
        if (path == null) {
          return;
        }
      }
      for (var asset in assets) {
        Uint8List data;
        if (!asset.isVideo()) {
          data = await asset.imageDataAsync(reportProgress: true);
        } else {
          data = await asset.remote!.imageData();
        }
        final name = await asset.originName();
        if (Platform.isAndroid) {
          String absPath = '${settingModel.localFolderAbsPath}/$name';
          final file = File(absPath);
          if (file.existsSync()) {
            throw Exception("$name already exists, skip download.");
          }
          await file.writeAsBytes(data);
          await file.setLastModified(asset.dateCreated());
          await scanFile(absPath);
        } else if (Platform.isIOS) {
          var appDocDir = await getTemporaryDirectory();
          String savePath = "${appDocDir.path}/$name";
          final file = File(savePath);
          // if (file.existsSync()) {
          //   throw Exception("$name already exists, skip download.");
          // }
          await file.writeAsBytes(data);
          await file.setLastModified(asset.dateCreated());
          await Gal.putImage(savePath);
        } else if (isDesktop()) {
          String absPath = '$path/$name';
          final file = File(absPath);
          await file.writeAsBytes(data);
        }
        count++;
      }
      SnackBarManager.showSnackBar(
          "${l10n.download} $count ${l10n.photos}${Platform.isIOS ? "\n${l10n.browseInRecents}" : ""}");
    } catch (e) {
      SnackBarManager.showSnackBar("${l10n.downloadFailed}: $e");
    } finally {
      await keepScreenOn(false);
    }
    eventBus.fire(LocalRefreshEvent(refreshUnSync: false));
  }

  List<Asset> _selectedAssets() {
    final all =
        widget.useLocal ? assetModel.localAssets : assetModel.remoteAssets;
    final assets = <Asset>[];
    _selectedIndices.forEach((key, isSelected) {
      if (isSelected && key >= 0 && key < all.length) {
        assets.add(all[key]);
      }
    });
    return assets;
  }

  /// «Subir a Telegram» de la selección (explícita: sube aunque ya
  /// conste en el histórico).
  Future<void> _uploadSelectedToTelegram() async {
    if (!widget.useLocal || !stateModel.isSelectionMode) return;
    final assets = _selectedAssets();
    clearSelection();
    await keepScreenOn(true);
    try {
      final result = await TelegramService.uploadAssets(assets);
      SnackBarManager.showSnackBar(
          '${l10n.telegramDone}: ${result.uploaded} / ${result.skipped} / ${result.failed}');
    } catch (e) {
      SnackBarManager.showSnackBar(telegramErrorText(e));
    } finally {
      await keepScreenOn(false);
    }
  }

  void uploadSelected() async {
    if (!widget.useLocal || !stateModel.isSelectionMode) {
      return;
    }
    if (WdFotosSettings.defaultStorage?.isTelegram ?? false) {
      // La predeterminada es Telegram: «Subir» va a Telegram, no a Go.
      await _uploadSelectedToTelegram();
      return;
    }
    if (!settingModel.isRemoteStorageSetted) {
      SnackBarManager.showSnackBar(l10n.storageNotSetted);
      if (_bottomSheetController == null && mounted) {
        _showBottomSheet(context);
      }
      return;
    }
    await keepScreenOn(true);
    final all =
        widget.useLocal ? assetModel.localAssets : assetModel.remoteAssets;
    final assets = <Asset>[];
    _selectedIndices.forEach((key, isSelected) {
      if (isSelected) {
        assets.add(all[key]);
      }
    });
    for (var asset in assets) {
      final entity = asset.local!;
      try {
        await storage.uploadAssetEntity(entity);
      } catch (e) {
        SnackBarManager.showSnackBar("${l10n.uploadFailed}: $e");
      }
    }
    await keepScreenOn(false);
    SnackBarManager.showSnackBar(
        "${l10n.successfullyUpload} ${assets.length} ${l10n.photos}");
    eventBus.fire(RemoteRefreshEvent(refreshUnSync: false));

    clearSelection();
  }

  /// Cifrar lo seleccionado (una o varias): activa el cifrado AES-256-GCM
  /// y sube desde Local. En Nube ya están subidas, así que solo avisa.
  Future<void> _encryptSelected() async {
    if (!stateModel.isSelectionMode) return;
    if (!widget.useLocal) {
      SnackBarManager.showSnackBar(l10n.encryptCloudHint);
      clearSelection();
      return;
    }
    if (!settingModel.isRemoteStorageSetted) {
      SnackBarManager.showSnackBar(l10n.storageNotSetted);
      return;
    }
    var password = settingModel.encryptionPassword;
    if (password.isEmpty) {
      final controller = TextEditingController();
      final pw = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(l10n.encryptionPassword),
          content: TextField(
            controller: controller,
            obscureText: true,
            autofocus: true,
            decoration: InputDecoration(labelText: l10n.encryptionPassword),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(l10n.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, controller.text),
              child: Text(l10n.save),
            ),
          ],
        ),
      );
      if (pw == null || pw.isEmpty) {
        if (_bottomSheetController == null && mounted) {
          _showBottomSheet(context);
        }
        return;
      }
      password = pw;
    }
    await WdFotosSettings.setEncryption(true, password);
    uploadSelected();
  }

  void _showBottomSheet(BuildContext context) {
    _bottomSheetController = Scaffold.of(context).showBottomSheet(
      (BuildContext context) {
        return SizedBox(
          height: 116,
          child: Column(
            children: [
              Row(
                children: [
                  const Spacer(),
                  Container(
                margin: const EdgeInsets.symmetric(
                    vertical: AppSpacing.sm, horizontal: 0),
                height: 4.0,
                width: 40.0,
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                    borderRadius:
                        BorderRadius.circular(AppRadius.extraSmall),
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    icon: const Icon(Icons.close),
                    tooltip: l10n.cancel,
                    onPressed: clearSelection,
                  ),
                ],
              ),
              Consumer<StateModel>(
                  builder: (context, model, child) => SizedBox(
                        height: 68,
                        child: Row(
                          children: [
                            if (!isDesktop())
                              Expanded(
                                child: _bottomSheetIconButtun(
                                    Icons.share_outlined,
                                    l10n.share,
                                    _shareAsset),
                              ),
                            Expanded(
                              child: _bottomSheetIconButtun(
                                  Icons.lock_outline,
                                  l10n.encryptPhoto,
                                  _encryptSelected,
                                  isEnable: !model.isDownloading() &&
                                      !model.isUploading()),
                            ),
                            Expanded(
                              child: _bottomSheetIconButtun(
                                  Icons.delete_outline,
                                  l10n.delete,
                                  () => _showDeleteDialog(context)),
                            ),
                            if (widget.useLocal)
                              Expanded(
                                child: _bottomSheetIconButtun(
                                    Icons.cloud_upload_outlined,
                                    l10n.upload,
                                    uploadSelected,
                                    isEnable: !model.isDownloading() &&
                                        !model.isUploading()),
                              ),
                            if (widget.useLocal)
                              Expanded(
                                child: _bottomSheetIconButtun(
                                    Icons.send_outlined,
                                    l10n.uploadToTelegram,
                                    _uploadSelectedToTelegram,
                                    isEnable: !model.isDownloading() &&
                                        !model.isUploading()),
                              ),
                            if (!widget.useLocal)
                              Expanded(
                                child: _bottomSheetIconButtun(
                                    Icons.cloud_download_outlined,
                                    l10n.download,
                                    downloadSelected,
                                    isEnable: !model.isDownloading() &&
                                        !model.isUploading()),
                              ),
                          ],
                        ),
                      )),
            ],
          ),
        );
      },
    );
    final controller = _bottomSheetController!;
    controller.closed.then((_) {
      if (identical(_bottomSheetController, controller)) {
        clearSelection();
      }
    });
  }

  /// Etiquetas de almacenamiento (Local) y aviso del filtro de cifrados,
  /// justo bajo la cabecera. Tocar una etiqueta filtra; tocarla otra vez
  /// quita el filtro.
  Widget _filterBar() {
    final showTags = widget.useLocal && settingModel.showStorageTags;
    final showCloudSource =
        !widget.useLocal && WdFotosSettings.telegramConfigured;
    if (!showTags && !showCloudSource && !settingModel.onlyEncrypted) {
      return const SliverToBoxAdapter(child: SizedBox.shrink());
    }
    return SliverToBoxAdapter(
      child: Consumer<AssetModel>(
        builder: (context, model, _) {
          final counts = <String, int>{};
          if (showTags) {
            for (final a in model.localAssets) {
              if (settingModel.onlyEncrypted
                  ? !a.isEncrypted
                  : a.isEncrypted && !settingModel.showEncryptedAlways) {
                continue;
              }
              final folder = _folderOf(a);
              counts[folder] = (counts[folder] ?? 0) + 1;
            }
          }
          final folders = counts.keys.toList()
            ..sort((a, b) {
              final byCount = counts[b]!.compareTo(counts[a]!);
              return byCount != 0 ? byCount : a.compareTo(b);
            });
          return SizedBox(
            height: 48,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              children: [
                if (showCloudSource) ...[
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: FilterChip(
                      avatar: const Icon(Icons.cloud_outlined, size: 18),
                      label: Text(WdFotosSettings.viewStorage?.name ??
                          l10n.cloud),
                      selected: !_telegramCloudActive,
                      onSelected: (_) => setState(
                          () => _showTelegramCloud = false),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: FilterChip(
                      avatar: const Icon(Icons.send_outlined, size: 18),
                      label: Text(l10n.cloudSourceTelegram),
                      selected: _telegramCloudActive,
                      onSelected: (_) async {
                        setState(() => _showTelegramCloud = true);
                        await TelegramService.refreshDb(forceRebuild: true);
                        if (mounted) setState(() {});
                      },
                    ),
                  ),
                ],
                if (settingModel.onlyEncrypted)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: InputChip(
                      avatar: const Icon(Icons.lock_outline, size: 18),
                      label: Text(l10n.onlyEncrypted),
                      onDeleted: () async {
                        clearSelection();
                        await WdFotosSettings.setOnlyEncrypted(false);
                        if (mounted) setState(() {});
                      },
                    ),
                  ),
                for (final folder in folders)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: FilterChip(
                      label: Text(
                          '${folder.split('/').last} (${counts[folder]})'),
                      selected: _storageTag == folder,
                      onSelected: (_) {
                        clearSelection();
                        setState(() {
                          _storageTag =
                              _storageTag == folder ? null : folder;
                        });
                      },
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget appBar() {
    return Consumer<StateModel>(
      builder: (context, model, child) {
        return SliverAppBar(
          pinned: false,
          snap: false,
          floating: true,
          expandedHeight: 70,
          toolbarHeight: 70,
          backgroundColor: Theme.of(context).scaffoldBackgroundColor,
          leading: const Row(
            children: [],
          ),
          actions: [
            IconButton(
              tooltip: l10n.calendarView,
              icon: Icon(
                (widget.useLocal
                            ? settingModel.localViewStyle
                            : settingModel.cloudViewStyle) ==
                        'calendar'
                    ? Icons.calendar_month
                    : (widget.useLocal
                                ? settingModel.localViewStyle
                                : settingModel.cloudViewStyle) ==
                            'mosaic'
                        ? Icons.dashboard_customize_outlined
                        : Icons.grid_view_outlined,
              ),
              onPressed: () async {
                final current = widget.useLocal
                    ? settingModel.localViewStyle
                    : settingModel.cloudViewStyle;
                final next = current == 'grid'
                    ? 'mosaic'
                    : current == 'mosaic'
                        ? 'calendar'
                        : 'grid';
                await WdFotosSettings.setViewStyle(widget.useLocal, next);
                if (mounted) setState(() {});
              },
            ),
            MenuAnchor(
              builder: (BuildContext context, MenuController controller,
                  Widget? child) {
                return IconButton(
                  icon: const Icon(Icons.more_vert),
                  onPressed: () {
                    if (controller.isOpen) {
                      controller.close();
                    } else {
                      controller.open();
                    }
                  },
                );
              },
              menuChildren: [
                widget.useLocal
                    ? MenuItemButton(
                        child: Text(l10n.chooseAlbum),
                        onPressed: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                                builder: (context) => const ChooseAlbumRoute()),
                          );
                        },
                      )
                    : MenuItemButton(
                        child: Text(l10n.storageSetting),
                        onPressed: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                                builder: (context) =>
                                    const SettingStorageRoute()),
                          );
                        },
                      ),
                // «Swipe para borrar»: en Local sobre los locales
                // visibles; en Nube sobre los remotos visibles o,
                // si la nube que se muestra es Telegram (misma
                // condición que el cuerpo de la pestaña), sobre el
                // histórico de Telegram.
                MenuItemButton(
                  leadingIcon: const Icon(Icons.swap_horiz),
                  onPressed: () {
                    final isTelegramCloud = _telegramCloudActive;
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => isTelegramCloud
                            ? const SwipeRoute(source: SwipeSource.telegram)
                            : SwipeRoute(
                                source: widget.useLocal
                                    ? SwipeSource.local
                                    : SwipeSource.remote,
                                assets: (widget.useLocal
                                        ? assetModel.localAssets
                                        : assetModel.remoteAssets)
                                    .where(_isVisible)
                                    .toList(),
                              ),
                      ),
                    );
                  },
                  child: Text(l10n.swipeDelete),
                ),
                if (widget.useLocal)
                  MenuItemButton(
                    leadingIcon: Icon(settingModel.showStorageTags
                        ? Icons.check
                        : Icons.label_outline),
                    onPressed: () async {
                      final next = !settingModel.showStorageTags;
                      if (!next) _storageTag = null;
                      await WdFotosSettings.setShowStorageTags(next);
                      if (mounted) setState(() {});
                    },
                    child: Text(l10n.showStorageTags),
                  ),
                MenuItemButton(
                  leadingIcon: Icon(settingModel.onlyEncrypted
                      ? Icons.check
                      : Icons.lock_outline),
                  onPressed: () async {
                    clearSelection();
                    await WdFotosSettings.setOnlyEncrypted(
                        !settingModel.onlyEncrypted);
                    if (mounted) setState(() {});
                  },
                  child: Text(l10n.onlyEncrypted),
                ),
                MenuItemButton(
                  onPressed: _columns > 2
                      ? () async {
                          if (widget.useLocal) {
                            await WdFotosSettings.setColumns(
                                local: _columns - 1);
                          } else {
                            await WdFotosSettings.setColumns(
                                cloud: _columns - 1);
                          }
                        }
                      : null,
                  child: Text(l10n.zoomIn),
                ),
                MenuItemButton(
                  onPressed: _columns < 10
                      ? () async {
                          if (widget.useLocal) {
                            await WdFotosSettings.setColumns(
                                local: _columns + 1);
                          } else {
                            await WdFotosSettings.setColumns(
                                cloud: _columns + 1);
                          }
                        }
                      : null,
                  child: Text(l10n.zoomOut),
                ),
                if (!widget.useLocal &&
                    WdFotosSettings.storages.isNotEmpty) ...[
                  const Divider(),
                  for (final s in WdFotosSettings.storages)
                    MenuItemButton(
                      leadingIcon: Icon(
                        s.id == WdFotosSettings.defaultStorageId
                            ? Icons.star
                            : Icons.cloud_outlined,
                      ),
                      trailingIcon:
                          s.id == WdFotosSettings.viewStorageId
                              ? const Icon(Icons.check)
                              : null,
                      onPressed: () async {
                        await WdFotosSettings.setView(s.id);
                        await WdFotosSettings.applyView();
                        eventBus.fire(
                            RemoteRefreshEvent(refreshUnSync: false));
                      },
                      child: Text(s.name),
                    ),
                ],
              ],
            ),
          ],
          flexibleSpace: FlexibleSpaceBar(
            centerTitle: false,
            titlePadding: const EdgeInsets.only(left: 16, bottom: 12),
            title: Row(
              mainAxisAlignment: MainAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.only(right: AppSpacing.xs),
                  child: const WdFotosIcon(size: 40),
                ),
                const SizedBox(width: AppSpacing.xs),
                Text(
                  "wdFotos",
                  // logo 保留专用手写字体 Sriracha-Regular
                  style: Theme.of(context)
                      .textTheme
                      .headlineLarge!
                      .copyWith(fontFamily: "Sriracha-Regular"),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _bottomSheetIconButtun(IconData icon, String text, Function()? onTap,
      {bool isEnable = true}) {
    return Container(
      width: 80,
      height: 80,
      alignment: Alignment.center,
      // padding: const EdgeInsets.fromLTRB(15, 10, 15, 10),
      child: InkResponse(
        containedInkWell: true,
        radius: 40,
        onTap: isEnable ? onTap : null,
        borderRadius: BorderRadius.circular(AppRadius.extraLarge),
        child: Container(
          width: 80,
          height: 80,
          alignment: Alignment.center,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 24,
              ),
              Text(text,
                  maxLines: 2,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelMedium),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _buildDateLocateDialogChildrenDay() {
    List<Widget> children = [];
    _dateLocateMap.forEach(
      (key, value) {
        children.add(ListTile(
          title: Container(
            padding: const EdgeInsets.only(left: AppSpacing.md),
            child: Text(
              wdFullDate(
                  key, Localizations.localeOf(context).languageCode,
                  year: true),
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          trailing: Badge.count(
            count: value.count,
            backgroundColor: Theme.of(context).colorScheme.secondary,
            textStyle: Theme.of(context).textTheme.labelMedium,
          ),
          onTap: () {
            Navigator.pop(context);
            _scrollController.animateTo(
                value.location < 200 ? 0 : value.location - 200,
                duration: const Duration(milliseconds: 400),
                curve: Curves.easeInOut);
          },
        ));
      },
    );
    return children;
  }

  List<Widget> _buildDateLocateDialogChildrenMonth() {
    List<Widget> children = [];
    DateTime? lastDateTime;
    double? lastLocation;
    int totalCount = 0;
    int currentCount = 0;
    _dateLocateMap.forEach(
      (key, value) {
        totalCount += 1;
        if (lastDateTime != null &&
            lastDateTime!.year == key.year &&
            lastDateTime!.month == key.month &&
            totalCount != _dateLocateMap.length) {
          currentCount += value.count;
          return;
        }
        if (totalCount == _dateLocateMap.length) {
          currentCount += value.count;
        }
        if (lastDateTime != null && lastLocation != null) {
          double loc = lastLocation! < 200 ? 0 : lastLocation! - 200;
          children.add(ListTile(
            title: Container(
              padding: const EdgeInsets.only(left: AppSpacing.md),
              child: Text(
                wdMonthYear(lastDateTime!,
                    Localizations.localeOf(context).languageCode),
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            trailing: Badge.count(
              count: currentCount,
              backgroundColor: Theme.of(context).colorScheme.secondary,
              textStyle: Theme.of(context).textTheme.labelMedium,
            ),
            onTap: () {
              Navigator.pop(context);
              _scrollController.animateTo(loc,
                  duration: const Duration(milliseconds: 400),
                  curve: Curves.easeInOut);
            },
          ));
          currentCount = 0;
        }
        currentCount += value.count;
        lastDateTime = key;
        lastLocation = value.location;
      },
    );
    return children;
  }

  List<Widget> _buildDateLocateDialogChildrenYear() {
    List<Widget> children = [];
    DateTime? lastDateTime;
    double? lastLocation;
    int totalCount = 0;
    int currentCount = 0;
    _dateLocateMap.forEach(
      (key, value) {
        totalCount += 1;
        if (lastDateTime != null &&
            lastDateTime!.year == key.year &&
            totalCount != _dateLocateMap.length) {
          currentCount += value.count;
          return;
        }
        if (totalCount == _dateLocateMap.length) {
          currentCount += value.count;
        }
        if (lastDateTime != null && lastLocation != null) {
          double loc = lastLocation! < 200 ? 0 : lastLocation! - 200;
          children.add(ListTile(
            title: Container(
              padding: const EdgeInsets.only(left: AppSpacing.md),
              child: Text(
                DateFormat('yyyy', Localizations.localeOf(context).languageCode)
                    .format(lastDateTime!),
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            trailing: Badge.count(
              count: currentCount,
              backgroundColor: Theme.of(context).colorScheme.secondary,
              textStyle: Theme.of(context).textTheme.labelMedium,
            ),
            onTap: () {
              Navigator.pop(context);
              _scrollController.animateTo(loc,
                  duration: const Duration(milliseconds: 400),
                  curve: Curves.easeInOut);
            },
          ));
          currentCount = 0;
        }
        currentCount += value.count;
        lastDateTime = key;
        lastLocation = value.location;
      },
    );
    return children;
  }

  void showDateLocateDialog() {
    showDialog(
        context: context,
        builder: (context) {
          return Dialog(
              child: FractionallySizedBox(
                  widthFactor: 0.9,
                  heightFactor: 0.7,
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(vertical: AppSpacing.md),
                    child: StatefulBuilder(
                      builder: (context, setState) {
                        late List<Widget> children;
                        switch (_locateType) {
                          case LocateType.day:
                            children = _buildDateLocateDialogChildrenDay();
                            break;
                          case LocateType.month:
                            children = _buildDateLocateDialogChildrenMonth();
                            break;
                          case LocateType.year:
                            children = _buildDateLocateDialogChildrenYear();
                            break;
                        }
                        return Column(
                          children: [
                            Container(
                                alignment: Alignment.center,
                                child: Text(l10n.jumpTo,
                                    style: Theme.of(context)
                                        .textTheme
                                        .headlineSmall)),
                            const Divider(height: 10),
                            Expanded(
                                child: ListView(
                              children: children,
                            )),
                            SegmentedButton<LocateType>(
                              segments: <ButtonSegment<LocateType>>[
                                ButtonSegment<LocateType>(
                                    value: LocateType.day,
                                    label: Text(l10n.day),
                                    icon: Icon(Icons.calendar_view_day)),
                                ButtonSegment<LocateType>(
                                    value: LocateType.month,
                                    label: Text(l10n.month),
                                    icon: Icon(Icons.calendar_view_month)),
                                ButtonSegment<LocateType>(
                                    value: LocateType.year,
                                    label: Text(l10n.year),
                                    icon: Icon(Icons.calendar_view_week)),
                              ],
                              selected: <LocateType>{_locateType},
                              onSelectionChanged: (Set<LocateType> value) {
                                setState(() {
                                  _locateType = value.first;
                                });
                              },
                            ),
                          ],
                        );
                      },
                    ),
                  )));
        });
  }

  Widget locater() {
    final totalHeight = MediaQuery.of(context).size.height;
    final paddingTop = MediaQuery.of(context).padding.top + 70;
    const paddingBottom = 130;
    final avaliabileHeight = totalHeight - paddingBottom - paddingTop;
    List<LocateInfo> mouthLocList = [];
    DateTime? lastDateTime;
    _dateLocateMap.forEach((key, value) {
      if (lastDateTime != null &&
          lastDateTime!.year == key.year &&
          lastDateTime!.month == key.month) {
        return;
      }
      mouthLocList.add(value);
      lastDateTime = key;
    });
    final perMonthHeight = avaliabileHeight / mouthLocList.length;
    return GestureDetector(
      onVerticalDragStart: (details) => setState(() {
        dragging = true;
      }),
      onVerticalDragEnd: (details) => setState(() {
        dragging = false;
      }),
      onVerticalDragUpdate: (details) {
        final realOffset = locaterOffset - paddingTop;
        if (details.delta.dy < 0 && realOffset + details.delta.dy < 0) {
          return;
        }
        if (details.delta.dy > 0 &&
            locaterOffset + details.delta.dy > totalHeight - paddingBottom) {
          return;
        }
        if ((realOffset / perMonthHeight).floor() !=
            ((realOffset + details.delta.dy) / perMonthHeight).floor()) {
          HapticFeedback.lightImpact();
          _scrollController.animateTo(
              mouthLocList[((realOffset + details.delta.dy) / perMonthHeight)
                      .floor()]
                  .location,
              duration: const Duration(milliseconds: 50),
              curve: Curves.easeInOut);
        }
        setState(() {
          locaterOffset += details.delta.dy;
        });
      },
      child: Container(
        height: 50,
        width: 50,
        color: Colors.transparent,
        child: Stack(
          children: [
            ClipOval(
              clipper: CustomHalfCircleClipper(),
              child: Container(
                color: Theme.of(context).colorScheme.secondary.withAlpha(128),
              ),
            ),
            Container(
              alignment: Alignment.centerRight,
              child: Icon(
                Icons.height,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                size: 23,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _groupWidget(List<Widget> items, List<double> heights, bool mosaic) {
    if (!mosaic || items.isEmpty) {
      return Wrap(
        spacing: 2,
        runSpacing: 2.0,
        alignment: WrapAlignment.start,
        children: items,
      );
    }
    final cols = columCount < 1 ? 1 : columCount;
    final columns = List.generate(cols, (_) => <Widget>[]);
    final colHeights = List.filled(cols, 0.0);
    for (int k = 0; k < items.length; k++) {
      int best = 0;
      for (int c = 1; c < cols; c++) {
        if (colHeights[c] < colHeights[best]) best = c;
      }
      columns[best].add(Padding(
          padding: const EdgeInsets.only(bottom: 6), child: items[k]));
      colHeights[best] += heights[k] + 6;
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (int c = 0; c < cols; c++) ...[
            if (c > 0) const SizedBox(width: 6),
            Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: columns[c])),
          ],
        ],
      ),
    );
  }

  Future<void> _photoMenu(int i) async {
    final all = widget.useLocal ? assetModel.localAssets : assetModel.remoteAssets;
    if (i < 0 || i >= all.length) return;
    final asset = all[i];
    final data = WdFotosData.instance;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.check_circle_outline),
              title: Text(l10n.select),
              onTap: () {
                Navigator.pop(ctx);
                toggleSelection(i);
              },
            ),
            ListTile(
              leading: Icon(data.isPinned(asset)
                  ? Icons.push_pin
                  : Icons.push_pin_outlined),
              title: Text(data.isPinned(asset) ? l10n.unpin : l10n.pin),
              onTap: () async {
                Navigator.pop(ctx);
                await data.togglePin(asset);
                if (mounted) setState(() {});
              },
            ),
            ListTile(
              leading: const Icon(Icons.photo_album_outlined),
              title: Text(l10n.addToAlbum),
              onTap: () {
                Navigator.pop(ctx);
                _chooseAlbum(asset);
              },
            ),
            ListTile(
              leading: const Icon(Icons.lock_outline),
              title: Text(l10n.encryptPhoto),
              onTap: () async {
                Navigator.pop(ctx);
                _selectedIndices[i] = true;
                stateModel.setSelectionMode(true);
                await _encryptSelected();
              },
            ),
            ListTile(
              leading: const Icon(Icons.share_outlined),
              title: Text(l10n.share),
              onTap: () {
                Navigator.pop(ctx);
                _selectedIndices[i] = true;
                _shareAsset();
                _selectedIndices.remove(i);
              },
            ),
            if (widget.useLocal)
              ListTile(
                leading: const Icon(Icons.cloud_upload_outlined),
                title: Text(l10n.upload),
                onTap: () {
                  Navigator.pop(ctx);
                  toggleSelection(i);
                  uploadSelected();
                },
              ),
            if (!widget.useLocal)
              ListTile(
                leading: const Icon(Icons.cloud_download_outlined),
                title: Text(l10n.download),
                onTap: () {
                  Navigator.pop(ctx);
                  toggleSelection(i);
                  downloadSelected();
                },
              ),
            ListTile(
              leading: const Icon(Icons.delete_outline),
              title: Text(l10n.delete),
              onTap: () {
                Navigator.pop(ctx);
                _selectedIndices[i] = true;
                _showDeleteDialog(context);
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _chooseAlbum(Asset asset) async {
    final data = WdFotosData.instance;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final album in data.albums)
              ListTile(
                leading: const Icon(Icons.photo_album_outlined),
                title: Text(album.name),
                trailing: album.items.contains(WdFotosData.keyOf(asset))
                    ? const Icon(Icons.check)
                    : null,
                onTap: () async {
                  Navigator.pop(ctx);
                  await data.toggleInAlbum(album, asset);
                },
              ),
            ListTile(
              leading: const Icon(Icons.add),
              title: Text(l10n.newAlbum),
              onTap: () async {
                Navigator.pop(ctx);
                final controller = TextEditingController();
                final name = await showDialog<String>(
                  context: context,
                  builder: (dctx) => AlertDialog(
                    title: Text(l10n.newAlbum),
                    content: TextField(
                      controller: controller,
                      autofocus: true,
                      decoration:
                          InputDecoration(labelText: l10n.albumName),
                    ),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(dctx),
                          child: Text(MaterialLocalizations.of(dctx)
                              .cancelButtonLabel)),
                      FilledButton(
                          onPressed: () =>
                              Navigator.pop(dctx, controller.text),
                          child: Text(l10n.create)),
                    ],
                  ),
                );
                if (name != null && name.trim().isNotEmpty) {
                  await data.createAlbum(name);
                  await data.toggleInAlbum(data.albums.last, asset);
                }
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _calendarBuilder(BuildContext context, AssetModel model) {
    final localeCode = Localizations.localeOf(context).languageCode;
    final all = widget.useLocal ? model.localAssets : model.remoteAssets;
    final byMonth = <String, Map<int, List<int>>>{};
    final monthDates = <String, DateTime>{};
    for (int i = 0; i < all.length; i++) {
      if (!_isVisible(all[i])) continue;
      final d = all[i].dateCreated();
      final mk = '${d.year}-${d.month}';
      monthDates[mk] = DateTime(d.year, d.month);
      byMonth.putIfAbsent(mk, () => {}).putIfAbsent(d.day, () => []).add(i);
    }
    final months = monthDates.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final width = MediaQuery.of(context).size.width;
    final cell = (width - 32 - 6 * 4) / 7;
    return SliverList.list(
      children: [
        if (months.isEmpty)
          SizedBox(
            height: 300,
            child: Center(
              child: Text(settingModel.onlyEncrypted
                  ? l10n.noEncryptedPhotos
                  : (widget.useLocal
                      ? l10n.noLocalPhotos
                      : l10n.noCloudPhotos)),
            ),
          ),
        for (final entry in months) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
            child: Text(
              wdMonthYear(entry.value, localeCode),
              style: Theme.of(context)
                  .textTheme
                  .titleLarge
                  ?.copyWith(fontWeight: FontWeight.bold),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Wrap(
              spacing: 4,
              runSpacing: 4,
              children: [
                for (int day = 1;
                    day <=
                        DateTime(entry.value.year, entry.value.month + 1, 0)
                            .day;
                    day++)
                  _calendarCell(context, all, byMonth[entry.key]?[day],
                      day, cell, entry.value),
              ],
            ),
          ),
        ],
        const SizedBox(height: 110),
      ],
    );
  }

  Widget _calendarCell(BuildContext context, List<Asset> all,
      List<int>? indices, int day, double cell, DateTime month) {
    // Copia final: la promoción de tipos no atraviesa la variable
    // booleana `has` ni la captura del parámetro en el closure onTap,
    // así que `indices` a secas sería List<int>? donde se pide List<int>.
    final dayIndices = indices;
    final has = dayIndices != null && dayIndices.isNotEmpty;
    Asset? first;
    if (dayIndices != null && dayIndices.isNotEmpty) {
      first = all[dayIndices.first];
      if (!first.loadThumbnailFinished()) {
        first.thumbnailDataAsync().then((_) {
          if (mounted) setState(() {});
        });
      }
    }
    return GestureDetector(
      onTap: (dayIndices == null || dayIndices.isEmpty)
          ? null
          : () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => _DayPhotosRoute(
                    title: wdFullDate(
                        DateTime(month.year, month.month, day),
                        Localizations.localeOf(context).languageCode,
                        year: true),
                    indices: dayIndices!,
                    useLocal: widget.useLocal,
                  ),
                ),
              ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: SizedBox(
          width: cell,
          height: cell * 1.25,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (first != null && first.loadThumbnailFinished())
                Image(image: first.thumbnailProvider(), fit: BoxFit.cover)
              else
                Container(
                    color: Theme.of(context)
                        .colorScheme
                        .surfaceContainerHighest
                        .withValues(alpha: has ? 1 : 0.35)),
              Positioned(
                left: 4,
                top: 2,
                child: Text('$day',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: has ? Colors.white : null,
                      shadows: has
                          ? const [Shadow(blurRadius: 4, color: Colors.black)]
                          : null,
                    )),
              ),
              if (dayIndices != null && dayIndices.length > 1)
                Positioned(
                  right: 4,
                  bottom: 2,
                  child: Text('${dayIndices.length}',
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                          shadows: [
                            Shadow(blurRadius: 4, color: Colors.black)
                          ])),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget contentBuilder(BuildContext context, AssetModel model, Widget? child) {
    final style = widget.useLocal
        ? settingModel.localViewStyle
        : settingModel.cloudViewStyle;
    if (style == 'calendar') {
      return _calendarBuilder(context, model);
    }
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final localeCode = Localizations.localeOf(context).languageCode;
    Color textColor = colorScheme.onSurfaceVariant;
    _dateLocateMap = {};
    final all = widget.useLocal ? model.localAssets : model.remoteAssets;
    var children = <Widget>[];
    double totalwidth;
    if (widget.width == null) {
      totalwidth = MediaQuery.of(context).size.width - columCount * 2;
    } else {
      totalwidth = widget.width! - columCount * 2;
    }
    final totalHeight = MediaQuery.of(context).size.height;
    final imgWidth = totalwidth / columCount;
    final imgHeight = imgWidth;
    final mosaic = (widget.useLocal
            ? settingModel.localViewStyle
            : settingModel.cloudViewStyle) ==
        'mosaic';

    var currentChildren = <Widget>[];
    var currentHeights = <double>[];
    var currentIndices = <int>[];
    DateTime? currentDateTime;
    DateTime? preDateTime;
    double currentScrollOffset = 0;
    // Índices originales visibles: selección y visor siguen apuntando a
    // la lista completa aunque haya filtro de cifrados o de carpeta.
    final visible = <int>[
      for (int i = 0; i < all.length; i++)
        if (_isVisible(all[i])) i,
    ];
    for (int vi = 0; vi < visible.length; vi++) {
      final i = visible[vi];
      final date = all[i].dateCreated();
      if (currentDateTime == null ||
          date.year != currentDateTime.year ||
          date.month != currentDateTime.month ||
          date.day != currentDateTime.day) {
        if (currentDateTime != null) {
          final groupIndices = List<int>.of(currentIndices);
          final selectedAll = groupIndices.isNotEmpty &&
              groupIndices.every((j) => _selectedIndices[j] ?? false);
          children.add(GestureDetector(
            child: Container(
              height: 55,
              padding: const EdgeInsets.fromLTRB(
                  AppSpacing.md, AppSpacing.md, 0, AppSpacing.md),
              child: Row(
                children: [
                  Text(
                    wdFullDate(currentDateTime, localeCode),
                    style: textTheme.titleMedium?.copyWith(
                      color: textColor,
                    ),
                  ),
                  Expanded(
                      child: Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      Transform.scale(
                        scale: 1.2,
                        child: Checkbox(
                            value: selectedAll,
                            shape: RoundedRectangleBorder(
                                borderRadius:
                                    BorderRadius.circular(AppRadius.small)),
                            onChanged: (isSelect) async {
                              if (isSelect == null) {
                                return;
                              }
                              for (final j in groupIndices) {
                                if (isSelect) {
                                  _selectedIndices[j] = true;
                                } else {
                                  _selectedIndices.remove(j);
                                }
                              }
                              HapticFeedback.lightImpact();
                              updateSelection();
                            }),
                      ),
                    ],
                  )),
                ],
              ),
            ),
            onTap: () => showDateLocateDialog(),
          ));
        }

        children.add(_groupWidget(currentChildren, currentHeights, mosaic));
        if (preDateTime != null) {
          _dateLocateMap[preDateTime]!.count = currentChildren.length;
        }
        currentScrollOffset -= 2;
        _dateLocateMap[date] = LocateInfo(location: currentScrollOffset);
        currentChildren = <Widget>[];
        currentHeights = <double>[];
        currentIndices = <int>[];
        preDateTime = date;
        if (currentDateTime == null || date.month != currentDateTime.month) {
          children.add(
            Container(
              height: 90,
              padding: const EdgeInsets.fromLTRB(
                  AppSpacing.md, AppSpacing.xl, 0, AppSpacing.md),
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: '${wdMonthName(date, localeCode)} ',
                      style: textTheme.headlineLarge?.copyWith(
                        color: colorScheme.onSurface,
                      ),
                    ),
                    TextSpan(
                      text: DateFormat('yyyy').format(date),
                      style: textTheme.headlineLarge?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
          currentScrollOffset += 90;
        }
        currentScrollOffset += 55;
      }
      bool needLoadThumbnail = false;
      if (currentScrollOffset > scrollOffset - (2 * totalHeight) &&
          currentScrollOffset < scrollOffset + (3 * totalHeight)) {
        needLoadThumbnail = true;
        if (!all[i].loadThumbnailFinished()) {
          all[i].thumbnailDataAsync().then((value) {
            if (mounted) setState(() {});
          });
        }
      }
      double tileHeight = imgHeight;
      if (mosaic) {
        double ratio = 1.0;
        final la = all[i].local;
        if (la != null && la.width > 0 && la.height > 0) {
          ratio = la.height / la.width;
        } else {
          final seed = (all[i].remote?.path ?? '').hashCode.abs() % 5;
          ratio = [0.75, 1.0, 1.25, 1.5, 0.85][seed];
        }
        if (ratio < 0.55) ratio = 0.55;
        if (ratio > 1.9) ratio = 1.9;
        tileHeight = imgWidth * ratio;
      }
      var child = GestureDetector(
          onTap: () async {
            if (stateModel.isSelectionMode) {
              HapticFeedback.lightImpact();
              toggleSelection(i);
            } else {
              Navigator.push(
                context,
                PageRouteBuilder(
                  opaque: false,
                  transitionDuration: const Duration(milliseconds: 300),
                  reverseTransitionDuration: const Duration(milliseconds: 300),
                  transitionsBuilder: (BuildContext context,
                      Animation<double> animation,
                      Animation<double> secondaryAnimation,
                      Widget child) {
                    return FadeTransition(
                      opacity: animation,
                      child: child,
                    );
                  },
                  pageBuilder: (BuildContext context, _, __) =>
                      GalleryViewerRoute(
                    useLocal: widget.useLocal,
                    originIndex: i,
                  ),
                ),
              );
            }
          },
          onLongPress: () async {
            if (!stateModel.isSelectionMode) {
              HapticFeedback.lightImpact();
              _photoMenu(i);
            }
          },
          child: Stack(
            children: [
              // image
              Container(
                  width: imgWidth,
                  height: tileHeight,
                  padding: const EdgeInsets.all(0),
                  child: ClipRRect(
                    borderRadius:
                        BorderRadius.circular(mosaic ? 12 : 0),
                    child: Hero(
                    tag:
                        "asset_${all[i].hasLocal ? "local" : "remote"}_${all[i].hasLocal ? all[i].local!.id : all[i].remote!.path}",
                    child: needLoadThumbnail && all[i].loadThumbnailFinished()
                        ? Image(
                            image: all[i].thumbnailProvider(),
                            fit: BoxFit.cover)
                        : ThumbnailSkeleton(),
                    flightShuttleBuilder: (BuildContext flightContext,
                        Animation<double> animation,
                        HeroFlightDirection flightDirection,
                        BuildContext fromHeroContext,
                        BuildContext toHeroContext) {
                      // 自定义过渡动画小部件
                      return AnimatedBuilder(
                        animation: animation,
                        builder: (BuildContext context, Widget? child) {
                          return Opacity(
                              opacity: animation.value,
                              child: all[i].loadThumbnailFinished()
                                  ? Image(
                                      image: all[i].thumbnailProvider(),
                                      fit: BoxFit.contain,
                                    )
                                  : ThumbnailSkeleton());
                        },
                      );
                    },
                    ),
                  )),
              Consumer<StateModel>(builder: (context, stateModel, child) {
                return FutureBuilder<String>(
                  future: all[i].name(),
                  builder: (context, name) {
                    double percent = 0;
                    if (!widget.useLocal) {
                      percent = name.data == null
                          ? 0
                          : stateModel.getDownloadPercent(name.data as String);
                    } else {
                      percent = stateModel.getUploadPercent(all[i].local!.id);
                    }
                    if (percent > 0) {
                      return Positioned(
                        bottom: 2,
                        right: 4,
                        width: 20,
                        height: 20,
                        child: Stack(
                          children: [
                            Center(
                              child: Icon(
                                  widget.useLocal
                                      ? Icons.arrow_upward_outlined
                                      : Icons.arrow_downward_outlined,
                                  color: colorScheme.onPrimary,
                                  size: 16),
                            ),
                            CircularProgressIndicator(
                              strokeWidth: 2,
                              color: colorScheme.onPrimary,
                              value: percent,
                            )
                          ],
                        ),
                      );
                    }
                    if (!widget.useLocal ||
                        !settingModel.isRemoteStorageSetted) {
                      return const SizedBox(width: 0, height: 0);
                    }
                    if (stateModel.lastRefreshUnsyncTime == null) {
                      return Positioned(
                          bottom: 2,
                          right: 4,
                          width: 15,
                          height: 15,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: colorScheme.onPrimary,
                          ));
                    }
                    var icon = Icons.cloud_off_outlined;
                    if (stateModel.syncedIDs.contains(all[i].local!.id)) {
                      icon = Icons.cloud_done_outlined;
                    }
                    return Positioned(
                      bottom: 2,
                      right: 4,
                      child: Icon(
                        icon,
                        color: Colors.white,
                        size: 16,
                      ),
                    );
                  },
                );
              }),
              if (WdFotosData.instance.isPinned(all[i]))
                const Positioned(
                  top: 2,
                  left: 2,
                  child: Icon(Icons.push_pin, color: Colors.white, size: 16),
                ),
              if (all[i].isEncrypted)
                const Positioned(
                  bottom: 2,
                  left: 2,
                  child: Icon(Icons.lock, color: Colors.white, size: 16),
                ),
              if (all[i].isLivePhoto())
                Positioned(
                  top: 2,
                  right: 2,
                  child: SizedBox(
                    height: 18,
                    width: 18,
                    child: Image.asset("assets/icon/live_photos.png"),
                  ),
                ),
              // video icon
              if (needLoadThumbnail && all[i].isVideo()) ...[
                FutureBuilder(
                    future: all[i].videoDuration(),
                    builder: (context, snapshot) {
                      if (snapshot.data == null ||
                          snapshot.data == Duration.zero) {
                        return const SizedBox(width: 0, height: 0);
                      }
                      final duration = snapshot.data!;
                      return Positioned(
                        top: 4,
                        right: 28,
                        child: Text(
                          "${duration.inMinutes}:${(duration.inSeconds % 60).toString().padLeft(2, '0')}",
                          style: textTheme.labelMedium
                              ?.copyWith(color: Colors.white),
                        ),
                      );
                    }),
                Positioned(
                  top: 4,
                  right: 4,
                  child: Icon(
                    Icons.play_circle_fill,
                    color: Colors.white,
                    size: 20,
                  ),
                ),
              ],

              // selection
              if (stateModel.isSelectionMode) ...[
                if (_selectedIndices[i] ?? false)
                  Container(
                    width: imgWidth,
                    height: tileHeight,
                    color: colorScheme.scrim.withValues(alpha: 0.4),
                  ),
                Positioned(
                  top: 2,
                  left: 2,
                  child: Container(
                    width: 20,
                    height: 20,
                    decoration: BoxDecoration(
                      color: Colors.transparent,
                      borderRadius: BorderRadius.circular(AppRadius.small),
                    ),
                    child: Center(
                      child: Checkbox(
                        value: _selectedIndices[i] ?? false,
                        onChanged: (value) async {
                          toggleSelection(i);
                        },
                        shape: RoundedRectangleBorder(
                            borderRadius:
                                BorderRadius.circular(AppRadius.small)),
                      ),
                    ),
                  ),
                ),
              ]
            ],
          ));
      currentChildren.add(child);
      currentHeights.add(tileHeight);
      currentIndices.add(i);
      if (mosaic) {
        currentScrollOffset += (tileHeight + 6) / columCount;
      } else if (currentChildren.length % columCount == 1) {
        currentScrollOffset += imgHeight + 2;
      }
      currentDateTime = all[i].dateCreated();

      if (vi == visible.length - 1) {
        final groupIndices = List<int>.of(currentIndices);
        final selectedAll = groupIndices.isNotEmpty &&
            groupIndices.every((j) => _selectedIndices[j] ?? false);
        children.add(GestureDetector(
          child: Container(
            height: 55,
            padding: const EdgeInsets.fromLTRB(
                AppSpacing.md, AppSpacing.md, 0, AppSpacing.md),
            child: Row(
              children: [
                Text(
                  wdFullDate(currentDateTime, localeCode),
                  style: textTheme.titleMedium?.copyWith(
                    color: textColor,
                  ),
                ),
                Expanded(
                    child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Transform.scale(
                      scale: 1.2,
                      child: Checkbox(
                          value: selectedAll,
                          shape: RoundedRectangleBorder(
                              borderRadius:
                                  BorderRadius.circular(AppRadius.small)),
                          onChanged: (isSelect) async {
                            if (isSelect == null) {
                              return;
                            }
                            for (final j in groupIndices) {
                              if (isSelect) {
                                _selectedIndices[j] = true;
                              } else {
                                _selectedIndices.remove(j);
                              }
                            }
                            HapticFeedback.lightImpact();
                            updateSelection();
                          }),
                    ),
                  ],
                )),
              ],
            ),
          ),
          onTap: () => showDateLocateDialog(),
        ));
        children.add(_groupWidget(currentChildren, currentHeights, mosaic));
      }
    }
    maxScrollOffset = currentScrollOffset;
    return SliverList.list(
      children: [
        if ((widget.useLocal &&
                assetModel.localAssets.isEmpty &&
                assetModel.localGetting != null) ||
            (!widget.useLocal &&
                assetModel.remoteAssets.isEmpty &&
                assetModel.remoteGetting != null))
          Container(
            height: 100,
            alignment: Alignment.center,
            child: Text(l10n.refreshing,
                style: textTheme.bodyMedium
                    ?.copyWith(color: colorScheme.onSurfaceVariant)),
          ),
        if (all.isEmpty &&
            ((widget.useLocal && assetModel.localGetting == null) ||
                (!widget.useLocal && assetModel.remoteGetting == null)))
          SizedBox(
            height: 300,
            child: Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    widget.useLocal
                        ? Icons.photo_library_outlined
                        : Icons.cloud_off_outlined,
                    size: 64,
                    color: colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    widget.useLocal ? l10n.noLocalPhotos : l10n.noCloudPhotos,
                    style: textTheme.bodyMedium
                        ?.copyWith(color: colorScheme.onSurfaceVariant),
                  ),
                  if (widget.useLocal) ...[
                    const SizedBox(height: 8),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 32),
                      child: Text(
                        l10n.gotoSystemSetting,
                        textAlign: TextAlign.center,
                        style: textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSurfaceVariant),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 12,
                      alignment: WrapAlignment.center,
                      children: [
                        FilledButton(
                          onPressed: () async {
                            final ok = await requestPermission();
                            if (ok) {
                              await assetModel.refreshLocal(true);
                            }
                          },
                          child: Text(l10n.onboardingGrantPermission),
                        ),
                        FilledButton.tonal(
                          onPressed: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                                builder: (context) =>
                                    const ChooseAlbumRoute()),
                          ),
                          child: Text(l10n.chooseAlbum),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 16),
                  if (!widget.useLocal && !settingModel.isRemoteStorageSetted)
                    FilledButton(
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (context) => const SettingStorageRoute()),
                      ),
                      child: Text(l10n.setRemoteStroage),
                    ),
                ],
              ),
            ),
          ),
        if (visible.isEmpty && all.isNotEmpty)
          SizedBox(
            height: 300,
            child: Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    settingModel.onlyEncrypted
                        ? Icons.lock_outline
                        : Icons.filter_alt_off_outlined,
                    size: 64,
                    color: colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    settingModel.onlyEncrypted
                        ? l10n.noEncryptedPhotos
                        : (widget.useLocal
                            ? l10n.noLocalPhotos
                            : l10n.noCloudPhotos),
                    style: textTheme.bodyMedium
                        ?.copyWith(color: colorScheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          ),
        ...children
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return PopScope(
      // 多选模式下拦截系统返回：先退出多选，避免直接退出应用（issue #86）
      canPop: !stateModel.isSelectionMode,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        if (stateModel.isSelectionMode) {
          clearSelection();
        }
      },
      child: RefreshIndicator(
        key: _refreshIndicatorKey,
        onRefresh: refresh,
        child: Stack(
          children: [
            CustomScrollView(
                controller: _scrollController,
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  if (widget.showAppBar) appBar(),
                  _filterBar(),
                  if (_telegramCloudActive)
                    // Nube = Telegram (de visionado o predeterminada):
                    // histórico del JSON local, fusionado con la
                    // réplica WebDAV solo si está configurada. Sin
                    // WebDAV también se ve lo subido desde aquí.
                    const SliverFillRemaining(
                      hasScrollBody: true,
                      child: TelegramHistoryView(),
                    )
                  else
                    Consumer<AssetModel>(builder: contentBuilder),
                ]),
            if (!isDesktop())
              Positioned(top: locaterOffset, right: 0, child: locater()),
            // 回到顶部按钮
            Positioned(
              bottom: 20,
              right: 20,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Offstage(
                    offstage: !_showToTopBtn,
                    child: Container(
                      margin: const EdgeInsets.only(left: 10),
                      child: FloatingActionButton.small(
                        onPressed: _scrollToTop,
                        heroTag: 'gallery_body_${widget.useLocal}_toTop',
                        child: const Icon(Icons.arrow_upward),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Widget chooseAlbumButtun(BuildContext context) {
  return Container(
    margin: const EdgeInsets.only(right: AppSpacing.xs),
    child: TextButton(
      child: Text(l10n.chooseAlbum),
      onPressed: () {
        Navigator.push(
          context,
          MaterialPageRoute(builder: (context) => const ChooseAlbumRoute()),
        );
      },
    ),
  );
}

Widget setRemoteStorageButtun(BuildContext context) {
  return Container(
    margin: const EdgeInsets.only(right: AppSpacing.xs),
    child: IconButton.filledTonal(
      icon: const Icon(Icons.settings_outlined),
      color: Theme.of(context).iconTheme.color,
      tooltip: l10n.storageSetting,
      onPressed: () {
        Navigator.push(
          context,
          MaterialPageRoute(builder: (context) => const SettingStorageRoute()),
        );
      },
    ),
  );
}

class CustomHalfCircleClipper extends CustomClipper<Rect> {
  @override
  Rect getClip(Size size) {
    return Rect.fromLTWH(size.width * 0.4, 0, size.width, size.height);
  }

  @override
  bool shouldReclip(CustomClipper<Rect> oldClipper) {
    return true;
  }
}

class _CustomScaleGestureRecognizer extends ScaleGestureRecognizer {}


class _DayPhotosRoute extends StatelessWidget {
  const _DayPhotosRoute({
    required this.title,
    required this.indices,
    required this.useLocal,
  });
  final String title;
  final List<int> indices;
  final bool useLocal;

  @override
  Widget build(BuildContext context) {
    final all = useLocal ? assetModel.localAssets : assetModel.remoteAssets;
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: GridView.builder(
        padding: const EdgeInsets.all(6),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 3,
          mainAxisSpacing: 4,
          crossAxisSpacing: 4,
        ),
        itemCount: indices.length,
        itemBuilder: (_, k) {
          final i = indices[k];
          final a = all[i];
          if (!a.loadThumbnailFinished()) a.thumbnailDataAsync();
          return GestureDetector(
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => GalleryViewerRoute(
                  useLocal: useLocal,
                  originIndex: i,
                ),
              ),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: a.loadThumbnailFinished()
                  ? Image(image: a.thumbnailProvider(), fit: BoxFit.cover)
                  : Container(
                      color: Theme.of(context)
                          .colorScheme
                          .surfaceContainerHighest),
            ),
          );
        },
      ),
    );
  }
}
