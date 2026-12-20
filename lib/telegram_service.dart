import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:photo_manager/photo_manager.dart';
import 'package:pointycastle/export.dart';

import 'package:img_syncer/asset.dart';
import 'package:img_syncer/state_model.dart';
import 'package:img_syncer/telegram_db.dart';
import 'package:img_syncer/wdfotos_settings.dart';

/// Errores con código estable; la interfaz los traduce.
class TelegramException implements Exception {
  TelegramException(this.code, [this.detail = '']);
  final String code; // notConfigured | needPassword | tooLarge | api
  final String detail;
  @override
  String toString() => detail.isEmpty ? code : '$code: $detail';
}

class TelegramUploadResult {
  int uploaded = 0;
  int skipped = 0;
  int failed = 0;
  final List<String> errors = [];
}

/// Respuesta de sendDocument/sendPhoto. Clase en vez de record porque
/// el paquete tiene versión de lenguaje 2.19 (environment.sdk en
/// pubspec.yaml) y los records son sintaxis de Dart 3: con un record
/// aquí la compilación falla («records language feature»).
class _SentFile {
  const _SentFile({this.messageId, this.fileId, this.fileUniqueId});
  final int? messageId;
  final String? fileId;
  final String? fileUniqueId;
}

/// Cifrado de los archivos que van a Telegram.
///
/// Formato `.aes`: cabecera `WDF1` + sal (16) + nonce (12) +
/// AES-256-GCM(cifrado‖tag 16). Clave: PBKDF2-HMAC-SHA256, 120 000
/// iteraciones, 32 bytes, desde la contraseña de cifrado de wdFotos
/// (la misma de las nubes). AAD fija `wdFotos-telegram-v1`.
/// Para descifrar fuera de la app basta reproducir este formato.
class TelegramCrypto {
  static const int iterations = 120000;
  static final Uint8List _magic = Uint8List.fromList(utf8.encode('WDF1'));
  static final Uint8List _aad =
      Uint8List.fromList(utf8.encode('wdFotos-telegram-v1'));

  static Uint8List _key(String password, Uint8List salt) {
    final derivator = PBKDF2KeyDerivator(HMac(SHA256Digest(), 64));
    derivator.init(Pbkdf2Parameters(salt, iterations, 32));
    return derivator.process(Uint8List.fromList(utf8.encode(password)));
  }

  static Uint8List encrypt(Uint8List plain, String password) {
    final rnd = Random.secure();
    final salt =
        Uint8List.fromList(List.generate(16, (_) => rnd.nextInt(256)));
    final nonce =
        Uint8List.fromList(List.generate(12, (_) => rnd.nextInt(256)));
    final cipher = GCMBlockCipher(AESEngine());
    cipher.init(
        true, AEADParameters(KeyParameter(_key(password, salt)), 128, nonce, _aad));
    final out = Uint8List(cipher.getOutputSize(plain.length));
    var len = cipher.processBytes(plain, 0, plain.length, out, 0);
    len += cipher.doFinal(out, len);
    final result = BytesBuilder()
      ..add(_magic)
      ..add(salt)
      ..add(nonce)
      ..add(Uint8List.sublistView(out, 0, len));
    return result.toBytes();
  }

  static Uint8List decrypt(Uint8List data, String password) {
    if (data.length < 4 + 16 + 12 + 16 ||
        data[0] != _magic[0] ||
        data[1] != _magic[1] ||
        data[2] != _magic[2] ||
        data[3] != _magic[3]) {
      throw TelegramException('api', 'formato .aes no reconocido');
    }
    final salt = Uint8List.sublistView(data, 4, 20);
    final nonce = Uint8List.sublistView(data, 20, 32);
    final body = Uint8List.sublistView(data, 32);
    final cipher = GCMBlockCipher(AESEngine());
    cipher.init(false,
        AEADParameters(KeyParameter(_key(password, salt)), 128, nonce, _aad));
    final out = Uint8List(cipher.getOutputSize(body.length));
    var len = cipher.processBytes(body, 0, body.length, out, 0);
    len += cipher.doFinal(out, len);
    return Uint8List.sublistView(out, 0, len);
  }
}

/// Subida a Telegram con la Bot API.
///
/// - Original SIEMPRE con `sendDocument` (calidad original, sin la
///   compresión de `sendPhoto`); límite de la Bot API: 50 MB por bot.
/// - Vista previa pequeña: `sendPhoto` si va en claro; si va cifrada,
///   `sendDocument` con `<nombre>.preview.jpg.aes` (Telegram no puede
///   mostrar un JPEG cifrado, y no se filtra ninguna miniatura en claro).
/// - Por defecto todo va cifrado AES-256-GCM (`.aes`); solo va en claro
///   si el usuario desactiva explícitamente el interruptor en ajustes.
/// - Tema/hilo del grupo: `message_thread_id` si está configurado.
/// - Cada subida se anota en el JSON local y se duplica al WebDAV del
///   usuario (nunca a Telegram).
class TelegramService {
  TelegramService._();

  static const int maxBotFileBytes = 50 * 1024 * 1024;

  static String get _token => WdFotosSettings.telegramToken;
  static String get _chatId => WdFotosSettings.telegramChatId;
  static int? get _topicId => int.tryParse(WdFotosSettings.telegramTopicId);

  static void _requireConfigured() {
    if (!WdFotosSettings.telegramConfigured) {
      throw TelegramException('notConfigured');
    }
  }

  /// Comprueba token/chat con getMe + getChat. Devuelve el nombre del bot.
  static Future<String> testConnection() async {
    _requireConfigured();
    final me = await _getJson('getMe');
    await _getJson('getChat', {'chat_id': _chatId});
    final result = me['result'];
    if (result is Map) {
      return (result['username'] ?? result['first_name'] ?? '').toString();
    }
    return '';
  }

  static Future<Map<String, dynamic>> _getJson(String method,
      [Map<String, String> params = const {}]) async {
    final uri = Uri.https(
        'api.telegram.org', '/bot$_token/$method', params.isEmpty ? null : params);
    final r = await http.get(uri).timeout(const Duration(seconds: 30));
    final data = jsonDecode(r.body);
    if (data is! Map || data['ok'] != true) {
      throw TelegramException(
          'api', data is Map ? '${data['description'] ?? r.statusCode}' : '${r.statusCode}');
    }
    return Map<String, dynamic>.from(data);
  }

  /// URL temporal de descarga de un file_id (para ver la vista previa
  /// en claro dentro de la app). El token va en la URL: no se guarda.
  static Future<String?> fileDownloadUrl(String fileId) async {
    _requireConfigured();
    try {
      final data = await _getJson('getFile', {'file_id': fileId});
      final result = data['result'];
      final path = result is Map ? result['file_path']?.toString() : null;
      if (path == null || path.isEmpty) return null;
      return 'https://api.telegram.org/file/bot$_token/$path';
    } catch (_) {
      return null;
    }
  }

  /// Fusiona el histórico con la copia WebDAV (al abrir la app y al
  /// entrar en los ajustes/historial de Telegram).
  static Future<void> refreshDb() async {
    final db = TelegramDb.instance;
    await db.loadLocal();
    if (WdFotosSettings.telegramWebDavUrl.isNotEmpty) {
      await db.mergeFromWebDav(
        WdFotosSettings.telegramWebDavUrl,
        WdFotosSettings.telegramWebDavUser,
        WdFotosSettings.telegramWebDavPassword,
      );
    }
  }

  static Future<void> _pushDb() async {
    if (WdFotosSettings.telegramWebDavUrl.isEmpty) return;
    await TelegramDb.instance.pushToWebDav(
      WdFotosSettings.telegramWebDavUrl,
      WdFotosSettings.telegramWebDavUser,
      WdFotosSettings.telegramWebDavPassword,
    );
  }

  /// Sube [assets] (locales). Con [onlyNew] salta lo que ya consta en
  /// el histórico (misma huella nombre|fecha|tamaño, de cualquier
  /// dispositivo). Sin [onlyNew] sube todo lo pasado: «sincronizar
  /// todo» y la selección explícita usan ese modo.
  static Future<TelegramUploadResult> uploadAssets(
    List<Asset> assets, {
    bool onlyNew = false,
    void Function(int done, int total, int failed)? onProgress,
    bool Function()? shouldStop,
  }) async {
    _requireConfigured();
    final encrypt = WdFotosSettings.telegramEncryptByDefault;
    final password = settingModel.encryptionPassword;
    if (encrypt && password.isEmpty) {
      // Cifrar por defecto sin contraseña: se bloquea, no se sube en claro.
      throw TelegramException('needPassword');
    }
    await refreshDb();
    final deviceId = await TelegramDevice.id();
    final deviceName = await TelegramDevice.name();
    final result = TelegramUploadResult();
    var done = 0;
    for (final asset in assets) {
      if (shouldStop?.call() == true) break;
      try {
        final uploaded = await _uploadOne(
          asset,
          encrypt: encrypt,
          password: password,
          deviceId: deviceId,
          deviceName: deviceName,
          skipIfKnown: onlyNew,
        );
        if (uploaded) {
          result.uploaded++;
        } else {
          result.skipped++;
        }
      } catch (e) {
        result.failed++;
        result.errors.add(e.toString());
      }
      done++;
      onProgress?.call(done, assets.length, result.failed);
    }
    if (result.uploaded > 0) {
      await _pushDb();
    }
    return result;
  }

  static Future<bool> _uploadOne(
    Asset asset, {
    required bool encrypt,
    required String password,
    required String deviceId,
    required String deviceName,
    required bool skipIfKnown,
  }) async {
    final entity = asset.local;
    if (entity == null) {
      throw TelegramException('api', 'solo se sube desde Local');
    }
    final file = await entity.originFile;
    if (file == null) {
      throw TelegramException('api', 'archivo local no disponible');
    }
    final name = await asset.name();
    final date = asset.dateCreated().toIso8601String();
    final size = await file.length();
    final fingerprint = '$name|$date|$size';
    if (skipIfKnown && TelegramDb.instance.containsFingerprint(fingerprint)) {
      return false;
    }
    if (size > maxBotFileBytes) {
      throw TelegramException('tooLarge', name);
    }
    final caption = _caption(
      name: name,
      date: date,
      deviceId: deviceId,
      deviceName: deviceName,
      encrypted: encrypt,
    );

    // 1) Vista previa pequeña.
    int? previewMessageId;
    String? previewFileId;
    final thumb = await entity.thumbnailDataWithSize(
        const ThumbnailSize(320, 320),
        quality: 70);
    if (thumb != null && thumb.isNotEmpty) {
      if (encrypt) {
        final enc = TelegramCrypto.encrypt(thumb, password);
        final msg = await _sendFile(
          method: 'sendDocument',
          field: 'document',
          filename: '$name.preview.jpg.aes',
          bytes: enc,
          caption: caption,
        );
        previewMessageId = msg.messageId;
        previewFileId = msg.fileId;
      } else {
        final msg = await _sendFile(
          method: 'sendPhoto',
          field: 'photo',
          filename: '$name.preview.jpg',
          bytes: thumb,
          caption: caption,
        );
        previewMessageId = msg.messageId;
        previewFileId = msg.fileId;
      }
    }

    // 2) Original en calidad completa, como documento.
    final originalBytes = await file.readAsBytes();
    final payload =
        encrypt ? TelegramCrypto.encrypt(originalBytes, password) : originalBytes;
    if (payload.length > maxBotFileBytes) {
      throw TelegramException('tooLarge', name);
    }
    final msg = await _sendFile(
      method: 'sendDocument',
      field: 'document',
      filename: encrypt ? '$name.aes' : name,
      bytes: payload,
      caption: caption,
    );

    await TelegramDb.instance.upsert(TelegramEntry(
      key: '$deviceId:${entity.id}',
      localId: entity.id,
      name: name,
      date: date,
      uploadedAt: DateTime.now().toIso8601String(),
      deviceId: deviceId,
      deviceName: deviceName,
      encrypted: encrypt,
      topicId: _topicId,
      size: size,
      mimeType: await asset.mimeType(),
      originalMessageId: msg.messageId,
      originalFileId: msg.fileId,
      originalFileUniqueId: msg.fileUniqueId,
      previewMessageId: previewMessageId,
      previewFileId: previewFileId,
    ));
    return true;
  }

  static String _caption({
    required String name,
    required String date,
    required String deviceId,
    required String deviceName,
    required bool encrypted,
  }) {
    final shortId = deviceId.length > 8 ? deviceId.substring(0, 8) : deviceId;
    final text = '$name\n'
        '${date.substring(0, 10)} · $deviceName ($shortId)'
        '${encrypted ? ' · AES-256-GCM' : ''}\n'
        'wdFotos|v1|device=$deviceId|enc=${encrypted ? 1 : 0}';
    return text.length > 1024 ? text.substring(0, 1024) : text;
  }

  static Future<_SentFile> _sendFile({
    required String method,
    required String field,
    required String filename,
    required Uint8List bytes,
    required String caption,
  }) async {
    for (var attempt = 0; attempt < 3; attempt++) {
      final req = http.MultipartRequest(
          'POST', Uri.https('api.telegram.org', '/bot$_token/$method'));
      req.fields['chat_id'] = _chatId;
      final topic = _topicId;
      if (topic != null) {
        req.fields['message_thread_id'] = topic.toString();
      }
      req.fields['caption'] = caption;
      req.files.add(http.MultipartFile.fromBytes(field, bytes,
          filename: filename));
      final streamed =
          await req.send().timeout(const Duration(minutes: 5));
      final body = await streamed.stream.bytesToString();
      final data = jsonDecode(body);
      if (data is Map && data['ok'] == true) {
        final result = data['result'];
        int? messageId;
        String? fileId;
        String? fileUniqueId;
        if (result is Map) {
          messageId =
              result['message_id'] is int ? result['message_id'] as int : null;
          final doc = result['document'];
          if (doc is Map) {
            fileId = doc['file_id']?.toString();
            fileUniqueId = doc['file_unique_id']?.toString();
          }
          final photo = result['photo'];
          if (photo is List && photo.isNotEmpty && photo.last is Map) {
            final last = photo.last as Map;
            fileId = last['file_id']?.toString();
            fileUniqueId = last['file_unique_id']?.toString();
          }
        }
        return _SentFile(
          messageId: messageId,
          fileId: fileId,
          fileUniqueId: fileUniqueId,
        );
      }
      // 429: respetar retry_after de la Bot API y reintentar.
      final params = data is Map ? data['parameters'] : null;
      final retryAfter =
          params is Map && params['retry_after'] is int
              ? params['retry_after'] as int
              : null;
      if (streamed.statusCode == 429 && retryAfter != null && attempt < 2) {
        await Future<void>.delayed(Duration(seconds: retryAfter + 1));
        continue;
      }
      throw TelegramException('api',
          data is Map ? '${data['description'] ?? streamed.statusCode}' : body);
    }
    throw TelegramException('api', 'demasiados reintentos (429)');
  }
}
