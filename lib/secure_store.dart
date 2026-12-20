import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Secretos de wdFotos fuera de SharedPreferences.
///
/// En Android, flutter_secure_storage cifra los valores con una clave AES
/// guardada en el Android Keystore (la clave nunca sale del Keystore);
/// en iOS usa el Keychain. Aquí viven: el token y el Chat ID de Telegram,
/// la contraseña WebDAV de la copia JSON de Telegram y las contraseñas de
/// los almacenamientos (clave `storage_pw_<id>`), que antes iban en claro
/// dentro de `wd_storages_json` en SharedPreferences.
///
/// Nota honesta: el servidor Go incrustado sigue leyendo las claves
/// antiguas de SharedPreferences (`webdav_password`, `password`,
/// `encryption_password`) al aplicar un almacenamiento, así que una copia
/// de la contraseña activa sigue existiendo ahí mientras ese
/// almacenamiento esté aplicado. Lo que ya no se guarda en claro es el
/// JSON con TODAS las nubes ni la exportación de configuración.
class SecureStore {
  SecureStore._();

  static const FlutterSecureStorage _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(),
    iOptions: IOSOptions(
      accessibility: KeychainAccessibility.first_unlock,
    ),
  );

  static const String telegramToken = 'telegram_bot_token';
  static const String telegramChatId = 'telegram_chat_id';
  static const String telegramWebDavPassword = 'telegram_webdav_password';
  // Cliente de cuenta Telegram (TDLib): api_id, api_hash y teléfono.
  // Solo en el almacén seguro del dispositivo, nunca en el repo.
  static const String telegramApiId = 'telegram_api_id';
  static const String telegramApiHash = 'telegram_api_hash';
  static const String telegramPhone = 'telegram_phone';
  static const String encryptionPassword = 'encryption_password_secure';

  static String storagePasswordKey(String storageId) =>
      'storage_pw_$storageId';

  static Future<String> read(String key) async {
    try {
      return await _storage.read(key: key) ?? '';
    } catch (_) {
      // Sin Keystore disponible (p. ej. escritorio sin llavero): se trata
      // como «no configurado» en vez de romper el arranque.
      return '';
    }
  }

  static Future<void> write(String key, String value) async {
    try {
      if (value.isEmpty) {
        await _storage.delete(key: key);
      } else {
        await _storage.write(key: key, value: value);
      }
    } catch (_) {}
  }

  static Future<void> delete(String key) async {
    try {
      await _storage.delete(key: key);
    } catch (_) {}
  }
}
