import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:pointycastle/export.dart';

import 'package:img_syncer/asset.dart';
import 'package:img_syncer/state_model.dart';
import 'package:img_syncer/telegram_client_service.dart';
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

  /// Cifra [input] a [output] por trozos, sin cargar el archivo
  /// entero en RAM (para vídeos grandes de la vía cliente, hasta
  /// 2 GB). El formato resultante es el mismo WDF1 de [encrypt].
  static Future<void> encryptFile(
      File input, File output, String password) async {
    final rnd = Random.secure();
    final salt =
        Uint8List.fromList(List.generate(16, (_) => rnd.nextInt(256)));
    final nonce =
        Uint8List.fromList(List.generate(12, (_) => rnd.nextInt(256)));
    final cipher = GCMBlockCipher(AESEngine());
    cipher.init(true,
        AEADParameters(KeyParameter(_key(password, salt)), 128, nonce, _aad));
    final sink = output.openWrite();
    try {
      sink.add(_magic);
      sink.add(salt);
      sink.add(nonce);
      await for (final chunk in input.openRead()) {
        final bytes =
            chunk is Uint8List ? chunk : Uint8List.fromList(chunk);
        final out = Uint8List(cipher.getOutputSize(bytes.length));
        final len = cipher.processBytes(bytes, 0, bytes.length, out, 0);
        if (len > 0) sink.add(Uint8List.sublistView(out, 0, len));
      }
      final tail = Uint8List(16);
      final tailLen = cipher.doFinal(tail, 0);
      if (tailLen > 0) sink.add(Uint8List.sublistView(tail, 0, tailLen));
    } finally {
      await sink.close();
    }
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

/// Subida a Telegram: con cliente de cuenta (TDLib, hasta 2 GB) si
/// la sesión está iniciada, y si no con la Bot API (50 MB).
///
/// - Original SIEMPRE como documento (calidad original, sin la
///   compresión de `sendPhoto`).
/// - Nombre opaco: en Telegram todo se sube como `<aleatorio>.bin`,
///   sin nombre original ni extensión real, y el pie tampoco lleva
///   nombre, fecha ni dispositivo. La correspondencia con el nombre
///   real vive solo en el histórico local/WebDAV. Descifrar fuera de
///   la app sigue igual: el contenido es el formato WDF1 de siempre.
/// - Vista previa pequeña: documento opaco igual que el original
///   (si va cifrada, Telegram no puede mostrarla y no se filtra
///   ninguna miniatura en claro).
/// - Por defecto todo va cifrado AES-256-GCM; solo va en claro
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

  /// true si se puede subir con la cuenta cliente (sesión lista).
  static Future<bool> _useClient() async {
    if (!WdFotosSettings.telegramClientConfigured) return false;
    return TelegramClientService.instance.ensureAuthorized();
  }

  /// Comprueba token/chat con getMe + getChat. Devuelve el nombre del bot.
  static Future<String> testConnection() async {
    _requireConfigured();
    if (!WdFotosSettings.telegramBotConfigured) {
      final ok = await _useClient();
      if (!ok) throw TelegramException('notConfigured');
      return WdFotosSettings.telegramPhone;
    }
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
    final useClient = await _useClient();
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
          useClient: useClient,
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
    required bool useClient,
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
    final maxBytes =
        useClient ? TelegramClientService.maxClientFileBytes : maxBotFileBytes;
    if (size > maxBytes) {
      throw TelegramException('tooLarge', name);
    }
    final caption = _caption(encrypted: encrypt);
    final remoteName = _opaqueName();
    final previewRemoteName = _opaqueName();

    // 1) Vista previa pequeña.
    int? previewMessageId;
    String? previewFileId;
    final thumb = await entity.thumbnailDataWithSize(
        const ThumbnailSize(320, 320),
        quality: 70);
    if (thumb != null && thumb.isNotEmpty) {
      if (encrypt) {
        final enc = TelegramCrypto.encrypt(thumb, password);
        final msg = await _sendPayload(
          useClient: useClient,
          method: 'sendDocument',
          field: 'document',
          filename: previewRemoteName,
          bytes: enc,
          caption: caption,
        );
        previewMessageId = msg.messageId;
        previewFileId = msg.fileId;
      } else {
        final msg = await _sendPayload(
          useClient: useClient,
          method: 'sendPhoto',
          field: 'photo',
          filename: previewRemoteName,
          bytes: thumb,
          caption: caption,
        );
        previewMessageId = msg.messageId;
        previewFileId = msg.fileId;
      }
    }

    // 2) Original en calidad completa, como documento.
    // Con cliente y cifrado se cifra a archivo temporal por trozos
    // (sin cargar vídeos grandes en RAM); en claro se sube el
    // archivo tal cual. Con bot se mantiene el envío en memoria.
    _SentFile msg;
    if (useClient && encrypt) {
      final tmpDir = await getTemporaryDirectory();
      final tmp = File(
          '${tmpDir.path}/wdfotos_${DateTime.now().millisecondsSinceEpoch}.aes');
      try {
        await TelegramCrypto.encryptFile(file, tmp, password);
        if (await tmp.length() >
            TelegramClientService.maxClientFileBytes) {
          throw TelegramException('tooLarge', name);
        }
        msg = await _sendPayload(
          useClient: true,
          method: 'sendDocument',
          field: 'document',
          filename: remoteName,
          filePath: tmp.path,
          caption: caption,
        );
      } finally {
        if (await tmp.exists()) await tmp.delete();
      }
    } else if (useClient) {
      msg = await _sendPayload(
        useClient: true,
        method: 'sendDocument',
        field: 'document',
        filename: remoteName,
        filePath: file.path,
        caption: caption,
      );
    } else {
      final originalBytes = await file.readAsBytes();
      final payload =
          encrypt ? TelegramCrypto.encrypt(originalBytes, password) : originalBytes;
      if (payload.length > maxBotFileBytes) {
        throw TelegramException('tooLarge', name);
      }
      msg = await _sendPayload(
        useClient: false,
        method: 'sendDocument',
        field: 'document',
        filename: remoteName,
        bytes: payload,
        caption: caption,
      );
    }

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
      remoteName: remoteName,
      chatId: useClient
          ? int.tryParse(WdFotosSettings.telegramTargetChatId)
          : int.tryParse(_chatId),
      chatTitle: useClient
          ? (WdFotosSettings.telegramTargetChatTitle.isEmpty
              ? 'Mensajes guardados'
              : WdFotosSettings.telegramTargetChatTitle)
          : null,
    ));
    return true;
  }

  /// Nombre opaco aleatorio para Telegram: 24 caracteres hex y
  /// extensión neutra .bin, sin pista del nombre ni del tipo real.
  static String _opaqueName() {
    final rnd = Random.secure();
    final hex = List.generate(
            12, (_) => rnd.nextInt(256).toRadixString(16).padLeft(2, '0'))
        .join();
    return '$hex.bin';
  }

  static String _caption({
    required bool encrypted,
  }) {
    // Pie sin pistas: ni nombre, ni fecha, ni dispositivo.
    return 'wdFotos${encrypted ? ' · AES-256-GCM' : ''}';
  }

  /// Envía por la vía que toque: cliente de cuenta (archivo en disco,
  /// hasta 2 GB; los bytes pequeños se vuelcan a temporal) o bot.
  static Future<_SentFile> _sendPayload({
    required bool useClient,
    required String method,
    required String field,
    required String filename,
    Uint8List? bytes,
    String? filePath,
    required String caption,
  }) async {
    if (!useClient) {
      return _sendFile(
        method: method,
        field: field,
        filename: filename,
        bytes: bytes!,
        caption: caption,
      );
    }
    var path = filePath;
    File? tmp;
    if (path == null) {
      final tmpDir = await getTemporaryDirectory();
      tmp = File('${tmpDir.path}/$filename');
      await tmp.writeAsBytes(bytes!, flush: true);
      path = tmp.path;
    }
    // TDLib usa el nombre del archivo en disco como nombre en
    // Telegram: si el original va en claro hay que presentarlo con
    // el nombre opaco (enlace simbólico, sin copiar gigas).
    Link? link;
    if (filePath != null &&
        !filePath.endsWith('/$filename')) {
      final tmpDir = await getTemporaryDirectory();
      link = Link('${tmpDir.path}/$filename');
      try {
        if (await link.exists()) await link.delete();
        await link.create(filePath);
        path = link.path;
      } catch (_) {
        link = null;
      }
    }
    try {
      final targetId = int.tryParse(WdFotosSettings.telegramTargetChatId);
      final chatId = targetId ?? int.tryParse(_chatId);
      final sent = await TelegramClientService.instance.sendDocument(
        filePath: path!,
        caption: caption,
        chatId: chatId,
        topicId: _topicId,
      );
      return _SentFile(
        messageId: sent.messageId,
        fileId: sent.fileId,
        fileUniqueId: sent.fileUniqueId,
      );
    } finally {
      if (tmp != null && await tmp.exists()) await tmp.delete();
      if (link != null && await link.exists()) await link.delete();
    }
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
