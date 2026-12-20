import 'dart:io';

import 'package:extended_image/extended_image.dart';
import 'package:flutter/material.dart';
import 'package:img_syncer/background_sync_route.dart';
import 'package:img_syncer/choose_album_route.dart';
import 'package:img_syncer/design_tokens.dart';
import 'package:img_syncer/setting_storage_route.dart';
import 'package:img_syncer/global.dart';
import 'package:img_syncer/l10n/app_localizations.dart';
import 'package:img_syncer/notifications/local_notifier.dart';
import 'package:img_syncer/state_model.dart';
import 'package:img_syncer/telegram_route.dart';
import 'package:img_syncer/theme.dart';
import 'package:img_syncer/wdfotos_backup.dart';
import 'package:img_syncer/wdfotos_settings.dart';
import 'package:img_syncer/wdfotos_icon.dart';
import 'package:provider/provider.dart';
import 'package:photo_manager/photo_manager.dart';

/// 简化版设置页：选择相册、云存储、后台同步、清除缓存、关于。
/// 开源版本，无 Pro 功能门控、无购买入口。
class SettingsRoute extends StatefulWidget {
  const SettingsRoute({Key? key}) : super(key: key);

  @override
  SettingsRouteState createState() => SettingsRouteState();
}

class SettingsRouteState extends State<SettingsRoute> {
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.settings),
      ),
      body: ListView(
        children: [
          tile(
            Icons.folder_outlined,
            l10n.chooseAlbum,
            null,
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (context) => const ChooseAlbumRoute(),
              ),
            ),
          ),
          tile(
            Icons.cloud_outlined,
            l10n.cloudStorage,
            null,
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (context) => const SettingStorageRoute(),
              ),
            ),
          ),
          tile(
            Icons.send_outlined,
            l10n.telegram,
            l10n.telegramDesc,
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (context) => const TelegramRoute(),
              ),
            ),
          ),
          if (Platform.isAndroid)
            tile(
              Icons.cloud_sync_outlined,
              l10n.backgroundSync,
              null,
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => const BackgroundSyncSettingRoute(),
                ),
              ),
            ),
          const Divider(),
          Consumer<SettingModel>(
            builder: (context, model, child) => Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.tv_outlined, size: 28),
                  title: Text(l10n.viewMode,
                      style: Theme.of(context).textTheme.titleLarge),
                  subtitle: Text(model.isTvMode
                      ? l10n.viewModeTv
                      : l10n.viewModeMobile),
                  trailing: SegmentedButton<String>(
                    segments: [
                      ButtonSegment(
                          value: 'movil', label: Text(l10n.viewModeMobile)),
                      ButtonSegment(
                          value: 'tv', label: Text(l10n.viewModeTv)),
                    ],
                    selected: {model.viewMode},
                    onSelectionChanged: (s) =>
                        WdFotosSettings.setViewMode(s.first),
                  ),
                ),
                ListTile(
                  leading: const Icon(Icons.brightness_6_outlined, size: 28),
                  title: Text(l10n.themeMode,
                      style: Theme.of(context).textTheme.titleLarge),
                  subtitle: Text(model.themeMode == 'amoled'
                      ? l10n.themeAmoled
                      : model.themeMode == 'oscuro'
                          ? l10n.themeDark
                          : l10n.themeLight),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: SegmentedButton<String>(
                    segments: [
                      ButtonSegment(
                          value: 'claro', label: Text(l10n.themeLight)),
                      ButtonSegment(
                          value: 'oscuro', label: Text(l10n.themeDark)),
                      ButtonSegment(
                          value: 'amoled', label: Text(l10n.themeAmoled)),
                    ],
                    selected: {model.themeMode},
                    onSelectionChanged: (s) =>
                        WdFotosSettings.setThemeMode(s.first),
                  ),
                ),
                ListTile(
                  leading: const Icon(Icons.palette_outlined, size: 28),
                  title: Text(l10n.accentColor,
                      style: Theme.of(context).textTheme.titleLarge),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      for (final c in seedThemeColors)
                        InkWell(
                          customBorder: const CircleBorder(),
                          onTap: () => WdFotosSettings.setAccentColor(c),
                          child: Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              color: c,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: (model.accentColorValue ??
                                            seedThemeColors[0].toARGB32()) ==
                                        c.toARGB32()
                                    ? Theme.of(context).colorScheme.onSurface
                                    : Colors.transparent,
                                width: 3,
                              ),
                            ),
                            child: (model.accentColorValue ??
                                        seedThemeColors[0].toARGB32()) ==
                                    c.toARGB32()
                                ? const Icon(Icons.check,
                                    color: Colors.white, size: 20)
                                : null,
                          ),
                        ),
                    ],
                  ),
                ),
                SwitchListTile(
                  secondary: const Icon(Icons.notifications_outlined),
                  title: Text(l10n.notifications),
                  subtitle: Text(l10n.notificationsDesc),
                  value: model.notificationsEnabled,
                  onChanged: (v) async {
                    if (v) {
                      await LocalNotifier.requestNotificationPermission();
                    }
                    await WdFotosSettings.setNotifications(v);
                  },
                ),
                _columnsTile(context, l10n.gridColumnsLocal,
                    model.localColumns,
                    (v) => WdFotosSettings.setColumns(local: v)),
                _columnsTile(context, l10n.gridColumnsCloud,
                    model.cloudColumns,
                    (v) => WdFotosSettings.setColumns(cloud: v)),
                const Divider(),
                SwitchListTile(
                  secondary: const Icon(Icons.lock_outlined),
                  title: Text(l10n.encryption),
                  subtitle: Text(l10n.encryptionDesc),
                  value: model.enableEncrypt,
                  onChanged: (v) async {
                    if (v && model.encryptionPassword.isEmpty) {
                      final pw = await _askPassword(context);
                      if (pw == null || pw.isEmpty) return;
                      await WdFotosSettings.setEncryption(true, pw);
                    } else {
                      await WdFotosSettings.setEncryption(
                          v, model.encryptionPassword);
                    }
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.password_outlined),
                  title: Text(l10n.encryptionPassword),
                  subtitle: Text(
                      model.encryptionPassword.isEmpty ? '—' : '••••••••'),
                  onTap: () async {
                    final pw = await _askPassword(context);
                    if (pw != null) {
                      await WdFotosSettings.setEncryption(
                          model.enableEncrypt, pw);
                    }
                  },
                ),
                SwitchListTile(
                  secondary: const Icon(Icons.visibility_outlined),
                  title: Text(l10n.showEncryptedAlways),
                  subtitle: Text(l10n.showEncryptedAlwaysDesc),
                  value: model.showEncryptedAlways,
                  onChanged: (v) =>
                      WdFotosSettings.setShowEncryptedAlways(v),
                ),
                ListTile(
                  leading: const Icon(Icons.cloud_upload_outlined),
                  title: Text(l10n.parallelUploads),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.remove),
                        onPressed: model.parallelUploads > 1
                            ? () => WdFotosSettings.setParallelUploads(
                                model.parallelUploads - 1)
                            : null,
                      ),
                      Text('${model.parallelUploads}'),
                      IconButton(
                        icon: const Icon(Icons.add),
                        onPressed: model.parallelUploads < 8
                            ? () => WdFotosSettings.setParallelUploads(
                                model.parallelUploads + 1)
                            : null,
                      ),
                    ],
                  ),
                ),
                ListTile(
                  leading: const Icon(Icons.filter_alt_outlined),
                  title: Text(l10n.syncFilters),
                  subtitle: Text(
                      '${model.syncFromDate.isEmpty ? '' : '${l10n.syncFromDate}: ${model.syncFromDate}  '}'
                      '${model.syncToDate.isEmpty ? '' : '${l10n.syncToDate}: ${model.syncToDate}'}'),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: SegmentedButton<String>(
                    segments: [
                      ButtonSegment(
                          value: 'all', label: Text(l10n.filterAll)),
                      ButtonSegment(
                          value: 'photos', label: Text(l10n.filterPhotos)),
                      ButtonSegment(
                          value: 'videos', label: Text(l10n.filterVideos)),
                    ],
                    selected: {model.syncFilterType},
                    onSelectionChanged: (s) =>
                        WdFotosSettings.setSyncFilter(type: s.first),
                  ),
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    TextButton(
                      onPressed: () async {
                        final d = await showDatePicker(
                          context: context,
                          initialDate: DateTime.now(),
                          firstDate: DateTime(1990),
                          lastDate: DateTime(2100),
                        );
                        if (d != null) {
                          await WdFotosSettings.setSyncFilter(
                              from: d.toIso8601String().substring(0, 10));
                        }
                      },
                      child: Text(l10n.syncFromDate),
                    ),
                    TextButton(
                      onPressed: () async {
                        final d = await showDatePicker(
                          context: context,
                          initialDate: DateTime.now(),
                          firstDate: DateTime(1990),
                          lastDate: DateTime(2100),
                        );
                        if (d != null) {
                          await WdFotosSettings.setSyncFilter(
                              to: d.toIso8601String().substring(0, 10));
                        }
                      },
                      child: Text(l10n.syncToDate),
                    ),
                    TextButton(
                      onPressed: () => WdFotosSettings.setSyncFilter(
                          from: '', to: ''),
                      child: Text(l10n.clearDates),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const Divider(),
          tile(
            Icons.file_download_outlined,
            l10n.exportConfig,
            l10n.exportConfigDesc,
            onTap: () async {
              final ok = await WdFotosSettings.exportConfig();
              if (ok && context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(l10n.exportConfigDone)));
              }
            },
          ),
          tile(
            Icons.file_upload_outlined,
            l10n.importConfig,
            null,
            onTap: () async {
              final ok = await WdFotosSettings.importConfig();
              if (ok && context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(l10n.importConfigDone)));
                setState(() {});
              }
            },
          ),
          tile(
            Icons.lock_outline,
            l10n.exportFullBackup,
            l10n.exportFullBackupDesc,
            onTap: () async {
              final password = await _askBackupPassword(context);
              if (password == null || password.isEmpty) return;
              try {
                final ok = await WdFotosBackup.exportFull(password);
                if (ok && context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(l10n.exportConfigDone)));
                }
              } catch (e) {
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('${l10n.backupFailed}: $e')));
                }
              }
            },
          ),
          tile(
            Icons.lock_open_outlined,
            l10n.importFullBackup,
            l10n.importFullBackupDesc,
            onTap: () async {
              final password = await _askBackupPassword(context);
              if (password == null || password.isEmpty) return;
              try {
                final ok = await WdFotosBackup.importFull(password);
                if (ok && context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(l10n.importConfigDone)));
                  setState(() {});
                }
              } catch (e) {
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('${l10n.backupFailed}: $e')));
                }
              }
            },
          ),
          const Divider(),
          tile(
            Icons.cleaning_services,
            l10n.clearCache,
            null,
            onTap: () => showClearCacheDialog(context),
          ),
          tile(
            Icons.info,
            l10n.about,
            null,
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (context) => const AboutRoute(),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<String?> _askBackupPassword(BuildContext context) async {
    final controller = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.backupPassword),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l10n.backupWarning),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              obscureText: true,
              autofocus: true,
              decoration: InputDecoration(labelText: l10n.backupPassword),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: const Text('OK'),
          ),
        ],
      ),
    );
    controller.dispose();
    return result;
  }

  Future<String?> _askPassword(BuildContext context) async {
    final controller = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.encryptionPassword),
        content: TextField(
          controller: controller,
          obscureText: true,
          autofocus: true,
          decoration: InputDecoration(labelText: l10n.encryptionPassword),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: Text(l10n.save),
          ),
        ],
      ),
    );
  }

  Widget _viewStyleTile(BuildContext context, AppLocalizations l10n,
      bool local, SettingModel setting) {
    final style = local ? setting.localViewStyle : setting.cloudViewStyle;
    return ListTile(
      leading: Icon(local ? Icons.phone_android : Icons.cloud_outlined),
      title: Text('${l10n.viewStyle} · ${local ? l10n.local : l10n.cloud}'),
      trailing: SegmentedButton<String>(
        segments: [
          ButtonSegment(value: 'grid', label: Text(l10n.gridView)),
          ButtonSegment(value: 'mosaic', label: Text(l10n.mosaicView)),
          ButtonSegment(value: 'calendar', label: Text(l10n.calendarView)),
        ],
        selected: {style},
        onSelectionChanged: (v) =>
            WdFotosSettings.setViewStyle(local, v.first),
      ),
    );
  }

  Widget _columnsTile(BuildContext context, String label, int value,
      void Function(int) onChanged) {
    return ListTile(
      leading: const Icon(Icons.grid_view_outlined, size: 28),
      title: Text(label),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            icon: const Icon(Icons.remove),
            onPressed: value > 2 ? () => onChanged(value - 1) : null,
          ),
          Text('$value'),
          IconButton(
            icon: const Icon(Icons.add),
            onPressed: value < 10 ? () => onChanged(value + 1) : null,
          ),
        ],
      ),
    );
  }

  Widget tile(IconData icon, String title, String? subtitle,
      {Function()? onTap}) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.paddingSmall),
      child: ListTile(
        leading: Icon(
          icon,
          size: 28,
          color: colorScheme.onSurfaceVariant,
        ),
        title: Text(title, style: textTheme.titleLarge),
        subtitle: subtitle != null
            ? Text(subtitle,
                style: textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ))
            : null,
        onTap: onTap,
      ),
    );
  }

  void showClearCacheDialog(BuildContext context) {
    showDialog(
        context: context,
        builder: (context) {
          return Dialog(
            child: SizedBox(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    alignment: Alignment.centerLeft,
                    padding: const EdgeInsets.fromLTRB(30, 20, 20, 5),
                    child: Text(
                      l10n.clearCache,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.fromLTRB(30, 5, 20, 5),
                    child: Text(
                      l10n.clearCacheDescription,
                    ),
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      Container(
                        padding: const EdgeInsets.fromLTRB(0, 0, 20, 5),
                        child: TextButton(
                          onPressed: () {
                            Navigator.of(context).pop();
                          },
                          child: Text(l10n.cancel),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.fromLTRB(0, 0, 20, 5),
                        child: TextButton(
                          onPressed: () {
                            clearDiskCachedImages();
                            PhotoManager.clearFileCache();
                            Navigator.of(context).pop();
                          },
                          child: Text(l10n.yes),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        });
  }
}

/// 简化版关于页：显示应用名与版本（来自 pubspec）。
/// 开源版无 package_info_plus 依赖，无隐藏日志入口。
class AboutRoute extends StatelessWidget {
  const AboutRoute({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    // 版本号在构建时由 pubspec 注入，运行时读取。
    const version = '1.0.6';
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.about),
      ),
      body: ListView(
        children: [
          Padding(
            padding: const EdgeInsets.all(24),
child: const WdFotosIcon(size: 96),
          ),
          Container(
            padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.paddingSmall,
                vertical: AppSpacing.xs),
            child: ListTile(
              title: Text(l10n.appVersion,
                  style: Theme.of(context).textTheme.titleLarge),
              subtitle: Text(
                'wdFotos - $version',
                style: TextStyle(color: Theme.of(context).colorScheme.primary),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
