import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:flutter/foundation.dart';
import 'package:pointycastle/export.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Una foto/vídeo subido a Telegram, tal como queda en la base de datos
/// JSON local. La copia de ese JSON va SOLO al WebDAV del usuario (si lo
/// configura), nunca a Telegram: contiene los file_id de todo el
/// histórico y no debe viajar por el propio canal que indexa.
class TelegramEntry {
  TelegramEntry({
    required this.key,
    required this.localId,
    required this.name,
    required this.date,
    required this.uploadedAt,
    required this.deviceId,
    required this.deviceName,
    required this.encrypted,
    this.topicId,
    required this.size,
    this.mimeType,
    this.originalMessageId,
    this.originalFileId,
    this.originalFileUniqueId,
    this.previewMessageId,
    this.previewFileId,
    this.remoteName,
    this.chatId,
    this.chatTitle,
    this.thumbFile,
    this.viaClient,
  });

  /// `<deviceId>:<localId>` — único por dispositivo y foto.
  final String key;
  final String localId;
  final String name;

  /// Fecha de la foto (ISO 8601).
  final String date;

  /// Cuándo se subió (ISO 8601).
  final String uploadedAt;
  final String deviceId;
  final String deviceName;
  final bool encrypted;
  final int? topicId;
  final int size;
  final String? mimeType;
  final int? originalMessageId;
  final String? originalFileId;
  final String? originalFileUniqueId;
  final int? previewMessageId;
  final String? previewFileId;
  /// Nombre opaco con el que se subió a Telegram (sin pistas del
  /// original) y destino elegido. El nombre real solo vive aquí.
  final String? remoteName;
  final int? chatId;
  final String? chatTitle;

  /// Nombre (solo el nombre, sin ruta) de la preview guardada
  /// INTERNAMENTE en la app, en
  /// `<soporte de la app>/telegram_previews/`, unida al identificador
  /// del archivo subido: `tg_<chatId>_<messageId>.jpg` (ver
  /// [previewFileName]). Nunca una ruta absoluta: la ruta se resuelve
  /// al leer, así sobrevive a reinstalaciones/restauraciones donde el
  /// directorio privado cambia. Ausente en JSON antiguo: compatible,
  /// el nombre se deriva de chatId+originalMessageId al leer.
  final String? thumbFile;

  /// true = subida con la cuenta cliente (message_id de TDLib);
  /// false = subida con el bot (message_id de la Bot API, hay que
  /// convertirlo <<20 para usarlo en TDLib). Ausente en entradas
  /// antiguas: se infiere como antes (sin chatTitle = bot).
  final bool? viaClient;

  bool get fromBot => viaClient == false || (viaClient == null && chatTitle == null);

  /// Nombre canónico de la preview interna de esta entrada, derivado
  /// del identificador en Telegram (chat + mensaje original). Sin
  /// message_id (entradas muy antiguas) se deriva por hash de [key].
  String get previewFileName {
    final mid = originalMessageId;
    if (mid != null && mid != 0) {
      return 'tg_${chatId ?? 0}_$mid.jpg';
    }
    return TelegramDb.hashedFileName(key, 'jpg');
  }

  bool get isVideo {
    final mime = mimeType ?? '';
    if (mime.startsWith('video/')) return true;
    final lower = name.toLowerCase();
    return lower.endsWith('.mp4') ||
        lower.endsWith('.mov') ||
        lower.endsWith('.mkv') ||
        lower.endsWith('.webm') ||
        lower.endsWith('.avi') ||
        lower.endsWith('.m4v') ||
        lower.endsWith('.3gp');
  }

  TelegramEntry withThumbFile(String? value) => TelegramEntry(
        key: key,
        localId: localId,
        name: name,
        date: date,
        uploadedAt: uploadedAt,
        deviceId: deviceId,
        deviceName: deviceName,
        encrypted: encrypted,
        topicId: topicId,
        size: size,
        mimeType: mimeType,
        originalMessageId: originalMessageId,
        originalFileId: originalFileId,
        originalFileUniqueId: originalFileUniqueId,
        previewMessageId: previewMessageId,
        previewFileId: previewFileId,
        remoteName: remoteName,
        chatId: chatId,
        chatTitle: chatTitle,
        thumbFile: value,
        viaClient: viaClient,
      );

  /// Copia rellenando solo los campos que faltaban (reconstrucción
  /// desde el historial de Telegram): nunca pisa datos ya conocidos
  /// de la entrada local, como el nombre real o la fecha de la foto.
  TelegramEntry filledWith({
    int? previewMessageId,
    String? thumbFile,
    int? chatId,
    String? remoteName,
  }) =>
      TelegramEntry(
        key: key,
        localId: localId,
        name: name,
        date: date,
        uploadedAt: uploadedAt,
        deviceId: deviceId,
        deviceName: deviceName,
        encrypted: encrypted,
        topicId: topicId,
        size: size,
        mimeType: mimeType,
        originalMessageId: originalMessageId,
        originalFileId: originalFileId,
        originalFileUniqueId: originalFileUniqueId,
        previewMessageId: this.previewMessageId ?? previewMessageId,
        previewFileId: previewFileId,
        remoteName: this.remoteName ?? remoteName,
        chatId: this.chatId ?? chatId,
        chatTitle: chatTitle,
        thumbFile: this.thumbFile ?? thumbFile,
        viaClient: viaClient,
      );

  /// Huella para «solo nuevas» entre dispositivos: misma foto subida
  /// desde otro teléfono tiene otro localId, pero mismo nombre, fecha
  /// y tamaño.
  String get fingerprint => '$name|$date|$size';

  Map<String, dynamic> toJson() => {
        'key': key,
        'localId': localId,
        'name': name,
        'date': date,
        'uploadedAt': uploadedAt,
        'deviceId': deviceId,
        'deviceName': deviceName,
        'encrypted': encrypted,
        'topicId': topicId,
        'size': size,
        'mimeType': mimeType,
        'originalMessageId': originalMessageId,
        'originalFileId': originalFileId,
        'originalFileUniqueId': originalFileUniqueId,
        'previewMessageId': previewMessageId,
        'previewFileId': previewFileId,
        'remoteName': remoteName,
        'chatId': chatId,
        'chatTitle': chatTitle,
        'thumbFile': thumbFile,
        'viaClient': viaClient,
      };

  factory TelegramEntry.fromJson(Map<String, dynamic> j) => TelegramEntry(
        key: j['key']?.toString() ?? '',
        localId: j['localId']?.toString() ?? '',
        name: j['name']?.toString() ?? '',
        date: j['date']?.toString() ?? '',
        uploadedAt: j['uploadedAt']?.toString() ?? '',
        deviceId: j['deviceId']?.toString() ?? '',
        deviceName: j['deviceName']?.toString() ?? '',
        encrypted: j['encrypted'] == true,
        topicId: j['topicId'] is int ? j['topicId'] as int : null,
        size: j['size'] is int ? j['size'] as int : 0,
        mimeType: j['mimeType']?.toString(),
        originalMessageId:
            j['originalMessageId'] is int ? j['originalMessageId'] as int : null,
        originalFileId: j['originalFileId']?.toString(),
        originalFileUniqueId: j['originalFileUniqueId']?.toString(),
        previewMessageId:
            j['previewMessageId'] is int ? j['previewMessageId'] as int : null,
        previewFileId: j['previewFileId']?.toString(),
        remoteName: j['remoteName']?.toString(),
        chatId: j['chatId'] is int ? j['chatId'] as int : null,
        chatTitle: j['chatTitle']?.toString(),
        thumbFile: j['thumbFile']?.toString(),
        viaClient: j['viaClient'] is bool ? j['viaClient'] as bool : null,
      );
}

/// Identidad persistente de este dispositivo para el histórico
/// multidispositivo (id aleatorio estable + nombre editable).
class TelegramDevice {
  static Future<String> id() async {
    final prefs = await SharedPreferences.getInstance();
    var id = prefs.getString('wd_device_id') ?? '';
    if (id.isEmpty) {
      final rnd = Random.secure();
      id = List.generate(
              16, (_) => rnd.nextInt(256).toRadixString(16).padLeft(2, '0'))
          .join();
      await prefs.setString('wd_device_id', id);
    }
    return id;
  }

  static Future<String> name() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString('wd_device_name') ?? '';
    if (saved.isNotEmpty) return saved;
    try {
      final host = Platform.localHostname.trim();
      if (host.isNotEmpty) return host;
    } catch (_) {}
    return Platform.operatingSystem;
  }

  static Future<void> setName(String name) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('wd_device_name', name.trim());
  }
}

/// Base de datos JSON del histórico de Telegram: archivo local en los
/// documentos de la app + copia/fusión en el WebDAV del usuario.
class TelegramDb {
  TelegramDb._();
  static final TelegramDb instance = TelegramDb._();

  final List<TelegramEntry> entries = [];
  bool _loaded = false;
  /// Sube cada vez que cambia el histórico: la pestaña Nube y el
  /// histórico de ajustes se refrescan solos tras subir/importar,
  /// sin necesidad de réplica WebDAV.
  final ValueNotifier<int> revision = ValueNotifier<int>(0);

  /// Último error de índice/preview en español, para el diagnóstico
  /// visible en Nube → Telegram. Antes todos estos fallos se
  /// tragaban en silencio (catch vacío) y la vista quedaba con
  /// iconos sin ninguna pista de qué había fallado.
  static final ValueNotifier<String> lastError = ValueNotifier<String>('');

  static void recordError(String message) {
    if (message.isNotEmpty && lastError.value != message) {
      lastError.value = message;
    }
  }

  List<TelegramEntry> get sorted {
    final list = List<TelegramEntry>.of(entries);
    list.sort((a, b) => b.date.compareTo(a.date));
    return list;
  }

  bool containsFingerprint(String fingerprint) =>
      entries.any((e) => e.fingerprint == fingerprint);

  Set<String> get localIds => entries.map((e) => e.localId).toSet();

  Future<File> _file() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/wdfotos_telegram.json');
  }

  Map<String, dynamic> _toJson() => {
        'app': 'wdFotos',
        'kind': 'telegram-history',
        'version': 1,
        'entries': entries.map((e) => e.toJson()).toList(),
      };

  void _merge(Iterable<TelegramEntry> incoming) {
    for (final e in incoming) {
      if (e.key.isEmpty) continue;
      final i = entries.indexWhere((x) => x.key == e.key);
      if (i < 0) {
        entries.add(e);
      } else if (e.uploadedAt.compareTo(entries[i].uploadedAt) >= 0) {
        // La miniatura local es de este dispositivo: si la copia que
        // llega (WebDAV/otro móvil) no trae thumbFile, se conserva el
        // de aquí para no perder la rejilla.
        entries[i] = (e.thumbFile == null || e.thumbFile!.isEmpty) &&
                entries[i].thumbFile != null
            ? e.withThumbFile(entries[i].thumbFile)
            : e;
      }
    }
  }

  static List<TelegramEntry> _parse(String text) {
    try {
      final data = jsonDecode(text);
      final list = data is Map ? data['entries'] : data;
      if (list is! List) return [];
      return list
          .whereType<Map>()
          .map((e) => TelegramEntry.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    } catch (_) {
      return [];
    }
  }

  /// Relee siempre el JSON de disco y lo fusiona: la subida puede
  /// venir de otro isolate/proceso (sincronización en segundo plano)
  /// y con el flag de «ya cargado» la vista se quedaba con el índice
  /// viejo, sin las entradas ni miniaturas nuevas (causa de que en
  /// Nube no se viera lo subido a Telegram en 1.0.5).
  Future<void> loadLocal() async {
    _loaded = true;
    await _readLocal();
  }

  /// Relee el JSON local desde disco (tras importar una copia).
  Future<void> reloadLocal() async {
    _loaded = true;
    entries.clear();
    await _readLocal();
    revision.value++;
  }

  Future<void> _readLocal() async {
    try {
      final f = await _file();
      if (await f.exists()) {
        _merge(_parse(await f.readAsString()));
      }
    } catch (e) {
      recordError('No se pudo leer el índice local de Telegram: $e');
    }
  }

  Future<void> saveLocal() async {
    try {
      final f = await _file();
      await f.writeAsString(
          const JsonEncoder.withIndent('  ').convert(_toJson()));
    } catch (e) {
      recordError('No se pudo guardar el índice local de Telegram: $e');
    }
  }

  Future<void> upsert(TelegramEntry entry) async {
    await loadLocal();
    _merge([entry]);
    await saveLocal();
    revision.value++;
  }

  /// Entrada reconstruida desde el historial del chat de Telegram.
  /// Si ya existe una entrada para ese chat+mensaje (en cualquier
  /// forma del id: TDLib o Bot API), solo se rellenan los huecos
  /// (preview, miniatura) sin duplicarla ni pisar su nombre real.
  /// Devuelve true si el índice cambió.
  Future<bool> upsertReconstructed(TelegramEntry entry) async {
    await loadLocal();
    final mid = entry.originalMessageId;
    var i = entries.indexWhere((x) => x.key == entry.key);
    if (i < 0 && mid != null) {
      i = entries.indexWhere((x) =>
          x.chatId == entry.chatId &&
          (x.originalMessageId == mid ||
              (x.originalMessageId != null &&
                  (x.originalMessageId! << 20) == mid) ||
              (x.originalMessageId != null &&
                  x.originalMessageId == (mid >> 20) &&
                  (mid & 0xFFFFF) == 0)));
    }
    if (i < 0) {
      entries.add(entry);
    } else {
      final before = entries[i];
      entries[i] = before.filledWith(
        previewMessageId: entry.previewMessageId,
        thumbFile: entry.thumbFile,
        chatId: entry.chatId,
        remoteName: entry.remoteName,
      );
      if (identical(before.thumbFile, entries[i].thumbFile) &&
          before.previewMessageId == entries[i].previewMessageId) {
        return false;
      }
    }
    await saveLocal();
    revision.value++;
    return true;
  }

  /// Anota la miniatura regenerada de una entrada y persiste.
  Future<void> setThumbFile(String key, String thumbFile) async {
    await loadLocal();
    final i = entries.indexWhere((x) => x.key == key);
    if (i < 0) return;
    entries[i] = entries[i].withThumbFile(thumbFile);
    await saveLocal();
    revision.value++;
  }

  /// Quita la entrada del índice local (sin tocar Telegram; de eso se
  /// encarga TelegramService.deleteEntry). Devuelve true si existía.
  Future<bool> remove(String key) async {
    await loadLocal();
    final before = entries.length;
    entries.removeWhere((e) => e.key == key);
    if (entries.length == before) return false;
    await saveLocal();
    revision.value++;
    return true;
  }

  // --- Previews internas --------------------------------------------
  // JPEG pequeño (~320 px) en el soporte privado de la app,
  // telegram_previews/tg_<chatId>_<messageId>.jpg: unido al id del
  // archivo subido, sin nombre original en claro en el disco.

  static String hashedFileName(String seed, String extension) {
    final digest = SHA256Digest();
    final input = Uint8List.fromList(utf8.encode(seed));
    final out = Uint8List(digest.digestSize);
    digest.update(input, 0, input.length);
    digest.doFinal(out, 0);
    final hex =
        out.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '$hex.$extension';
  }

  /// Directorio INTERNO de previews: soporte privado de la app
  /// (no almacenamiento normal/compartido), `telegram_previews/`.
  static Future<Directory> thumbsDirectory() async {
    final dir = await getApplicationSupportDirectory();
    final thumbs = Directory('${dir.path}/telegram_previews');
    if (!await thumbs.exists()) {
      await thumbs.create(recursive: true);
    }
    return thumbs;
  }

  /// Directorio antiguo (≤1.0.6, documentos/telegram_thumbs): solo
  /// para migrar previews ya guardadas al interno.
  static Future<Directory> _legacyThumbsDirectory() async {
    final dir = await getApplicationDocumentsDirectory();
    return Directory('${dir.path}/telegram_thumbs');
  }

  /// Guarda la preview de la entrada y devuelve su nombre de archivo
  /// interno (derivado de chat+mensaje si se conocen). Verifica que
  /// el archivo quedó escrito con contenido; si no, lanza.
  static Future<String> saveThumb(String key, List<int> jpegBytes,
      {int? chatId, int? messageId}) async {
    final name = (messageId != null && messageId != 0)
        ? 'tg_${chatId ?? 0}_$messageId.jpg'
        : hashedFileName(key, 'jpg');
    final dir = await thumbsDirectory();
    final file = File('${dir.path}/$name');
    await file.writeAsBytes(jpegBytes, flush: true);
    if (!await file.exists() || await file.length() == 0) {
      throw const FileSystemException('preview no guardada');
    }
    return name;
  }

  /// Archivo de preview interna de [entry], o null si no existe en
  /// este dispositivo. Busca por el nombre canónico derivado del id
  /// (aunque el índice traiga otro thumbFile o ninguno) y migra
  /// desde el directorio antiguo si aparece allí.
  static Future<File?> localThumbFile(TelegramEntry entry) async {
    final dir = await thumbsDirectory();
    final names = <String>{
      entry.previewFileName,
      if (entry.thumbFile != null && entry.thumbFile!.isNotEmpty)
        entry.thumbFile!.split('/').last.split('\\').last,
    };
    for (final name in names) {
      if (name.isEmpty) continue;
      final file = File('${dir.path}/$name');
      if (await file.exists() && await file.length() > 0) return file;
    }
    try {
      final legacy = await _legacyThumbsDirectory();
      for (final name in names) {
        if (name.isEmpty) continue;
        final old = File('${legacy.path}/$name');
        if (await old.exists() && await old.length() > 0) {
          final target = File('${dir.path}/${entry.previewFileName}');
          await old.copy(target.path);
          return target;
        }
      }
    } catch (_) {}
    return null;
  }

  /// Cuántas entradas tienen preview interna en este dispositivo
  /// (para el diagnóstico visible en Nube → Telegram).
  Future<int> countLocalPreviews() async {
    var n = 0;
    for (final e in entries) {
      if (await localThumbFile(e) != null) n++;
    }
    return n;
  }

  static Future<void> deleteThumb(TelegramEntry entry) async {
    try {
      final file = await localThumbFile(entry);
      if (file != null) await file.delete();
    } catch (_) {}
  }

  static Uri? webDavFileUri(String rawUrl) {
    var url = rawUrl.trim();
    if (url.isEmpty) return null;
    if (!url.contains('://')) url = 'https://$url';
    while (url.endsWith('/')) {
      url = url.substring(0, url.length - 1);
    }
    if (!url.toLowerCase().endsWith('.json')) {
      url = '$url/wdfotos-telegram.json';
    }
    return Uri.tryParse(url);
  }

  static Map<String, String> _auth(String user, String password) {
    if (user.isEmpty && password.isEmpty) return {};
    return {
      'Authorization':
          'Basic ${base64Encode(utf8.encode('$user:$password'))}',
    };
  }

  /// Carpeta de previews en el WebDAV: hermana del JSON del índice
  /// (`<ruta especificada>/telegram_previews/tg_<chat>_<msg>.jpg`).
  /// Si la URL de ajustes es una carpeta, el JSON va dentro y las
  /// previews en su subcarpeta telegram_previews.
  static Uri _previewsUri(Uri indexUri) {
    final segments =
        indexUri.pathSegments.where((x) => x.isNotEmpty).toList();
    final parent = segments.isEmpty
        ? <String>[]
        : segments.sublist(0, segments.length - 1);
    return indexUri.replace(
        pathSegments: [...parent, 'telegram_previews', '']);
  }

  Future<void> _mkcol(Uri uri, Map<String, String> headers) async {
    try {
      final req = http.Request('MKCOL', uri)..headers.addAll(headers);
      final resp = await req.send().timeout(const Duration(seconds: 15));
      await resp.stream.drain<void>();
    } catch (_) {}
  }

  /// Descarga a la caché interna las previews que falten en este
  /// dispositivo desde la carpeta telegram_previews del WebDAV.
  /// Devuelve cuántas bajaron.
  Future<int> _downloadMissingPreviews(
      Uri indexUri, Map<String, String> headers) async {
    final base = _previewsUri(indexUri);
    var downloaded = 0;
    for (final e in List<TelegramEntry>.of(entries)) {
      if (await localThumbFile(e) != null) continue;
      final names = <String>{
        e.previewFileName,
        if (e.thumbFile != null && e.thumbFile!.isNotEmpty)
          e.thumbFile!.split('/').last.split('\\').last,
      };
      for (final name in names) {
        if (name.isEmpty) continue;
        try {
          final uri = base.replace(
              pathSegments: [
                ...base.pathSegments.where((x) => x.isNotEmpty),
                name
              ]);
          final r = await http
              .get(uri, headers: headers)
              .timeout(const Duration(seconds: 20));
          if (r.statusCode == 200 && r.bodyBytes.isNotEmpty) {
            final saved = await saveThumb(e.key, r.bodyBytes,
                chatId: e.chatId, messageId: e.originalMessageId);
            final i = entries.indexWhere((x) => x.key == e.key);
            if (i >= 0) entries[i] = entries[i].withThumbFile(saved);
            downloaded++;
            break;
          }
        } catch (_) {}
      }
    }
    if (downloaded > 0) {
      await saveLocal();
      revision.value++;
    }
    return downloaded;
  }

  /// Sube al WebDAV las previews internas que existan en este
  /// dispositivo. Devuelve false si alguna falló.
  Future<bool> _uploadPreviews(
      Uri indexUri, Map<String, String> headers) async {
    final base = _previewsUri(indexUri);
    await _mkcol(base, headers);
    var ok = true;
    for (final e in entries) {
      final file = await localThumbFile(e);
      if (file == null) continue;
      try {
        final uri = base.replace(pathSegments: [
          ...base.pathSegments.where((x) => x.isNotEmpty),
          e.previewFileName
        ]);
        final r = await http
            .put(uri,
                headers: {...headers, 'Content-Type': 'image/jpeg'},
                body: await file.readAsBytes())
            .timeout(const Duration(seconds: 30));
        if (r.statusCode < 200 || r.statusCode >= 300) ok = false;
      } catch (_) {
        ok = false;
      }
    }
    return ok;
  }

  /// Descarga la copia WebDAV y la fusiona con la local (multidispositivo).
  /// Devuelve true si el servidor respondió con un JSON válido.
  Future<bool> mergeFromWebDav(
      String url, String user, String password) async {
    await loadLocal();
    final uri = webDavFileUri(url);
    if (uri == null) return false;
    try {
      final r = await http
          .get(uri, headers: _auth(user, password))
          .timeout(const Duration(seconds: 20));
      if (r.statusCode == 200 && r.body.trim().isNotEmpty) {
        _merge(_parse(r.body));
        await saveLocal();
        revision.value++;
        // Otro dispositivo: bajar también las previews a la caché
        // interna para que la rejilla se vea igual aquí.
        await _downloadMissingPreviews(uri, _auth(user, password));
        return true;
      }
    } catch (_) {}
    return false;
  }

  /// Sube la copia JSON y las previews internas al WebDAV del
  /// usuario, creando las carpetas padre con MKCOL. Nunca a Telegram.
  Future<bool> pushToWebDav(String url, String user, String password) async {
    await loadLocal();
    final uri = webDavFileUri(url);
    if (uri == null) return false;
    final headers = _auth(user, password);
    try {
      // MKCOL de cada carpeta padre (405 = ya existe, se ignora).
      final segments =
          uri.pathSegments.where((s) => s.isNotEmpty).toList();
      for (var i = 1; i < segments.length; i++) {
        final parent = uri.replace(
            pathSegments: [...segments.sublist(0, i), '']);
        try {
          final req = http.Request('MKCOL', parent)..headers.addAll(headers);
          final resp =
              await req.send().timeout(const Duration(seconds: 15));
          await resp.stream.drain<void>();
        } catch (_) {}
      }
      final r = await http
          .put(uri,
              headers: {...headers, 'Content-Type': 'application/json'},
              body: const JsonEncoder.withIndent('  ').convert(_toJson()))
          .timeout(const Duration(seconds: 30));
      if (r.statusCode < 200 || r.statusCode >= 300) return false;
      // Índice + previews: en la ruta WebDAV especificada quedan
      // todos los archivos para sincronizar otro dispositivo.
      return _uploadPreviews(uri, headers);
    } catch (_) {
      return false;
    }
  }
}
