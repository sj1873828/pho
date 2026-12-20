import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:img_syncer/asset.dart';
import 'package:img_syncer/wdfotos_settings.dart';

class WdAlbum {
  WdAlbum(this.name, this.items);
  String name;
  List<String> items;
  Map<String, dynamic> toJson() => {'name': name, 'items': items};
  factory WdAlbum.fromJson(Map<String, dynamic> j) => WdAlbum(
        j['name']?.toString() ?? '',
        ((j['items'] as List?) ?? []).map((e) => e.toString()).toList(),
      );
}

/// Pins y álbumes de usuario. Se guardan en local y, si el almacenamiento
/// por defecto es WebDAV, en `wdfotos.json` en la raíz de la ruta de
/// imágenes, para reconstruirlos al abrir la app en cualquier dispositivo.
class WdFotosData extends ChangeNotifier {
  static final WdFotosData instance = WdFotosData._();
  WdFotosData._();

  final Set<String> pins = {};
  final List<WdAlbum> albums = [];
  bool loaded = false;

  static String keyOf(Asset a) {
    if (a.hasLocal && a.local != null) return 'local:${a.local!.id}';
    if (a.hasRemote && a.remote != null) return 'remote:${a.remote!.path}';
    return '';
  }

  bool isPinned(Asset a) => pins.contains(keyOf(a));

  Map<String, dynamic> toJson() => {
        'app': 'wdFotos',
        'version': 1,
        'pins': pins.toList(),
        'albums': albums.map((a) => a.toJson()).toList(),
      };

  void _apply(Map<String, dynamic> j) {
    pins
      ..clear()
      ..addAll(((j['pins'] as List?) ?? []).map((e) => e.toString()));
    albums
      ..clear()
      ..addAll(((j['albums'] as List?) ?? [])
          .whereType<Map>()
          .map((e) => WdAlbum.fromJson(Map<String, dynamic>.from(e))));
  }

  Uri? _webDavUri() {
    final cfg = WdFotosSettings.defaultStorage;
    if (cfg == null || cfg.drive != 'WebDAV') return null;
    var url = (cfg.fields['url'] ?? '').trim();
    var root = (cfg.fields['root'] ?? '').trim();
    if (url.isEmpty) return null;
    if (!url.contains('://')) url = 'https://$url';
    while (url.endsWith('/')) {
      url = url.substring(0, url.length - 1);
    }
    while (root.startsWith('/')) {
      root = root.substring(1);
    }
    while (root.endsWith('/')) {
      root = root.substring(0, root.length - 1);
    }
    final path = root.isEmpty ? 'wdfotos.json' : '$root/wdfotos.json';
    return Uri.parse('$url/$path');
  }

  Map<String, String> _authHeaders() {
    final cfg = WdFotosSettings.defaultStorage;
    final user = cfg?.fields['username'] ?? cfg?.fields['user'] ?? '';
    final pass = cfg?.fields['password'] ?? '';
    if (user.isEmpty && pass.isEmpty) return {};
    return {
      'Authorization':
          'Basic ${base64Encode(utf8.encode('$user:$pass'))}',
    };
  }

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final local = prefs.getString('wd_data_json');
    if (local != null && local.isNotEmpty) {
      try {
        _apply(jsonDecode(local) as Map<String, dynamic>);
      } catch (_) {}
    }
    loaded = true;
    notifyListeners();
    // El archivo del servidor manda: se lee al abrir la app.
    final uri = _webDavUri();
    if (uri != null) {
      try {
        final r = await http
            .get(uri, headers: _authHeaders())
            .timeout(const Duration(seconds: 15));
        if (r.statusCode == 200 && r.body.trim().isNotEmpty) {
          _apply(jsonDecode(r.body) as Map<String, dynamic>);
          await prefs.setString('wd_data_json', jsonEncode(toJson()));
          notifyListeners();
        }
      } catch (_) {}
    }
  }

  Future<void> save() async {
    notifyListeners();
    final body = jsonEncode(toJson());
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('wd_data_json', body);
    final uri = _webDavUri();
    if (uri != null) {
      try {
        await http
            .put(uri,
                headers: {
                  ..._authHeaders(),
                  'Content-Type': 'application/json',
                },
                body: body)
            .timeout(const Duration(seconds: 20));
      } catch (_) {}
    }
  }

  Future<void> togglePin(Asset a) async {
    final k = keyOf(a);
    if (k.isEmpty) return;
    if (pins.contains(k)) {
      pins.remove(k);
    } else {
      pins.add(k);
    }
    await save();
  }

  Future<void> createAlbum(String name) async {
    if (name.trim().isEmpty) return;
    albums.add(WdAlbum(name.trim(), []));
    await save();
  }

  Future<void> deleteAlbum(WdAlbum album) async {
    albums.remove(album);
    await save();
  }

  Future<void> toggleInAlbum(WdAlbum album, Asset a) async {
    final k = keyOf(a);
    if (album.items.contains(k)) {
      album.items.remove(k);
    } else {
      album.items.add(k);
    }
    await save();
  }
}
