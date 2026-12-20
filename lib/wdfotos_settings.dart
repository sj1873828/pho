import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:img_syncer/event_bus.dart';
import 'package:img_syncer/global.dart';
import 'package:img_syncer/state_model.dart';

/// Configuración de wdFotos: modo de visionado, columnas, notificaciones,
/// varios almacenamientos (nubes) y exportar/importar configuración.
///
/// El servidor Go incrustado admite un solo drive activo cada vez: la nube
/// predeterminada es el destino de subida/sincronización y la nube de
/// visionado es la que muestra la pestaña Nube. Al cambiar de uso se aplica
/// el almacenamiento correspondiente con [applyStorage].
class CloudStorageConfig {
  CloudStorageConfig({
    required this.id,
    required this.name,
    required this.drive,
    required this.fields,
  });

  final String id;
  String name;
  String drive; // SMB | WebDAV | NFS
  Map<String, String> fields;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'drive': drive,
        'fields': fields,
      };

  factory CloudStorageConfig.fromJson(Map<String, dynamic> json) {
    final rawFields = json['fields'];
    final fields = <String, String>{};
    if (rawFields is Map) {
      rawFields.forEach((k, v) => fields[k.toString()] = v?.toString() ?? '');
    }
    return CloudStorageConfig(
      id: json['id']?.toString() ??
          DateTime.now().millisecondsSinceEpoch.toString(),
      name: json['name']?.toString() ?? 'Nube',
      drive: json['drive']?.toString() ?? 'WebDAV',
      fields: fields,
    );
  }

  String get summary {
    final addr = fields['url'] ?? fields['addr'] ?? '';
    final root = fields['root'] ?? fields['rootPath'] ?? '';
    if (root.isEmpty) return addr;
    return '$addr$root';
  }
}

class WdFotosSettings {
  static List<CloudStorageConfig> storages = [];
  static String? defaultStorageId;
  static String? viewStorageId;
  static String? _appliedStorageId;

  static CloudStorageConfig? get defaultStorage => _byId(defaultStorageId);
  static CloudStorageConfig? get viewStorage =>
      _byId(viewStorageId) ?? defaultStorage;

  static CloudStorageConfig? _byId(String? id) {
    for (final s in storages) {
      if (s.id == id) return s;
    }
    return storages.isEmpty ? null : storages.first;
  }

  /// Carga ajustes y almacenamientos; migra la configuración única antigua.
  static Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    settingModel.viewMode = prefs.getString('wd_view_mode') ?? 'movil';
    final legacyColumns = prefs.getInt('galleryColumCount') ?? 4;
    settingModel.localColumns =
        prefs.getInt('wd_local_columns') ?? legacyColumns;
    settingModel.cloudColumns =
        prefs.getInt('wd_cloud_columns') ?? legacyColumns;
    settingModel.galleryColumCount = settingModel.localColumns;
    settingModel.notificationsEnabled =
        prefs.getBool('wd_notifications') ?? false;
    settingModel.parallelUploads = prefs.getInt('wd_parallel_uploads') ?? 3;
    settingModel.syncFilterType =
        prefs.getString('wd_sync_filter_type') ?? 'all';
    settingModel.syncFromDate = prefs.getString('wd_sync_from') ?? '';
    settingModel.syncToDate = prefs.getString('wd_sync_to') ?? '';

    final raw = prefs.getString('wd_storages_json');
    if (raw != null && raw.isNotEmpty) {
      try {
        final list = jsonDecode(raw) as List;
        storages = list
            .map((e) =>
                CloudStorageConfig.fromJson(Map<String, dynamic>.from(e)))
            .toList();
      } catch (_) {
        storages = [];
      }
    }
    if (storages.isEmpty) {
      final migrated = _migrateLegacy(prefs);
      if (migrated != null) storages = [migrated];
    }
    defaultStorageId = prefs.getString('wd_default_storage_id') ??
        (storages.isEmpty ? null : storages.first.id);
    viewStorageId = prefs.getString('wd_view_storage_id') ?? defaultStorageId;
    await _saveStorages(prefs);
  }

  static CloudStorageConfig? _migrateLegacy(SharedPreferences prefs) {
    final drive = prefs.getString('drive');
    if (drive == 'WebDAV' && (prefs.getString('webdav_url') ?? '').isNotEmpty) {
      return CloudStorageConfig(
        id: 'legacy-webdav',
        name: 'WebDAV',
        drive: 'WebDAV',
        fields: {
          'url': prefs.getString('webdav_url') ?? '',
          'username': prefs.getString('webdav_username') ?? '',
          'password': prefs.getString('webdav_password') ?? '',
          'root': prefs.getString('webdav_root_path') ?? '',
          'insecure': (prefs.getBool('webdav_insecure') ?? true).toString(),
        },
      );
    }
    if (drive == 'NFS' && (prefs.getString('nfs_url') ?? '').isNotEmpty) {
      return CloudStorageConfig(
        id: 'legacy-nfs',
        name: 'NFS',
        drive: 'NFS',
        fields: {
          'url': prefs.getString('nfs_url') ?? '',
          'root': prefs.getString('nfs_root_path') ?? '',
        },
      );
    }
    if ((prefs.getString('addr') ?? '').isNotEmpty) {
      return CloudStorageConfig(
        id: 'legacy-smb',
        name: 'SMB',
        drive: 'SMB',
        fields: {
          'addr': prefs.getString('addr') ?? '',
          'username': prefs.getString('username') ?? '',
          'password': prefs.getString('password') ?? '',
          'share': prefs.getString('share') ?? '',
          'root': prefs.getString('rootPath') ?? '',
        },
      );
    }
    return null;
  }

  static Future<void> _saveStorages([SharedPreferences? p]) async {
    final prefs = p ?? await SharedPreferences.getInstance();
    await prefs.setString(
        'wd_storages_json', jsonEncode(storages.map((s) => s.toJson()).toList()));
    if (defaultStorageId != null) {
      await prefs.setString('wd_default_storage_id', defaultStorageId!);
    }
    if (viewStorageId != null) {
      await prefs.setString('wd_view_storage_id', viewStorageId!);
    }
  }

  static Future<void> saveStorage(CloudStorageConfig config,
      {bool makeDefault = false}) async {
    final i = storages.indexWhere((s) => s.id == config.id);
    if (i >= 0) {
      storages[i] = config;
    } else {
      storages.add(config);
    }
    if (makeDefault || defaultStorageId == null) {
      defaultStorageId = config.id;
    }
    viewStorageId ??= config.id;
    await _saveStorages();
    settingModel.notifySettingsChanged();
  }

  static Future<void> deleteStorage(String id) async {
    storages.removeWhere((s) => s.id == id);
    if (defaultStorageId == id) {
      defaultStorageId = storages.isEmpty ? null : storages.first.id;
    }
    if (viewStorageId == id) viewStorageId = defaultStorageId;
    await _saveStorages();
    settingModel.notifySettingsChanged();
  }

  static Future<void> setDefault(String id) async {
    defaultStorageId = id;
    await _saveStorages();
    settingModel.notifySettingsChanged();
  }

  static Future<void> setView(String id) async {
    viewStorageId = id;
    await _saveStorages();
    settingModel.notifySettingsChanged();
  }

  /// Aplica un almacenamiento como drive activo del servidor Go, escribiendo
  /// también las claves antiguas que lee initDrive().
  static Future<void> applyStorage(CloudStorageConfig? config,
      {bool force = false}) async {
    if (config == null) return;
    if (!force && _appliedStorageId == config.id) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('drive', config.drive);
    final f = config.fields;
    if (config.drive == 'WebDAV') {
      await prefs.setString('webdav_url', f['url'] ?? '');
      await prefs.setString('webdav_username', f['username'] ?? '');
      await prefs.setString('webdav_password', f['password'] ?? '');
      await prefs.setString('webdav_root_path', f['root'] ?? '');
      await prefs.setBool('webdav_insecure', f['insecure'] != 'false');
    } else if (config.drive == 'NFS') {
      await prefs.setString('nfs_url', f['url'] ?? '');
      await prefs.setString('nfs_root_path', f['root'] ?? '');
    } else {
      await prefs.setString('addr', f['addr'] ?? '');
      await prefs.setString('username', f['username'] ?? '');
      await prefs.setString('password', f['password'] ?? '');
      await prefs.setString('share', f['share'] ?? '');
      await prefs.setString('rootPath', f['root'] ?? '');
    }
    _appliedStorageId = config.id;
    await initDrive();
  }

  static Future<void> applyDefault() => applyStorage(defaultStorage);
  static Future<void> applyView() => applyStorage(viewStorage);

  static Future<void> setViewMode(String mode) async {
    settingModel.viewMode = mode;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('wd_view_mode', mode);
    settingModel.notifySettingsChanged();
  }

  static Future<void> setColumns({int? local, int? cloud}) async {
    final prefs = await SharedPreferences.getInstance();
    if (local != null) {
      settingModel.localColumns = local;
      await prefs.setInt('wd_local_columns', local);
    }
    if (cloud != null) {
      settingModel.cloudColumns = cloud;
      await prefs.setInt('wd_cloud_columns', cloud);
    }
    settingModel.notifySettingsChanged();
  }

  static Future<void> setViewStyle(bool local, String style) async {
    final p = await SharedPreferences.getInstance();
    if (local) {
      settingModel.localViewStyle = style;
      await p.setString('wd_view_style_local', style);
      if (style == 'mosaic' && settingModel.localColumns > 3) {
        await setColumns(local: 2);
      }
    } else {
      settingModel.cloudViewStyle = style;
      await p.setString('wd_view_style_cloud', style);
      if (style == 'mosaic' && settingModel.cloudColumns > 3) {
        await setColumns(cloud: 2);
      }
    }
    settingModel.notifySettingsChanged();
  }

  static Future<void> setParallelUploads(int n) async {
    settingModel.parallelUploads = n;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('wd_parallel_uploads', n);
    settingModel.notifySettingsChanged();
  }

  static Future<void> setSyncFilter(
      {String? type, String? from, String? to}) async {
    final prefs = await SharedPreferences.getInstance();
    if (type != null) {
      settingModel.syncFilterType = type;
      await prefs.setString('wd_sync_filter_type', type);
    }
    if (from != null) {
      settingModel.syncFromDate = from;
      await prefs.setString('wd_sync_from', from);
    }
    if (to != null) {
      settingModel.syncToDate = to;
      await prefs.setString('wd_sync_to', to);
    }
    settingModel.notifySettingsChanged();
  }

  /// Cifrado AES-256-GCM en el dispositivo (servidor Go local 127.0.0.1)
  /// antes de subir; la contraseña nunca sale del teléfono.
  static Future<void> setEncryption(bool enabled, String password) async {
    settingModel.setEncryptSwitch(enabled);
    settingModel.setEncryptionType(
        enabled ? EncryptionType.aesGcm : EncryptionType.none);
    settingModel.setEncryptionPassword(password);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('enable_encrypt', enabled);
    await prefs.setInt('encryption_type',
        (enabled ? EncryptionType.aesGcm : EncryptionType.none).index);
    await prefs.setString('encryption_password', password);
    settingModel.notifySettingsChanged();
  }

  static Future<void> setNotifications(bool enabled) async {
    settingModel.notificationsEnabled = enabled;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('wd_notifications', enabled);
    settingModel.notifySettingsChanged();
  }

  /// Exporta toda la configuración a un JSON elegido por el usuario.
  /// Incluye contraseñas de los almacenamientos: guardar en lugar seguro.
  static Future<bool> exportConfig() async {
    final prefs = await SharedPreferences.getInstance();
    final data = <String, dynamic>{
      'app': 'wdFotos',
      'configVersion': 1,
      'appVersion': '1.0.0',
      'viewMode': settingModel.viewMode,
      'localColumns': settingModel.localColumns,
      'cloudColumns': settingModel.cloudColumns,
      'notificationsEnabled': settingModel.notificationsEnabled,
      'parallelUploads': settingModel.parallelUploads,
      'syncFilterType': settingModel.syncFilterType,
      'syncFromDate': settingModel.syncFromDate,
      'syncToDate': settingModel.syncToDate,
      'localViewStyle': settingModel.localViewStyle,
      'cloudViewStyle': settingModel.cloudViewStyle,
      'localFolder': prefs.getString('localFolder') ?? '',
      'defaultStorageId': defaultStorageId,
      'viewStorageId': viewStorageId,
      'storages': storages.map((s) => s.toJson()).toList(),
      'enableEncrypt': prefs.getBool('enable_encrypt') ?? false,
      'encryptionType': prefs.getInt('encryption_type') ?? 0,
      'encryptionPassword': prefs.getString('encryption_password') ?? '',
      'seedColor': prefs.getInt('seed_color'),
      'backgroundSyncEnabled': prefs.getBool('backgroundSyncEnabled'),
      'backgroundSyncInterval': prefs.getInt('backgroundSyncInterval'),
      'backgroundSyncWifiOnly': prefs.getBool('backgroundSyncWifiOnly'),
    };
    final bytes = Uint8List.fromList(utf8.encode(
        const JsonEncoder.withIndent('  ').convert(data)));
    final path = await FilePicker.platform.saveFile(
      dialogTitle: 'wdFotos',
      fileName: 'wdfotos-config.json',
      type: FileType.custom,
      allowedExtensions: ['json'],
      bytes: bytes,
    );
    return path != null;
  }

  static Future<bool> importConfig() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['json'],
      withData: true,
    );
    if (result == null || result.files.isEmpty) return false;
    final file = result.files.first;
    String text;
    if (file.bytes != null) {
      text = utf8.decode(file.bytes!);
    } else if (file.path != null) {
      text = await File(file.path!).readAsString();
    } else {
      return false;
    }
    final data = Map<String, dynamic>.from(jsonDecode(text) as Map);
    if (data['app'] != 'wdFotos') return false;
    final prefs = await SharedPreferences.getInstance();
    if (data['viewMode'] != null) {
      await prefs.setString('wd_view_mode', data['viewMode'].toString());
    }
    if (data['localColumns'] is int) {
      await prefs.setInt('wd_local_columns', data['localColumns'] as int);
    }
    if (data['cloudColumns'] is int) {
      await prefs.setInt('wd_cloud_columns', data['cloudColumns'] as int);
    }
    if (data['parallelUploads'] is int) {
      await prefs.setInt('wd_parallel_uploads', data['parallelUploads'] as int);
    }
    if (data['syncFilterType'] != null) {
      await prefs.setString(
          'wd_sync_filter_type', data['syncFilterType'].toString());
    }
    if (data['syncFromDate'] != null) {
      await prefs.setString('wd_sync_from', data['syncFromDate'].toString());
    }
    if (data['syncToDate'] != null) {
      await prefs.setString('wd_sync_to', data['syncToDate'].toString());
    }
    if (data['notificationsEnabled'] is bool) {
      await prefs.setBool(
          'wd_notifications', data['notificationsEnabled'] as bool);
    }
    if ((data['localFolder'] ?? '').toString().isNotEmpty) {
      await prefs.setString('localFolder', data['localFolder'].toString());
      settingModel.setLocalFolder(data['localFolder'].toString());
    }
    final list = data['storages'];
    if (list is List) {
      storages = list
          .map((e) =>
              CloudStorageConfig.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    }
    defaultStorageId = data['defaultStorageId']?.toString() ??
        (storages.isEmpty ? null : storages.first.id);
    viewStorageId = data['viewStorageId']?.toString() ?? defaultStorageId;
    await prefs.setBool('enable_encrypt', data['enableEncrypt'] == true);
    if (data['encryptionType'] is int) {
      await prefs.setInt('encryption_type', data['encryptionType'] as int);
    }
    await prefs.setString(
        'encryption_password', data['encryptionPassword']?.toString() ?? '');
    if (data['seedColor'] is int) {
      await prefs.setInt('seed_color', data['seedColor'] as int);
    }
    if (data['backgroundSyncEnabled'] is bool) {
      await prefs.setBool(
          'backgroundSyncEnabled', data['backgroundSyncEnabled'] as bool);
    }
    if (data['backgroundSyncInterval'] is int) {
      await prefs.setInt(
          'backgroundSyncInterval', data['backgroundSyncInterval'] as int);
    }
    if (data['backgroundSyncWifiOnly'] is bool) {
      await prefs.setBool(
          'backgroundSyncWifiOnly', data['backgroundSyncWifiOnly'] as bool);
    }
    await _saveStorages(prefs);
    await load();
    _appliedStorageId = null;
    await applyDefault();
    eventBus.fire(LocalRefreshEvent(refreshUnSync: true));
    eventBus.fire(RemoteRefreshEvent(refreshUnSync: true));
    settingModel.notifySettingsChanged();
    return true;
  }
}
