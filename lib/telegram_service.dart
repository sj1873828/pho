import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:image/image.dart' as img;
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
  final String code; // notConfigured | needPassword | tooLarge | api |
  // downloadUnavailable | decryptFailed | webDavNotConfigured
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
  const _SentFile(
      {this.messageId, this.chatId, this.fileId, this.fileUniqueId});
  final int? messageId;
  final int? chatId;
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
    try {
      len += cipher.doFinal(out, len);
    } catch (_) {
      // Tag GCM no válido: contraseña distinta o archivo dañado.
      throw TelegramException('decryptFailed');
    }
    return Uint8List.sublistView(out, 0, len);
  }

  /// Descifra [input] (formato WDF1) a [output] por trozos, sin
  /// cargar el archivo entero en RAM. El tag GCM se verifica al
  /// final: si la contraseña no es la de la subida, lanza
  /// TelegramException('decryptFailed') y borra la salida parcial.
  /// Es decir: para ver un vídeo cifrado hay que descifrarlo entero
  /// a un temporal antes de reproducir (no hay streaming cifrado).
  static Future<void> decryptFile(
      File input, File output, String password) async {
    final raf = await input.open();
    Uint8List header;
    try {
      header = await raf.read(32);
    } finally {
      await raf.close();
    }
    if (header.length < 32 ||
        header[0] != _magic[0] ||
        header[1] != _magic[1] ||
        header[2] != _magic[2] ||
        header[3] != _magic[3]) {
      throw TelegramException('decryptFailed', 'formato WDF1 no reconocido');
    }
    final salt = Uint8List.sublistView(header, 4, 20);
    final nonce = Uint8List.sublistView(header, 20, 32);
    final cipher = GCMBlockCipher(AESEngine());
    cipher.init(false,
        AEADParameters(KeyParameter(_key(password, salt)), 128, nonce, _aad));
    final sink = output.openWrite();
    var ok = false;
    try {
      await for (final chunk in input.openRead(32)) {
        final bytes =
            chunk is Uint8List ? chunk : Uint8List.fromList(chunk);
        final out = Uint8List(cipher.getOutputSize(bytes.length));
        final len = cipher.processBytes(bytes, 0, bytes.length, out, 0);
        if (len > 0) sink.add(Uint8List.sublistView(out, 0, len));
      }
      final tail = Uint8List(32);
      final tailLen = cipher.doFinal(tail, 0);
      if (tailLen > 0) sink.add(Uint8List.sublistView(tail, 0, tailLen));
      ok = true;
    } catch (e) {
      if (e is TelegramException) rethrow;
      throw TelegramException('decryptFailed');
    } finally {
      await sink.close();
      if (!ok && await output.exists()) {
        await output.delete();
      }
    }
  }
}

/// Subida a Telegram: con cliente de cuenta (TDLib, hasta 2 GB) si
/// la sesión está iniciada, y si no con la Bot API (50 MB).
///
/// - Original SIEMPRE como documento (calidad original, sin la
///   compresión de `sendPhoto`).
/// - Nombre opaco: en Telegram todo se sube como `<aleatorio>.bin`,
///   sin nombre original ni extensión real, y sin caption: ningún
///   texto acompaña al original ni a la vista previa. La
///   correspondencia con el nombre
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
  static Future<void> refreshDb({bool forceRebuild = false}) async {
    final db = TelegramDb.instance;
    await db.loadLocal();
    if (WdFotosSettings.telegramWebDavUrl.isNotEmpty) {
      await db.mergeFromWebDav(
        WdFotosSettings.telegramWebDavUrl,
        WdFotosSettings.telegramWebDavUser,
        WdFotosSettings.telegramWebDavPassword,
      );
    }
    // Autorreparación: si el índice local está vacío o faltan
    // previews en este dispositivo, se reconstruye desde el
    // historial del chat de Telegram. Sin esto, un índice vacío o
    // roto dejaba Nube → Telegram sin imágenes para siempre aunque
    // las subidas estuvieran perfectas en el canal.
    if (WdFotosSettings.telegramClientConfigured) {
      var need = forceRebuild || db.entries.isEmpty;
      if (!need) {
        need = await db.countLocalPreviews() < db.entries.length;
      }
      if (need) {
        await rebuildIndexFromTelegram(force: forceRebuild);
      }
    }
  }

  static bool _rebuilding = false;
  static DateTime? _lastRebuild;

  static TelegramEntry? _existingEntry(int chatId, int messageId) {
    for (final e in TelegramDb.instance.entries) {
      if (e.chatId != chatId || e.originalMessageId == null) continue;
      final mid = e.originalMessageId!;
      if (mid == messageId ||
          (mid << 20) == messageId ||
          (messageId & 0xFFFFF) == 0 && mid == (messageId >> 20)) {
        return e;
      }
    }
    return null;
  }

  static bool _isWdf1(List<int> b) =>
      b.length > 48 &&
      b[0] == 0x57 && b[1] == 0x44 && b[2] == 0x46 && b[3] == 0x31;

  /// Reconstruye el índice y las previews internas desde el
  /// historial del chat destino (y Mensajes guardados) vía TDLib
  /// getChatHistory. Es la fuente de verdad de respaldo: aunque el
  /// JSON local esté vacío o roto, lo subido con la app se reconoce
  /// por su nombre opaco (`<24 hex>.bin`, sin caption) y la preview
  /// es el mensaje pequeño inmediatamente anterior al original
  /// (orden de subida: primero preview, después original). La
  /// preview se descarga, se descifra si lleva WDF1 y se guarda
  /// internamente unida a chat+mensaje; el índice se rellena sin
  /// duplicar entradas ya conocidas. Devuelve cuántas entradas
  /// cambiaron. Los fallos quedan en el diagnóstico visible.
  static Future<int> rebuildIndexFromTelegram({bool force = false}) async {
    if (_rebuilding) return 0;
    if (!WdFotosSettings.telegramClientConfigured) {
      TelegramDb.recordError(
          'Sin cuenta de Telegram configurada: no se puede reconstruir el índice desde el historial.');
      return 0;
    }
    final last = _lastRebuild;
    if (!force &&
        last != null &&
        DateTime.now().difference(last) < const Duration(seconds: 90)) {
      return 0;
    }
    _rebuilding = true;
    var changed = 0;
    try {
      if (!await _useClient()) {
        TelegramDb.recordError(
            'Sesión de Telegram no iniciada: inicia sesión en Ajustes → Telegram para ver las previews.');
        return 0;
      }
      final db = TelegramDb.instance;
      await db.loadLocal();
      final chats = <int>{};
      final target = int.tryParse(WdFotosSettings.telegramTargetChatId);
      if (target != null && target != 0) chats.add(target);
      final botChat = int.tryParse(_chatId);
      if (botChat != null && botChat != 0) chats.add(botChat);
      for (final e in db.entries) {
        if (e.chatId != null && e.chatId != 0) chats.add(e.chatId!);
      }
      try {
        chats.add(await TelegramClientService.instance
            .savedMessagesChatId());
      } catch (_) {}
      final opaque = RegExp(r'^[0-9a-f]{24}\.bin$');
      for (final chatId in chats) {
        final all = <TelegramHistoryMessage>[];
        final seen = <int>{};
        var from = 0;
        for (var page = 0; page < 5; page++) {
          final batch = await TelegramClientService.instance
              .getChatHistoryDocuments(
                  chatId: chatId, fromMessageId: from, limit: 100);
          final fresh =
              batch.where((m) => seen.add(m.messageId)).toList();
          if (fresh.isEmpty) break;
          all.addAll(fresh);
          from = batch.last.messageId;
          if (batch.length < 100) break;
        }
        final candidates = all
            .where((m) => m.isPhoto || opaque.hasMatch(m.fileName))
            .toList()
          ..sort((a, b) => a.messageId.compareTo(b.messageId));
        var i = 0;
        while (i < candidates.length) {
          final msg = candidates[i];
          final next =
              i + 1 < candidates.length ? candidates[i + 1] : null;
          final small = msg.isPhoto ||
              (msg.fileSize > 0 && msg.fileSize <= 256 * 1024);
          TelegramHistoryMessage? preview;
          TelegramHistoryMessage original;
          if (small &&
              next != null &&
              !next.isPhoto &&
              next.fileSize > msg.fileSize &&
              (next.date - msg.date).abs() <= 600) {
            preview = msg;
            original = next;
            i += 2;
          } else if (small && next == null) {
            // Preview huérfana al final (o foto pequeña sola): sin
            // original detrás no crea entrada; si era un original
            // pequeño, su entrada ya debería estar en el índice.
            i++;
            continue;
          } else {
            original = msg;
            i++;
          }
          final existing = _existingEntry(chatId, original.messageId);
          String? thumbFile;
          var encrypted = existing?.encrypted ??
              WdFotosSettings.telegramEncryptByDefault;
          final hasThumb = existing != null &&
              await TelegramDb.localThumbFile(existing) != null;
          if (preview != null && !hasThumb) {
            try {
              final path = await TelegramClientService.instance
                  .downloadMessageFile(
                      chatId: chatId, messageId: preview.messageId);
              var bytes = await File(path).readAsBytes();
              encrypted = _isWdf1(bytes);
              if (encrypted) {
                final pw = settingModel.encryptionPassword;
                if (pw.isEmpty) {
                  TelegramDb.recordError(
                      'Preview cifrada sin contraseña de cifrado en ajustes: no se puede mostrar.');
                  bytes = Uint8List(0);
                } else {
                  bytes = TelegramCrypto.decrypt(bytes, pw);
                }
              }
              if (bytes.isNotEmpty && _looksLikeImage(bytes)) {
                final normalized = _normalizeThumb(bytes);
                if (normalized != null) {
                  thumbFile = await TelegramDb.saveThumb(
                      existing?.key ??
                          'tg:$chatId:${original.messageId}',
                      normalized,
                      chatId: chatId,
                      messageId: original.messageId);
                }
              }
            } catch (e) {
              TelegramDb.recordError(
                  'No se pudo recuperar la preview del mensaje #${original.messageId}: $e');
            }
          }
          final when = original.date > 0
              ? DateTime.fromMillisecondsSinceEpoch(original.date * 1000)
              : DateTime.now();
          final plainSize = encrypted && original.fileSize > 48
              ? original.fileSize - 48
              : original.fileSize;
          final entry = TelegramEntry(
            key: existing?.key ?? 'tg:$chatId:${original.messageId}',
            localId: existing?.localId ?? '',
            name: existing?.name ??
                'Telegram ${when.toIso8601String().substring(0, 10)}',
            date: existing?.date ?? when.toIso8601String(),
            uploadedAt: when.toIso8601String(),
            deviceId: existing?.deviceId ?? 'telegram',
            deviceName: existing?.deviceName ?? 'Telegram',
            encrypted: encrypted,
            size: plainSize,
            mimeType: original.mimeType.isNotEmpty &&
                    original.mimeType != 'application/octet-stream'
                ? original.mimeType
                : existing?.mimeType,
            originalMessageId: original.messageId,
            previewMessageId: preview?.messageId,
            remoteName: original.fileName,
            chatId: chatId,
            chatTitle: chatId == target
                ? WdFotosSettings.telegramTargetChatTitle
                : existing?.chatTitle,
            thumbFile: thumbFile,
            viaClient: true,
          );
          if (await db.upsertReconstructed(entry)) changed++;
        }
      }
      if (changed > 0) {
        await _pushDb();
        TelegramDb.lastError.value = '';
      }
      return changed;
    } catch (e) {
      TelegramDb.recordError(
          'Reconstrucción desde el historial de Telegram falló: $e');
      return changed;
    } finally {
      _rebuilding = false;
      _lastRebuild = DateTime.now();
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

  /// Subida manual del índice JSON al WebDAV configurado (botón en
  /// ajustes de Telegram). Primero fusiona la copia remota para no
  /// pisar entradas de otro dispositivo y luego sube el resultado.
  /// La copia automática tras subir/borrar se mantiene igual.
  /// Devuelve true si el servidor aceptó el JSON; lanza
  /// TelegramException('webDavNotConfigured') si no hay URL WebDAV.
  static Future<bool> pushIndexToWebDav() async {
    if (WdFotosSettings.telegramWebDavUrl.trim().isEmpty) {
      throw TelegramException('webDavNotConfigured');
    }
    final db = TelegramDb.instance;
    await db.loadLocal();
    await db.mergeFromWebDav(
      WdFotosSettings.telegramWebDavUrl,
      WdFotosSettings.telegramWebDavUser,
      WdFotosSettings.telegramWebDavPassword,
    );
    return db.pushToWebDav(
      WdFotosSettings.telegramWebDavUrl,
      WdFotosSettings.telegramWebDavUser,
      WdFotosSettings.telegramWebDavPassword,
    );
  }

  /// Extensión real (sin punto) deducida del nombre guardado, para
  /// que el reproductor/visor reconozca el temporal descifrado.
  static String _extensionOf(TelegramEntry entry) {
    final name = entry.name;
    final dot = name.lastIndexOf('.');
    if (dot > 0 && dot < name.length - 1) {
      final ext = name.substring(dot + 1).toLowerCase();
      if (RegExp(r'^[a-z0-9]{2,5}$').hasMatch(ext)) return ext;
    }
    return entry.isVideo ? 'mp4' : 'jpg';
  }

  /// Descarga el original de [entry] desde Telegram y devuelve un
  /// archivo local listo para mostrar/reproducir: descifrado (WDF1,
  /// con la contraseña de cifrado de ajustes) si la entrada va
  /// cifrada, o tal cual si va en claro. El resultado se cachea en
  /// el temporal de la app (nombre por hash, con la extensión real)
  /// para reabrir sin descargar otra vez; el sistema puede purgarlo.
  ///
  /// Vías, en orden con reintento por la otra si la primera falla:
  /// cuenta cliente TDLib (getMessage + downloadFile, hasta 2 GB) y
  /// bot (getFile + descarga HTTPS; la Bot API solo deja descargar
  /// hasta 20 MB). Sin sesión cliente ni bot utilizable lanza
  /// TelegramException('downloadUnavailable'). Si va cifrado y no
  /// hay contraseña, TelegramException('needPassword'); si la
  /// contraseña no es la de la subida, 'decryptFailed'.
  ///
  /// No hay streaming: un vídeo cifrado se descarga entero y se
  /// descifra entero a temporal antes de reproducir.
  static Future<File> downloadEntryOriginal(
    TelegramEntry entry, {
    void Function(int received, int total)? onProgress,
  }) async {
    final password = settingModel.encryptionPassword;
    if (entry.encrypted && password.isEmpty) {
      throw TelegramException('needPassword');
    }
    final tmpDir = await getTemporaryDirectory();
    final viewDir = Directory('${tmpDir.path}/wdfotos_telegram_view');
    if (!await viewDir.exists()) {
      await viewDir.create(recursive: true);
    }
    final seed = '${entry.key}|${entry.uploadedAt}';
    final ready = File(
        '${viewDir.path}/${TelegramDb.hashedFileName(seed, _extensionOf(entry))}');
    if (entry.size > 0 &&
        await ready.exists() &&
        await ready.length() == entry.size) {
      onProgress?.call(entry.size, entry.size);
      return ready;
    }
    final raw = File(
        '${viewDir.path}/${TelegramDb.hashedFileName(seed, 'bin')}');

    Future<File> viaClient(int messageId) async {
      final path =
          await TelegramClientService.instance.downloadMessageFile(
        chatId: entry.chatId,
        messageId: messageId,
        onProgress: onProgress,
      );
      return File(path);
    }

    Future<File> viaBot() async {
      final url = await fileDownloadUrl(entry.originalFileId!);
      if (url == null) {
        throw TelegramException(
            'downloadUnavailable', 'getFile sin ruta (¿más de 20 MB?)');
      }
      final client = http.Client();
      try {
        final response =
            await client.send(http.Request('GET', Uri.parse(url)));
        if (response.statusCode != 200) {
          throw TelegramException(
              'downloadUnavailable', 'HTTP ${response.statusCode}');
        }
        final total = response.contentLength ?? 0;
        var received = 0;
        final sink = raw.openWrite();
        try {
          await for (final chunk in response.stream) {
            sink.add(chunk);
            received += chunk.length;
            onProgress?.call(received, total);
          }
        } finally {
          await sink.close();
        }
      } finally {
        client.close();
      }
      return raw;
    }

    final canClient = entry.originalMessageId != null &&
        WdFotosSettings.telegramClientConfigured;
    final canBot = entry.originalFileId != null &&
        entry.originalFileId!.isNotEmpty &&
        WdFotosSettings.telegramBotConfigured;
    if (!canClient && !canBot) {
      throw TelegramException('downloadUnavailable',
          'sin sesión de cuenta ni bot para esta entrada');
    }
    // Las entradas del bot no traen chatTitle y sus message_id son de
    // la Bot API (no valen tal cual en TDLib): si el archivo cabe en
    // el límite de descarga del bot (20 MB) se prueba antes el bot.
    // En cualquier caso, si una vía falla se intenta la otra.
    final botFirst =
        canBot && entry.fromBot && entry.size <= 20 * 1024 * 1024;
    // 0 = bot, 1 = cliente con el id guardado, 2 = cliente con el id
    // convertido de Bot API a TDLib (id << 20, fórmula de TDLib):
    // permite descargar con la cuenta una subida hecha por el bot,
    // también si pasa de los 20 MB que deja bajar el bot.
    final attempts = <int>[
      if (botFirst) 0,
      if (canClient && entry.fromBot) 2,
      if (canClient) 1,
      if (canBot && !botFirst) 0,
    ];
    File? downloaded;
    Object? lastError;
    for (final attempt in attempts) {
      try {
        if (attempt != 0 && !await _useClient()) {
          throw TelegramException(
              'downloadUnavailable', 'sesión de cuenta no iniciada');
        }
        downloaded = attempt == 0
            ? await viaBot()
            : await viaClient(attempt == 2
                ? entry.originalMessageId! << 20
                : entry.originalMessageId!);
        break;
      } catch (e) {
        lastError = e;
        if (await raw.exists()) await raw.delete();
      }
    }
    if (downloaded == null) {
      if (lastError is TelegramException &&
          lastError.code == 'downloadUnavailable') {
        throw lastError;
      }
      throw TelegramException('downloadUnavailable', '$lastError');
    }

    try {
      if (entry.encrypted) {
        await TelegramCrypto.decryptFile(downloaded, ready, password);
      } else if (downloaded.path == raw.path) {
        // Descargado por el bot a nuestro temporal: se renombra a la
        // caché (enlazarlo y borrar el temporal rompería el enlace).
        if (await ready.exists()) await ready.delete();
        await raw.rename(ready.path);
      } else if (downloaded.path != ready.path) {
        // Archivo de TDLib: enlace simbólico para no duplicar un
        // vídeo grande en disco; si el sistema no deja, copia.
        try {
          if (await ready.exists()) await ready.delete();
          await Link(ready.path).create(downloaded.path);
        } catch (_) {
          await downloaded.copy(ready.path);
        }
      }
    } finally {
      if (downloaded.path == raw.path && await raw.exists()) {
        await raw.delete();
      }
    }
    onProgress?.call(entry.size, entry.size);
    return ready;
  }

  /// Borra una entrada del histórico (para el swipe en Nube):
  /// mensajes original y vista previa en Telegram, entrada del
  /// índice local, su miniatura y réplica WebDAV si está configurada.
  ///
  /// Devuelve true si todo quedó borrado. Devuelve false si la parte
  /// local se borró pero Telegram (o la réplica WebDAV) no confirmó:
  /// p. ej. bot sin permiso o mensaje de más de 48 h en un grupo,
  /// canal sin permiso de borrado, o entrada antigua sin message_id.
  /// La entrada local se quita igualmente para que no quede atrapada
  /// en la lista; quien llama decide qué mensaje enseñar con el bool.
  static Future<bool> deleteEntry(TelegramEntry entry) async {
    final messageIds = <int>{
      if (entry.originalMessageId != null) entry.originalMessageId!,
      if (entry.previewMessageId != null) entry.previewMessageId!,
    }.toList();

    var remoteOk = messageIds.isNotEmpty;
    if (messageIds.isNotEmpty) {
      remoteOk = false;
      Future<void> viaClient(List<int> ids) async {
        if (!await _useClient()) {
          throw TelegramException(
              'downloadUnavailable', 'sesión de cuenta no iniciada');
        }
        await TelegramClientService.instance.deleteMessages(
          chatId: entry.chatId,
          messageIds: ids,
        );
      }

      Future<void> viaBot() async {
        final chatId = (entry.chatId ?? int.tryParse(_chatId))?.toString();
        if (chatId == null) {
          throw TelegramException('downloadUnavailable', 'sin chat_id');
        }
        for (final id in messageIds) {
          await _getJson('deleteMessage', {
            'chat_id': chatId,
            'message_id': id.toString(),
          });
        }
      }

      final canClient = WdFotosSettings.telegramClientConfigured;
      final canBot = WdFotosSettings.telegramBotConfigured;
      // Entrada sin chatTitle = subida con bot (sus ids son de la Bot
      // API): bot primero y, si no puede, cliente con los ids
      // convertidos a TDLib (id << 20) antes que con los ids tal
      // cual (un id pequeño en TDLib podría no borrar nada y dar un
      // falso OK). Con chatTitle = cuenta cliente primero.
      // 0 = bot, 1 = cliente ids tal cual, 2 = cliente ids << 20.
      final attempts = <int>[
        if (canBot && entry.fromBot) 0,
        if (canClient && entry.fromBot) 2,
        if (canClient) 1,
        if (canBot && !entry.fromBot) 0,
      ];
      for (final attempt in attempts) {
        try {
          if (attempt == 0) {
            await viaBot();
          } else if (attempt == 2) {
            await viaClient(
                messageIds.map((id) => id << 20).toList());
          } else {
            await viaClient(messageIds);
          }
          remoteOk = true;
          break;
        } catch (_) {
          // Se prueba la otra vía; si ninguna confirma, remoteOk
          // queda false pero la parte local se borra igual.
        }
      }
    }

    await TelegramDb.instance.remove(entry.key);
    await TelegramDb.deleteThumb(entry);

    var replicaOk = true;
    if (WdFotosSettings.telegramWebDavUrl.isNotEmpty) {
      replicaOk = await TelegramDb.instance.pushToWebDav(
        WdFotosSettings.telegramWebDavUrl,
        WdFotosSettings.telegramWebDavUser,
        WdFotosSettings.telegramWebDavPassword,
      );
    }
    return remoteOk && replicaOk;
  }


  /// Asegura la miniatura local de [entry] en la caché de la app y
  /// devuelve su archivo, regenerándola si falta (entradas subidas
  /// antes de 1.0.5, de otro dispositivo o cuya miniatura no se
  /// guardó). Orden: copia local que siga en el móvil, vista previa
  /// subida a Telegram (descifrando si va cifrada) y, para imágenes
  /// no enormes, el original reducido. Sin esto la rejilla de Nube
  /// enseñaba solo el candado aunque la subida fuera perfecta.
  static Future<File?> ensureThumb(TelegramEntry entry) async {
    final existing = await TelegramDb.localThumbFile(entry);
    if (existing != null) return existing;
    Uint8List? jpeg;
    // 1) La foto/vídeo sigue en este dispositivo.
    try {
      if (entry.localId.isNotEmpty) {
        final entity = await AssetEntity.fromId(entry.localId);
        jpeg = await entity?.thumbnailDataWithSize(
            const ThumbnailSize(320, 320),
            quality: 70);
      }
    } catch (_) {}
    // 2) Vista previa subida a Telegram (mensaje de preview).
    if ((jpeg == null || jpeg.isEmpty) &&
        entry.previewMessageId != null &&
        WdFotosSettings.telegramClientConfigured &&
        await _useClient()) {
      try {
        // Forma preferida según la vía de subida y, si falla, la
        // otra: entradas antiguas pueden traer el id en la forma
        // contraria y con una sola forma la preview no se
        // regeneraba nunca.
        final rawId = entry.previewMessageId!;
        final ids = entry.fromBot ? [rawId << 20, rawId] : [rawId, rawId << 20];
        String? path;
        Object? lastError;
        for (final id in ids) {
          try {
            path = await TelegramClientService.instance
                .downloadMessageFile(chatId: entry.chatId, messageId: id);
            break;
          } catch (e) {
            lastError = e;
          }
        }
        if (path == null) throw lastError ?? Exception('sin preview');
        var bytes = await File(path).readAsBytes();
        if (entry.encrypted) {
          final pw = settingModel.encryptionPassword;
          if (pw.isNotEmpty) {
            bytes = TelegramCrypto.decrypt(bytes, pw);
          }
        }
        if (_looksLikeImage(bytes)) jpeg = bytes;
      } catch (_) {}
    }
    if ((jpeg == null || jpeg.isEmpty) &&
        entry.previewFileId != null &&
        entry.previewFileId!.isNotEmpty &&
        WdFotosSettings.telegramBotConfigured) {
      try {
        final url = await fileDownloadUrl(entry.previewFileId!);
        if (url != null) {
          final r = await http
              .get(Uri.parse(url))
              .timeout(const Duration(seconds: 30));
          if (r.statusCode == 200) {
            var bytes = r.bodyBytes;
            if (entry.encrypted) {
              final pw = settingModel.encryptionPassword;
              if (pw.isNotEmpty) {
                bytes = TelegramCrypto.decrypt(bytes, pw);
              }
            }
            if (_looksLikeImage(bytes)) jpeg = bytes;
          }
        }
      } catch (_) {}
    }
    // 3) Imagen original no enorme: descargar y reducir.
    if ((jpeg == null || jpeg.isEmpty) &&
        !entry.isVideo &&
        entry.size > 0 &&
        entry.size <= 25 * 1024 * 1024) {
      try {
        final original = await downloadEntryOriginal(entry);
        final decoded = img.decodeImage(await original.readAsBytes());
        if (decoded != null) {
          final small = img.copyResize(decoded,
              width: decoded.width >= decoded.height ? 320 : null,
              height: decoded.height > decoded.width ? 320 : null);
          jpeg = Uint8List.fromList(img.encodeJpg(small, quality: 70));
        }
      } catch (_) {}
    }
    if (jpeg == null || jpeg.isEmpty) {
      TelegramDb.recordError(
          'Sin preview para «${entry.name}» (#${entry.originalMessageId}): ni copia local, ni preview de Telegram, ni original reducible. Revisa sesión y contraseña de cifrado.');
      return null;
    }
    final normalized = _normalizeThumb(jpeg);
    if (normalized == null) {
      TelegramDb.recordError(
          'Preview de «${entry.name}» no reconocida como imagen.');
      return null;
    }
    try {
      // Guardada internamente, unida al id (chat+mensaje) de la
      // entrada, y anotada en el índice solo por su nombre.
      final name = await TelegramDb.saveThumb(entry.key, normalized,
          chatId: entry.chatId, messageId: entry.originalMessageId);
      await TelegramDb.instance.setThumbFile(entry.key, name);
      return TelegramDb.localThumbFile(entry.withThumbFile(name));
    } catch (e) {
      TelegramDb.recordError(
          'No se pudo guardar la preview interna de «${entry.name}»: $e');
      return null;
    }
  }

  static bool _looksLikeImage(List<int> b) =>
      b.length > 11 &&
      ((b[0] == 0xFF && b[1] == 0xD8) || // JPEG
          (b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47) || // PNG
          (b[0] == 0x52 && b[1] == 0x49 && b[2] == 0x46 && b[3] == 0x46)); // WebP/RIFF

  /// Deja la preview como JPEG pequeño (photo_manager puede dar PNG
  /// según el origen; guardarlo como .jpg sin convertir dejaba
  /// previews que la rejilla no siempre pintaba).
  static Uint8List? _normalizeThumb(Uint8List bytes) {
    try {
      final decoded = img.decodeImage(bytes);
      if (decoded == null) {
        return _looksLikeImage(bytes) ? bytes : null;
      }
      var image = decoded;
      if (decoded.width > 320 || decoded.height > 320) {
        image = img.copyResize(decoded,
            width: decoded.width >= decoded.height ? 320 : null,
            height: decoded.height > decoded.width ? 320 : null);
      }
      return Uint8List.fromList(img.encodeJpg(image, quality: 70));
    } catch (_) {
      return _looksLikeImage(bytes) ? bytes : null;
    }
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

  /// Resuelve el archivo real de [entity] verificando su identidad
  /// por tamaño (y nombre) contra MediaStore. Nunca devuelve un
  /// archivo que no coincida con el seleccionado si el tamaño
  /// esperado se conoce: prefiere fallar en visible.
  static Future<File> _resolveUploadFile(
      AssetEntity entity, String name) async {
    var fresh = entity;
    try {
      fresh = await entity.obtainForNewProperties() ?? entity;
    } catch (_) {}
    var expected = 0;
    try {
      expected = await fresh.fileSize;
    } catch (_) {}
    for (var pass = 0; pass < 2; pass++) {
      final candidates = <File>[];
      for (final getter in <Future<File?> Function()>[
        () => fresh.file,
        () => fresh.originFile,
      ]) {
        try {
          final f = await getter();
          if (f != null && await f.exists()) candidates.add(f);
        } catch (_) {}
      }
      File? bySize;
      File? byName;
      for (final f in candidates) {
        final len = await f.length();
        final base = f.path.split('/').last;
        if (expected > 0 && len == expected && base == name) return f;
        if (expected > 0 && len == expected) bySize ??= f;
        if (base == name) byName ??= f;
      }
      if (bySize != null) return bySize;
      if (expected <= 0 && byName != null) return byName;
      if (expected <= 0 && candidates.isNotEmpty) return candidates.first;
      if (pass == 0) {
        // Posible copia en caché reutilizada de otra entidad:
        // limpiar la caché de archivos de photo_manager y
        // resolver de nuevo desde MediaStore.
        try {
          await PhotoManager.clearFileCache();
        } catch (_) {}
        try {
          fresh = await entity.obtainForNewProperties() ?? entity;
          expected = await fresh.fileSize;
        } catch (_) {}
      }
    }
    TelegramDb.recordError(
        'No se subió «$name»: el archivo obtenido no coincide con el seleccionado (tamaño esperado $expected).');
    throw TelegramException(
        'api', 'el archivo obtenido no coincide con el seleccionado: $name');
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
    final name = await asset.name();
    // Archivo FIEL al seleccionado: Ángel reportó que siempre se
    // subía el mismo archivo pequeño, el primero seleccionado,
    // cifrado o sin cifrar. La vía anterior confiaba a ciegas en
    // entity.originFile, que en Android puede devolver una copia
    // en la caché de photo_manager reutilizada entre entidades.
    // Ahora se resuelve la entidad fresca por su id, se prueba
    // primero la ruta directa (entity.file) y se verifica el
    // tamaño contra el que MediaStore declara para ESA entidad
    // (entity.fileSize); si no coincide, se limpia la caché de
    // archivos del plugin y se reintenta, y si sigue sin
    // coincidir se falla en visible en vez de subir otro archivo.
    final file = await _resolveUploadFile(entity, name);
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
    // Sin caption: ni en el original ni en la vista previa se manda
    // ningún texto (pedido de Ángel, 1.0.5).
    final remoteName = _opaqueName();
    final previewRemoteName = _opaqueName();

    // 1) Vista previa pequeña.
    int? previewMessageId;
    String? previewFileId;
    Uint8List? thumb;
    // Preview fiel al archivo verificado: en imágenes se genera
    // reduciendo el propio archivo que se va a subir, no una
    // miniatura cacheada que podría ser de otra foto.
    if (!asset.isVideo() && size <= 25 * 1024 * 1024) {
      try {
        final decoded = img.decodeImage(await file.readAsBytes());
        if (decoded != null) {
          final small = img.copyResize(decoded,
              width: decoded.width >= decoded.height ? 320 : null,
              height: decoded.height > decoded.width ? 320 : null);
          thumb = Uint8List.fromList(img.encodeJpg(small, quality: 70));
        }
      } catch (_) {}
    }
    try {
      thumb ??= await entity.thumbnailDataWithSize(
          const ThumbnailSize(320, 320),
          quality: 70);
    } catch (e) {
      // La preview nunca aborta la subida ni el registro en el
      // índice: se regenerará desde Telegram al abrir Nube.
      TelegramDb.recordError(
          'Miniatura local no generada para «$name»: $e');
    }
    if (thumb == null || thumb.isEmpty) {
      // Respaldo: la miniatura que ya usa la galería; sin ella la
      // entrada quedaba sin preview en Nube aunque subiera bien.
      try {
        thumb = await asset.thumbnailDataAsync();
      } catch (_) {}
    }
    if ((thumb == null || thumb.isEmpty) && size <= 25 * 1024 * 1024) {
      // Último respaldo para imágenes: reducir el propio archivo.
      try {
        final decoded = img.decodeImage(await file.readAsBytes());
        if (decoded != null) {
          final small = img.copyResize(decoded,
              width: decoded.width >= decoded.height ? 320 : null,
              height: decoded.height > decoded.width ? 320 : null);
          thumb = Uint8List.fromList(img.encodeJpg(small, quality: 70));
        }
      } catch (_) {}
    }
    if (thumb != null && thumb.isNotEmpty) {
      thumb = _normalizeThumb(thumb) ?? thumb;
    }
    if (thumb != null && thumb.isNotEmpty) {
      if (encrypt) {
        final enc = TelegramCrypto.encrypt(thumb, password);
        final msg = await _sendPayload(
          useClient: useClient,
          method: 'sendDocument',
          field: 'document',
          filename: previewRemoteName,
          bytes: enc,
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
      );
    }

    // Preview INTERNA para Nube → Telegram: la misma vista previa
    // JPEG, guardada en el soporte privado de la app unida al id del
    // archivo subido (chat+mensaje) y verificada en disco antes de
    // anotarla en el índice. Si algo falla se reintenta una vez; la
    // subida sigue válida y ensureThumb la regenerará al abrir Nube.
    // El chat guardado es el REAL del mensaje confirmado, no el
    // destino pedido: si TDLib cayó a Mensajes guardados o el
    // destino venía vacío, el índice apuntaba a otro chat y al
    // abrir/regenerar no se encontraba el mensaje.
    final chatId = msg.chatId ??
        (useClient
            ? int.tryParse(WdFotosSettings.telegramTargetChatId)
            : int.tryParse(_chatId));
    String? thumbFile;
    if (thumb != null && thumb.isNotEmpty) {
      for (var attempt = 0; attempt < 2 && thumbFile == null; attempt++) {
        try {
          thumbFile = await TelegramDb.saveThumb(
              '$deviceId:${entity.id}', thumb,
              chatId: chatId, messageId: msg.messageId);
        } catch (_) {}
      }
    }

    await TelegramDb.instance.upsert(TelegramEntry(
      key: '$deviceId:${entity.id}',
      thumbFile: thumbFile,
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
      chatId: chatId,
      chatTitle: useClient
          ? (WdFotosSettings.telegramTargetChatTitle.isEmpty
              ? 'Mensajes guardados'
              : WdFotosSettings.telegramTargetChatTitle)
          : null,
      viaClient: useClient,
    ));
    if (thumbFile == null) {
      TelegramDb.recordError(
          '«$name» quedó guardado en el índice sin preview; se regenerará desde Telegram al abrir Nube.');
    }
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


  /// Envía por la vía que toque: cliente de cuenta (archivo en disco,
  /// hasta 2 GB; los bytes pequeños se vuelcan a temporal) o bot.
  static Future<_SentFile> _sendPayload({
    required bool useClient,
    required String method,
    required String field,
    required String filename,
    Uint8List? bytes,
    String? filePath,
  }) async {
    if (!useClient) {
      return _sendFile(
        method: method,
        field: field,
        filename: filename,
        bytes: bytes!,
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
        chatId: chatId,
        topicId: _topicId,
      );
      return _SentFile(
        messageId: sent.messageId,
        chatId: sent.chatId,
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
  }) async {
    for (var attempt = 0; attempt < 3; attempt++) {
      final req = http.MultipartRequest(
          'POST', Uri.https('api.telegram.org', '/bot$_token/$method'));
      req.fields['chat_id'] = _chatId;
      final topic = _topicId;
      if (topic != null) {
        req.fields['message_thread_id'] = topic.toString();
      }
      // Sin campo caption: la Bot API no muestra ningún texto.
      req.files.add(http.MultipartFile.fromBytes(field, bytes,
          filename: filename));
      final streamed =
          await req.send().timeout(const Duration(minutes: 5));
      final body = await streamed.stream.bytesToString();
      final data = jsonDecode(body);
      if (data is Map && data['ok'] == true) {
        final result = data['result'];
        int? messageId;
        int? sentChatId;
        String? fileId;
        String? fileUniqueId;
        if (result is Map) {
          messageId =
              result['message_id'] is int ? result['message_id'] as int : null;
          final chat = result['chat'];
          if (chat is Map && chat['id'] is int) {
            sentChatId = chat['id'] as int;
          }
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
          chatId: sentChatId,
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
