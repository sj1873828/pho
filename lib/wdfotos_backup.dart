import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:img_syncer/event_bus.dart';
import 'package:img_syncer/secure_store.dart';
import 'package:img_syncer/telegram_client_service.dart';
import 'package:img_syncer/telegram_db.dart';
import 'package:img_syncer/telegram_service.dart';
import 'package:img_syncer/wdfotos_settings.dart';

/// Copia completa de wdFotos en un archivo `.wdfotos` cifrado.
///
/// Dentro va TODO tal cual está: preferencias, nubes con sus
/// contraseñas, secretos de Telegram (token del bot, api_id,
/// api_hash, teléfono), histórico de subidas y el directorio de
/// sesión TDLib, para reinstalar o cambiar de dispositivo sin volver
/// a iniciar sesión en Telegram.
///
/// SEGURIDAD: quien tenga el archivo y su contraseña tiene acceso
/// total a la cuenta de Telegram y a las nubes. Por eso el zip va
/// cifrado entero con AES-256-GCM + PBKDF2 (formato WDF1, el mismo
/// de las fotos) con una contraseña que se pide al exportar y al
/// importar, y hay que guardarlo como una contraseña.
class WdFotosBackup {
  WdFotosBackup._();

  static const List<String> _secureKeys = [
    SecureStore.telegramToken,
    SecureStore.telegramChatId,
    SecureStore.telegramWebDavPassword,
    SecureStore.telegramApiId,
    SecureStore.telegramApiHash,
    SecureStore.telegramPhone,
    SecureStore.encryptionPassword,
  ];

  static Future<Map<String, dynamic>> _collectMeta() async {
    final prefs = await SharedPreferences.getInstance();
    final prefMap = <String, dynamic>{};
    for (final key in prefs.getKeys()) {
      final value = prefs.get(key);
      if (value is String) {
        prefMap[key] = {'t': 's', 'v': value};
      } else if (value is bool) {
        prefMap[key] = {'t': 'b', 'v': value};
      } else if (value is int) {
        prefMap[key] = {'t': 'i', 'v': value};
      } else if (value is double) {
        prefMap[key] = {'t': 'd', 'v': value};
      } else if (value is List<String>) {
        prefMap[key] = {'t': 'l', 'v': value};
      }
    }
    final secure = <String, String>{};
    for (final key in _secureKeys) {
      final value = await SecureStore.read(key);
      if (value.isNotEmpty) secure[key] = value;
    }
    for (final storage in WdFotosSettings.storages) {
      final key = SecureStore.storagePasswordKey(storage.id);
      final value = await SecureStore.read(key);
      if (value.isNotEmpty) secure[key] = value;
    }
    return {
      'app': 'wdFotos',
      'kind': 'full-backup',
      'version': 1,
      'appVersion': '1.0.4',
      'prefs': prefMap,
      'secure': secure,
    };
  }

  /// Exporta la copia completa cifrada con [password]. Devuelve
  /// false si el usuario cancela el selector de archivo.
  static Future<bool> exportFull(String password) async {
    final client = TelegramClientService.instance;
    final wasStarted = client.isStarted;
    // Cierre limpio antes de copiar la sesión: sin archivos abiertos.
    if (wasStarted) await client.closeClient();
    try {
      final archive = Archive();
      final meta = await _collectMeta();
      final metaBytes = utf8.encode(jsonEncode(meta));
      archive.addFile(ArchiveFile('meta.json', metaBytes.length, metaBytes));

      final docs = await getApplicationDocumentsDirectory();
      final history = File('${docs.path}/wdfotos_telegram.json');
      if (await history.exists()) {
        final bytes = await history.readAsBytes();
        archive.addFile(
            ArchiveFile('wdfotos_telegram.json', bytes.length, bytes));
      }

      final tdlibDir = Directory(await client.databaseDirectory());
      if (await tdlibDir.exists()) {
        await for (final entity
            in tdlibDir.list(recursive: true, followLinks: false)) {
          if (entity is File) {
            final rel =
                entity.path.substring(tdlibDir.path.length + 1);
            final bytes = await entity.readAsBytes();
            archive.addFile(
                ArchiveFile('tdlib/$rel', bytes.length, bytes));
          }
        }
      }

      final zip = ZipEncoder().encode(archive);
      if (zip == null) return false;
      final encrypted =
          TelegramCrypto.encrypt(Uint8List.fromList(zip), password);
      final path = await FilePicker.platform.saveFile(
        dialogTitle: 'wdFotos',
        fileName: 'wdfotos-copia.wdfotos',
        type: FileType.custom,
        allowedExtensions: ['wdfotos'],
        bytes: encrypted,
      );
      return path != null;
    } finally {
      // Reabrir la sesión tal como estaba.
      if (wasStarted) await client.start();
    }
  }

  /// Importa una copia `.wdfotos` descifrándola con [password] y
  /// restaurándolo todo, incluida la sesión de Telegram.
  static Future<bool> importFull(String password) async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['wdfotos'],
      withData: true,
    );
    if (result == null || result.files.isEmpty) return false;
    final file = result.files.first;
    Uint8List? bytes = file.bytes;
    if (bytes == null && file.path != null) {
      bytes = await File(file.path!).readAsBytes();
    }
    if (bytes == null) return false;

    // Si la contraseña no es, el descifrado GCM falla aquí y no se
    // toca nada de la instalación actual.
    final zip = TelegramCrypto.decrypt(bytes, password);
    final archive = ZipDecoder().decodeBytes(zip);

    Map<String, dynamic>? meta;
    final tdlibFiles = <String, List<int>>{};
    List<int>? historyBytes;
    for (final entry in archive.files) {
      if (!entry.isFile) continue;
      final content = entry.content as List<int>;
      if (entry.name == 'meta.json') {
        meta = Map<String, dynamic>.from(
            jsonDecode(utf8.decode(content)) as Map);
      } else if (entry.name == 'wdfotos_telegram.json') {
        historyBytes = content;
      } else if (entry.name.startsWith('tdlib/')) {
        tdlibFiles[entry.name.substring(6)] = content;
      }
    }
    if (meta == null || meta['app'] != 'wdFotos') return false;

    final client = TelegramClientService.instance;
    await client.closeClient();
    try {
      // Sesión TDLib: sustituir el directorio entero.
      if (tdlibFiles.isNotEmpty) {
        final tdlibDir = Directory(await client.databaseDirectory());
        if (await tdlibDir.exists()) {
          await tdlibDir.delete(recursive: true);
        }
        await tdlibDir.create(recursive: true);
        for (final e in tdlibFiles.entries) {
          final target = File('${tdlibDir.path}/${e.key}');
          await target.parent.create(recursive: true);
          await target.writeAsBytes(e.value, flush: true);
        }
      }

      // Histórico de subidas.
      if (historyBytes != null) {
        final docs = await getApplicationDocumentsDirectory();
        await File('${docs.path}/wdfotos_telegram.json')
            .writeAsBytes(historyBytes, flush: true);
        await TelegramDb.instance.reloadLocal();
      }

      // Preferencias tal cual.
      final prefs = await SharedPreferences.getInstance();
      final prefMap = meta['prefs'];
      if (prefMap is Map) {
        for (final e in prefMap.entries) {
          final item = e.value;
          if (item is! Map) continue;
          final key = e.key.toString();
          final value = item['v'];
          switch (item['t']) {
            case 's':
              await prefs.setString(key, value.toString());
              break;
            case 'b':
              await prefs.setBool(key, value == true);
              break;
            case 'i':
              if (value is int) await prefs.setInt(key, value);
              break;
            case 'd':
              if (value is num) await prefs.setDouble(key, value.toDouble());
              break;
            case 'l':
              if (value is List) {
                await prefs.setStringList(
                    key, value.map((v) => v.toString()).toList());
              }
              break;
          }
        }
      }

      // Secretos al almacén seguro.
      final secure = meta['secure'];
      if (secure is Map) {
        for (final e in secure.entries) {
          await SecureStore.write(e.key.toString(), e.value.toString());
        }
      }
    } finally {
      await WdFotosSettings.load();
      eventBus.fire(LocalRefreshEvent(refreshUnSync: true));
      eventBus.fire(RemoteRefreshEvent(refreshUnSync: true));
      // Reabrir Telegram con la sesión restaurada: si Telegram la
      // acepta, entra directo sin pedir código.
      await client.start();
    }
    return true;
  }
}
