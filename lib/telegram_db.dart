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

  /// Nombre (solo el nombre, sin ruta) de la miniatura local en
  /// `<documentos>/telegram_thumbs/`, derivado por hash de [key]:
  /// no contiene el nombre original. Es un archivo solo de este
  /// dispositivo (en claro aunque la subida vaya cifrada, para poder
  /// mostrar la rejilla sin descargar); si la entrada viene de otro
  /// dispositivo vía WebDAV el archivo puede no existir aquí y la
  /// interfaz cae al icono/vista previa de siempre. Ausente en JSON
  /// antiguo (1.0.4 y anteriores): compatible.
  final String? thumbFile;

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
    } catch (_) {}
  }

  Future<void> saveLocal() async {
    try {
      final f = await _file();
      await f.writeAsString(
          const JsonEncoder.withIndent('  ').convert(_toJson()));
    } catch (_) {}
  }

  Future<void> upsert(TelegramEntry entry) async {
    await loadLocal();
    _merge([entry]);
    await saveLocal();
    revision.value++;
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

  // --- Miniaturas locales -------------------------------------------
  // JPEG pequeño (~320 px, la misma vista previa que se sube) en
  // <documentos>/telegram_thumbs/, con nombre = SHA-256 de la clave
  // de la entrada: ningún nombre original en claro en el disco.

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

  static Future<Directory> thumbsDirectory() async {
    final dir = await getApplicationDocumentsDirectory();
    final thumbs = Directory('${dir.path}/telegram_thumbs');
    if (!await thumbs.exists()) {
      await thumbs.create(recursive: true);
    }
    return thumbs;
  }

  /// Guarda la miniatura de la entrada [key] y devuelve su nombre de
  /// archivo para TelegramEntry.thumbFile.
  static Future<String> saveThumb(String key, List<int> jpegBytes) async {
    final name = hashedFileName(key, 'jpg');
    final dir = await thumbsDirectory();
    await File('${dir.path}/$name').writeAsBytes(jpegBytes, flush: true);
    return name;
  }

  /// Archivo de miniatura local de [entry], o null si no hay
  /// referencia o el archivo no existe en este dispositivo.
  static Future<File?> localThumbFile(TelegramEntry entry) async {
    final name = entry.thumbFile;
    if (name == null || name.isEmpty) return null;
    // Solo el nombre base: el JSON puede venir de WebDAV y no debe
    // poder apuntar fuera de telegram_thumbs/.
    final base = name.split('/').last.split('\\').last;
    if (base.isEmpty) return null;
    final dir = await thumbsDirectory();
    final file = File('${dir.path}/$base');
    return await file.exists() ? file : null;
  }

  static Future<void> deleteThumb(TelegramEntry entry) async {
    try {
      final file = await localThumbFile(entry);
      if (file != null) await file.delete();
    } catch (_) {}
  }

  /// URL del archivo JSON en el WebDAV del usuario. El campo de ajustes
  /// acepta la URL completa del archivo (…/wdfotos-telegram.json) o la
  /// de una carpeta, en cuyo caso se añade el nombre del archivo.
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
        return true;
      }
    } catch (_) {}
    return false;
  }

  /// Sube la copia JSON al WebDAV del usuario, creando las carpetas
  /// padre con MKCOL. Nunca se sube a Telegram.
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
      return r.statusCode >= 200 && r.statusCode < 300;
    } catch (_) {
      return false;
    }
  }
}
