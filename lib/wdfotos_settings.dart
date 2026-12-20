import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:img_syncer/event_bus.dart';
import 'package:img_syncer/global.dart';
import 'package:img_syncer/secure_store.dart';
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
  String drive; // SMB | WebDAV | NFS | Telegram
  Map<String, String> fields;

  bool get isTelegram => drive == 'Telegram';

  /// JSON persistido/exportado: SIN contraseñas. Viven en el almacén
  /// seguro (SecureStore, clave por id) y solo están en memoria en
  /// [fields] mientras la app corre.
  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'drive': drive,
        'fields': {
          for (final e in fields.entries)
            if (e.key != 'password') e.key: e.value,
        },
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
    if (isTelegram) {
      final topic = fields['topicId'] ?? '';
      return topic.isEmpty ? 'Telegram' : 'Telegram · topic $topic';
    }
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

  static const String telegramStorageId = 'telegram';

  // --- Telegram (fase 5) ---
  // No secreto (SharedPreferences): tema/hilo, cifrar por defecto y la
  // URL/usuario del WebDAV donde se copia el JSON del histórico.
  // Secreto (SecureStore/Keystore, solo en memoria aquí): token del bot,
  // Chat ID y contraseña de ese WebDAV.
  static String telegramTopicId = '';
  static bool telegramEncryptByDefault = true;
  static String telegramWebDavUrl = '';
  static String telegramWebDavUser = '';
  static String telegramToken = '';
  static String telegramChatId = '';
  static String telegramWebDavPassword = '';

  // Cliente de cuenta Telegram (TDLib): api_id/api_hash/teléfono solo
  // en SecureStore; en memoria mientras la app corre. Con sesión
  // iniciada se sube hasta 2 GB, sin el límite de 50 MB del bot.
  static String telegramApiId = '';
  static String telegramApiHash = '';
  static String telegramPhone = '';
  // Destino elegido para subir con la cuenta (grupo/canal/chat).
  // Vacío = Mensajes guardados. No es secreto: va en preferencias.
  static String telegramTargetChatId = '';
  static String telegramTargetChatTitle = '';

  static bool get telegramBotConfigured =>
      telegramToken.isNotEmpty && telegramChatId.isNotEmpty;

  static bool get telegramClientConfigured =>
      telegramApiId.isNotEmpty &&
      telegramApiHash.isNotEmpty &&
      telegramPhone.isNotEmpty;

  /// La nube Telegram está disponible con bot o con cuenta cliente.
  static bool get telegramConfigured =>
      telegramBotConfigured || telegramClientConfigured;

  static CloudStorageConfig? get telegramStorage {
    for (final s in storages) {
      if (s.id == telegramStorageId) return s;
    }
    return null;
  }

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
    settingModel.localViewStyle =
        prefs.getString('wd_view_style_local') ?? 'sections';
    settingModel.cloudViewStyle =
        prefs.getString('wd_view_style_cloud') ?? 'grid';
    final theme = prefs.getString('wd_theme');
    settingModel.themeMode =
        (theme == 'oscuro' || theme == 'amoled') ? theme! : 'claro';
    settingModel.accentColorValue = prefs.getInt('seed_color');
    if (settingModel.accentColorValue != null) {
      seedColor = Color(settingModel.accentColorValue!);
    }
    settingModel.showEncryptedAlways =
        prefs.getBool('wd_show_encrypted_always') ?? false;
    settingModel.onlyEncrypted = prefs.getBool('wd_only_encrypted') ?? false;
    settingModel.showStorageTags =
        prefs.getBool('wd_show_storage_tags') ?? false;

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
    // Contraseñas de nubes: si el JSON antiguo las traía en claro se
    // mueven al almacén seguro; si no, se leen de él a memoria. El
    // _saveStorages de abajo reescribe el JSON ya sin contraseñas.
    for (final s in storages) {
      final plain = s.fields['password'] ?? '';
      if (plain.isNotEmpty) {
        await SecureStore.write(
            SecureStore.storagePasswordKey(s.id), plain);
      } else {
        final stored =
            await SecureStore.read(SecureStore.storagePasswordKey(s.id));
        if (stored.isNotEmpty) s.fields['password'] = stored;
      }
    }
    telegramTopicId = prefs.getString('wd_telegram_topic_id') ?? '';
    telegramEncryptByDefault =
        prefs.getBool('wd_telegram_encrypt') ?? true;
    telegramWebDavUrl = prefs.getString('wd_telegram_webdav_url') ?? '';
    telegramWebDavUser = prefs.getString('wd_telegram_webdav_user') ?? '';
    telegramToken = await SecureStore.read(SecureStore.telegramToken);
    telegramChatId = await SecureStore.read(SecureStore.telegramChatId);
    telegramWebDavPassword =
        await SecureStore.read(SecureStore.telegramWebDavPassword);
    telegramApiId = await SecureStore.read(SecureStore.telegramApiId);
    telegramApiHash = await SecureStore.read(SecureStore.telegramApiHash);
    telegramPhone = await SecureStore.read(SecureStore.telegramPhone);
    telegramTargetChatId = prefs.getString('wd_telegram_target_chat_id') ?? '';
    telegramTargetChatTitle = prefs.getString('wd_telegram_target_chat_title') ?? '';
    _ensureTelegramEntry();
    final secureEncPw =
        await SecureStore.read(SecureStore.encryptionPassword);
    if (secureEncPw.isNotEmpty && settingModel.encryptionPassword.isEmpty) {
      settingModel.setEncryptionPassword(secureEncPw);
    }
    defaultStorageId = prefs.getString('wd_default_storage_id') ??
        (storages.isEmpty ? null : storages.first.id);
    viewStorageId = prefs.getString('wd_view_storage_id') ?? defaultStorageId;
    if (!storages.any((s) => s.id == defaultStorageId)) {
      defaultStorageId = storages.isEmpty ? null : storages.first.id;
    }
    if (!storages.any((s) => s.id == viewStorageId)) {
      viewStorageId = defaultStorageId;
    }
    await _saveStorages(prefs);
    settingModel.notifySettingsChanged();
  }

  /// Telegram aparece como un almacenamiento más en la lista en cuanto
  /// hay token y Chat ID; puede ser predeterminada y/o de visionado
  /// (el visionado muestra el histórico del JSON, no el servidor Go).
  static void _ensureTelegramEntry() {
    final existing = telegramStorage;
    if (!telegramConfigured) {
      if (existing != null) storages.remove(existing);
      return;
    }
    final fields = <String, String>{
      'topicId': telegramTopicId,
      'encrypt': telegramEncryptByDefault.toString(),
      'webdavUrl': telegramWebDavUrl,
      'webdavUser': telegramWebDavUser,
    };
    if (existing == null) {
      storages.add(CloudStorageConfig(
        id: telegramStorageId,
        name: 'Telegram',
        drive: 'Telegram',
        fields: fields,
      ));
    } else {
      existing.fields = fields;
    }
  }

  /// Guarda las credenciales del cliente de cuenta Telegram solo en
  /// el almacén seguro del dispositivo.
  static Future<void> saveTelegramClientConfig({
    required String apiId,
    required String apiHash,
    required String phone,
  }) async {
    telegramApiId = apiId.trim();
    telegramApiHash = apiHash.trim();
    telegramPhone = phone.trim();
    await SecureStore.write(SecureStore.telegramApiId, telegramApiId);
    await SecureStore.write(SecureStore.telegramApiHash, telegramApiHash);
    await SecureStore.write(SecureStore.telegramPhone, telegramPhone);
    final prefs = await SharedPreferences.getInstance();
    _ensureTelegramEntry();
    if (telegramConfigured) {
      defaultStorageId ??= telegramStorageId;
      viewStorageId ??= telegramStorageId;
      settingModel.setRemoteStorageSetted(true);
    }
    await _saveStorages(prefs);
    settingModel.notifySettingsChanged();
  }

  static Future<void> saveTelegramTarget(String chatId, String title) async {
    telegramTargetChatId = chatId.trim();
    telegramTargetChatTitle = title.trim();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('wd_telegram_target_chat_id', telegramTargetChatId);
    await prefs.setString('wd_telegram_target_chat_title', telegramTargetChatTitle);
    settingModel.notifySettingsChanged();
  }

  static Future<void> saveTelegramConfig({
    required String token,
    required String chatId,
    required String topicId,
    required bool encryptByDefault,
    required String webDavUrl,
    required String webDavUser,
    required String webDavPassword,
  }) async {
    telegramToken = token.trim();
    telegramChatId = chatId.trim();
    telegramTopicId = topicId.trim();
    telegramEncryptByDefault = encryptByDefault;
    telegramWebDavUrl = webDavUrl.trim();
    telegramWebDavUser = webDavUser.trim();
    telegramWebDavPassword = webDavPassword;
    await SecureStore.write(SecureStore.telegramToken, telegramToken);
    await SecureStore.write(SecureStore.telegramChatId, telegramChatId);
    await SecureStore.write(
        SecureStore.telegramWebDavPassword, telegramWebDavPassword);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('wd_telegram_topic_id', telegramTopicId);
    await prefs.setBool('wd_telegram_encrypt', telegramEncryptByDefault);
    await prefs.setString('wd_telegram_webdav_url', telegramWebDavUrl);
    await prefs.setString('wd_telegram_webdav_user', telegramWebDavUser);
    _ensureTelegramEntry();
    if (telegramConfigured) {
      defaultStorageId ??= telegramStorageId;
      viewStorageId ??= telegramStorageId;
      settingModel.setRemoteStorageSetted(true);
    } else {
      if (defaultStorageId == telegramStorageId) {
        defaultStorageId = storages.isEmpty ? null : storages.first.id;
      }
      if (viewStorageId == telegramStorageId) {
        viewStorageId = defaultStorageId;
      }
    }
    await _saveStorages(prefs);
    settingModel.notifySettingsChanged();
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
    for (final s in storages) {
      final pw = s.fields['password'];
      if (pw != null) {
        await SecureStore.write(SecureStore.storagePasswordKey(s.id), pw);
      }
    }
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
    await SecureStore.delete(SecureStore.storagePasswordKey(id));
    if (id == telegramStorageId) {
      // Borrar Telegram de la lista borra también sus secretos.
      telegramToken = '';
      telegramChatId = '';
      telegramWebDavPassword = '';
      await SecureStore.delete(SecureStore.telegramToken);
      await SecureStore.delete(SecureStore.telegramChatId);
      await SecureStore.delete(SecureStore.telegramWebDavPassword);
    }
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
    if (config.isTelegram) {
      // Telegram no pasa por el servidor Go: no se toca el drive activo
      // (la última nube Go sigue aplicada para cuando se vuelva a ella).
      _appliedStorageId = config.id;
      settingModel.setRemoteStorageSetted(telegramConfigured);
      return;
    }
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
    // Copia en el almacén seguro; la de prefs la sigue leyendo el
    // servidor Go local para cifrar antes de subir a las nubes.
    await SecureStore.write(SecureStore.encryptionPassword, password);
    await prefs.setString('encryption_password', password);
    settingModel.notifySettingsChanged();
  }

  /// Tema claro / oscuro / AMOLED (negro puro), persistido en wd_theme.
  static Future<void> setThemeMode(String mode) async {
    settingModel.themeMode = mode;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('wd_theme', mode);
    settingModel.notifySettingsChanged();
  }

  /// Color de acento elegido por el usuario: gana al color dinámico.
  static Future<void> setAccentColor(Color color) async {
    final value = color.toARGB32();
    settingModel.accentColorValue = value;
    seedColor = color;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('seed_color', value);
    settingModel.notifySettingsChanged();
  }

  /// Si es false, los cifrados solo se ven en el área «Solo cifrados».
  static Future<void> setShowEncryptedAlways(bool enabled) async {
    settingModel.showEncryptedAlways = enabled;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('wd_show_encrypted_always', enabled);
    settingModel.notifySettingsChanged();
  }

  static Future<void> setOnlyEncrypted(bool enabled) async {
    settingModel.onlyEncrypted = enabled;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('wd_only_encrypted', enabled);
    settingModel.notifySettingsChanged();
  }

  static Future<void> setShowStorageTags(bool enabled) async {
    settingModel.showStorageTags = enabled;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('wd_show_storage_tags', enabled);
    settingModel.notifySettingsChanged();
  }

  static Future<void> setNotifications(bool enabled) async {
    settingModel.notificationsEnabled = enabled;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('wd_notifications', enabled);
    settingModel.notifySettingsChanged();
  }

  /// Exporta la configuración a un JSON elegido por el usuario.
  /// SIN secretos: ni contraseñas de nubes, ni token/Chat ID de
  /// Telegram, ni contraseña de cifrado (viven en el Keystore y no
  /// salen del dispositivo; al importar en otro hay que reescribirlos).
  static Future<bool> exportConfig() async {
    final prefs = await SharedPreferences.getInstance();
    final data = <String, dynamic>{
      'app': 'wdFotos',
      'configVersion': 1,
      'appVersion': '1.0.4',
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
      'telegramTopicId': telegramTopicId,
      'telegramEncryptByDefault': telegramEncryptByDefault,
      'telegramWebDavUrl': telegramWebDavUrl,
      'telegramWebDavUser': telegramWebDavUser,
      'seedColor': prefs.getInt('seed_color'),
      'themeMode': settingModel.themeMode,
      'showEncryptedAlways': settingModel.showEncryptedAlways,
      'onlyEncrypted': settingModel.onlyEncrypted,
      'showStorageTags': settingModel.showStorageTags,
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
    // Exportaciones antiguas traían la contraseña de cifrado; las
    // nuevas no. Si viene, se acepta y pasa también al almacén seguro.
    if (data['encryptionPassword'] != null) {
      final pw = data['encryptionPassword'].toString();
      await prefs.setString('encryption_password', pw);
      await SecureStore.write(SecureStore.encryptionPassword, pw);
    }
    if (data['telegramTopicId'] != null) {
      await prefs.setString(
          'wd_telegram_topic_id', data['telegramTopicId'].toString());
    }
    if (data['telegramEncryptByDefault'] is bool) {
      await prefs.setBool('wd_telegram_encrypt',
          data['telegramEncryptByDefault'] as bool);
    }
    if (data['telegramWebDavUrl'] != null) {
      await prefs.setString(
          'wd_telegram_webdav_url', data['telegramWebDavUrl'].toString());
    }
    if (data['telegramWebDavUser'] != null) {
      await prefs.setString(
          'wd_telegram_webdav_user', data['telegramWebDavUser'].toString());
    }
    if (data['seedColor'] is int) {
      await prefs.setInt('seed_color', data['seedColor'] as int);
    }
    if (data['themeMode'] != null) {
      await prefs.setString('wd_theme', data['themeMode'].toString());
    }
    if (data['showEncryptedAlways'] is bool) {
      await prefs.setBool(
          'wd_show_encrypted_always', data['showEncryptedAlways'] as bool);
    }
    if (data['onlyEncrypted'] is bool) {
      await prefs.setBool('wd_only_encrypted', data['onlyEncrypted'] as bool);
    }
    if (data['showStorageTags'] is bool) {
      await prefs.setBool(
          'wd_show_storage_tags', data['showStorageTags'] as bool);
    }
    if (data['localViewStyle'] != null) {
      await prefs.setString(
          'wd_view_style_local', data['localViewStyle'].toString());
    }
    if (data['cloudViewStyle'] != null) {
      await prefs.setString(
          'wd_view_style_cloud', data['cloudViewStyle'].toString());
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
