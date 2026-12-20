import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:video_player/video_player.dart';

import 'package:img_syncer/asset.dart';
import 'package:img_syncer/global.dart';
import 'package:img_syncer/l10n/app_localizations.dart';
import 'package:img_syncer/proto/img_syncer.pb.dart';
import 'package:img_syncer/state_model.dart';
import 'package:img_syncer/telegram_db.dart';
import 'package:img_syncer/telegram_service.dart';

/// Origen de los elementos que se revisan en el modo «Swipe para borrar».
enum SwipeSource { local, remote, telegram }

/// Revisión una a una, de más antiguas a más nuevas: deslizar a la
/// izquierda marca para borrar, a la derecha guarda (no hace nada).
///
/// Seguridad: durante la revisión NO se borra nada. Solo tras la
/// confirmación final (al terminar o al salir con marcadas) se borra
/// con el mecanismo existente según el origen:
/// - local: `PhotoManager.editor.deleteWithIds` (como la selección de
///   la galería) y retirada del modelo.
/// - nube remota: `DeleteRequest` en lote contra el servidor Go (como
///   la selección de la galería) y retirada del modelo.
/// - Telegram: `TelegramService.deleteEntry(entry)` por entrada del
///   histórico (gancho del frente de Telegram) y limpieza del histórico
///   local si el borrado remoto tuvo éxito.
class SwipeRoute extends StatefulWidget {
  const SwipeRoute({
    super.key,
    required this.source,
    this.assets = const <Asset>[],
    this.title,
  });

  final SwipeSource source;

  /// Elementos a revisar para [SwipeSource.local] y
  /// [SwipeSource.remote] (p. ej. solo los de un álbum). Para
  /// [SwipeSource.telegram] se ignora: se lee el histórico.
  final List<Asset> assets;
  final String? title;

  @override
  State<SwipeRoute> createState() => _SwipeRouteState();
}

class _SwipeItem {
  _SwipeItem.asset(Asset a)
      : asset = a,
        entry = null,
        date = a.dateCreated(),
        isVideo = a.isVideo(),
        name = a.hasRemote
            ? a.remote!.path.split('/').last
            : (a.localTitle ?? ''),
        sizeBytes = (a.hasRemote && a.remote!.size != null)
            ? a.remote!.size
            : null;

  _SwipeItem.telegram(TelegramEntry e, Asset? localMatch)
      : asset = localMatch,
        entry = e,
        date = DateTime.tryParse(e.date) ??
            DateTime.tryParse(e.uploadedAt) ??
            DateTime.now(),
        isVideo = (e.mimeType ?? '').startsWith('video/') ||
            _videoExt.hasMatch(e.name.toLowerCase()),
        name = e.name,
        sizeBytes = e.size > 0 ? e.size : null;

  static final RegExp _videoExt =
      RegExp(r'\.(mp4|mov|mkv|webm|avi|3gp|m4v)$');

  /// Asset local/remoto, o la copia local de una entrada de Telegram
  /// si sigue en el dispositivo (solo para la miniatura).
  final Asset? asset;
  final TelegramEntry? entry;
  final DateTime date;
  final bool isVideo;
  String name;
  int? sizeBytes;
  Duration? duration;
  bool metaLoaded = false;
  Future<Uint8List>? imageFuture;
  Future<String?>? previewFuture;
}

enum _Phase { reviewing, deleting, done }

class _SwipeRouteState extends State<SwipeRoute> {
  List<_SwipeItem> _items = <_SwipeItem>[];
  bool _loading = true;

  /// Decisiones en orden: true = marcada para borrar, false = guardada.
  /// El índice actual es `_decisions.length`; deshacer es sacar la última.
  final List<bool> _decisions = <bool>[];
  double _dragX = 0;
  _Phase _phase = _Phase.reviewing;
  bool _allowPop = false;

  int _deletedCount = 0;
  int _failedCount = 0;
  int _freedBytes = 0;
  bool _freedIsEstimate = false;

  VideoPlayerController? _videoController;
  int _videoIndex = -1;

  int get _index => _decisions.length;
  int get _markedCount => _decisions.where((d) => d).length;
  int get _keptCount => _decisions.where((d) => !d).length;
  bool get _finished => !_loading && _index >= _items.length;

  List<_SwipeItem> get _markedItems => <_SwipeItem>[
        for (var i = 0; i < _decisions.length; i++)
          if (_decisions[i]) _items[i],
      ];

  int get _markedBytes =>
      _markedItems.fold(0, (sum, it) => sum + (it.sizeBytes ?? 0));
  bool get _markedBytesIncomplete =>
      _markedItems.any((it) => it.sizeBytes == null);

  @override
  void initState() {
    super.initState();
    if (widget.source == SwipeSource.telegram) {
      _loadTelegram();
    } else {
      final assets = List<Asset>.of(widget.assets)
        ..sort((a, b) => a.dateCreated().compareTo(b.dateCreated()));
      _items = assets.map((a) => _SwipeItem.asset(a)).toList();
      _loading = false;
      _prepareCurrent();
    }
  }

  Future<void> _loadTelegram() async {
    try {
      await TelegramService.refreshDb();
    } catch (_) {
      // Sin réplica WebDAV se trabaja con el histórico local.
      await TelegramDb.instance.loadLocal();
    }
    final entries = List<TelegramEntry>.of(TelegramDb.instance.entries)
      ..sort((a, b) => a.date.compareTo(b.date));
    final localById = <String, Asset>{
      for (final a in assetModel.localAssets)
        if (a.local != null) a.local!.id: a,
    };
    if (!mounted) return;
    setState(() {
      _items = entries
          .map((e) => _SwipeItem.telegram(e, localById[e.localId]))
          .toList();
      _loading = false;
    });
    _prepareCurrent();
  }

  @override
  void dispose() {
    _videoController?.dispose();
    super.dispose();
  }

  /// Carga nombre/tamaño/duración del elemento actual (y la miniatura
  /// del siguiente) sin bloquear la interfaz.
  void _prepareCurrent() {
    if (_index < _items.length) _ensureMeta(_items[_index]);
    if (_index + 1 < _items.length) {
      _items[_index + 1].asset?.thumbnailDataAsync();
    }
  }

  Future<void> _ensureMeta(_SwipeItem item) async {
    if (item.metaLoaded) return;
    item.metaLoaded = true;
    final a = item.asset;
    if (a == null || item.entry != null) return;
    try {
      final name = await a.originName();
      if (name.isNotEmpty) item.name = name;
    } catch (_) {}
    if (item.sizeBytes == null) {
      try {
        final mb = await a.size();
        if (mb > 0) item.sizeBytes = (mb * 1024 * 1024).round();
      } catch (_) {}
    }
    if (item.isVideo && item.duration == null) {
      try {
        final d = await a.videoDuration();
        if (d > Duration.zero) item.duration = d;
      } catch (_) {}
    }
    if (mounted) setState(() {});
  }

  void _stopVideo() {
    _videoController?.dispose();
    _videoController = null;
    _videoIndex = -1;
  }

  void _decide(bool markDelete) {
    if (_phase != _Phase.reviewing || _finished) return;
    _stopVideo();
    setState(() {
      _decisions.add(markDelete);
      _dragX = 0;
    });
    // El tamaño de la marcada hace falta para el espacio estimado.
    if (markDelete) _ensureMeta(_items[_index - 1]);
    _prepareCurrent();
  }

  void _undo() {
    if (_phase != _Phase.reviewing || _decisions.isEmpty) return;
    _stopVideo();
    setState(() {
      _decisions.removeLast();
      _dragX = 0;
    });
    _prepareCurrent();
  }

  Future<void> _toggleVideo(_SwipeItem item) async {
    final l10n = AppLocalizations.of(context)!;
    if (_videoController != null && _videoIndex == _index) {
      if (_videoController!.value.isPlaying) {
        await _videoController!.pause();
      } else {
        await _videoController!.play();
      }
      if (mounted) setState(() {});
      return;
    }
    final a = item.asset;
    // Telegram (cifrado/opaco) y remoto cifrado no se pueden reproducir
    // aquí; se queda la miniatura con el icono de play.
    if (a == null || item.entry != null || a.isEncrypted) return;
    try {
      VideoPlayerController controller;
      if (a.hasLocal) {
        final file = await a.getLocalFile();
        if (file == null) throw Exception('no local file');
        controller = VideoPlayerController.file(file);
      } else {
        var uri = a.remote!.path;
        if (!uri.startsWith('/')) uri = '/$uri';
        controller =
            VideoPlayerController.networkUrl(Uri.parse('$httpBaseUrl$uri'));
      }
      await controller.initialize();
      if (!mounted) {
        await controller.dispose();
        return;
      }
      _stopVideo();
      _videoController = controller;
      _videoIndex = _index;
      await controller.play();
      if (mounted) setState(() {});
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.swipeVideoPlayFailed)),
        );
      }
    }
  }

  /// Confirmación final. Devuelve true solo si el usuario confirma el
  /// borrado; salir sin borrar y seguir revisando no borran nada.
  Future<void> _confirmAndDelete({required bool exiting}) async {
    final l10n = AppLocalizations.of(context)!;
    final size = _formatBytes(_markedBytes,
        estimate: _markedBytesIncomplete);
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.swipeConfirmTitle(_markedCount)),
        content: Text(l10n.swipeConfirmBody(size)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(l10n.cancel),
          ),
          if (exiting)
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'discard'),
              child: Text(l10n.swipeDiscardAndExit),
            ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, 'delete'),
            child: Text(l10n.delete),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (choice == 'discard') {
      _allowPop = true;
      Navigator.pop(context);
    } else if (choice == 'delete') {
      await _deleteMarked();
    }
  }

  Future<void> _deleteMarked() async {
    final l10n = AppLocalizations.of(context)!;
    final marked = _markedItems;
    if (marked.isEmpty) return;
    // Asegura tamaños para el resumen de espacio liberado.
    await Future.wait(marked.map(_ensureMeta));
    if (!mounted) return;
    setState(() => _phase = _Phase.deleting);
    var deleted = <_SwipeItem>[];
    var failed = 0;
    try {
      if (widget.source == SwipeSource.local) {
        final ids = marked
            .where((it) => it.asset != null && it.asset!.hasLocal)
            .map((it) => it.asset!.local!.id)
            .toList();
        // Android puede pedir confirmación del sistema (papelera);
        // devuelve los ids realmente borrados.
        final deletedIds =
            await PhotoManager.editor.deleteWithIds(ids);
        final deletedSet = deletedIds.toSet();
        deleted = marked
            .where((it) =>
                it.asset != null &&
                it.asset!.hasLocal &&
                deletedSet.contains(it.asset!.local!.id))
            .toList();
        failed = marked.length - deleted.length;
        assetModel.removeLocalAssetsByIDs(deletedIds);
        stateModel.removeSyncedPhotos(deletedIds);
        await stateModel.saveSyncedIDs();
      } else if (widget.source == SwipeSource.remote) {
        final paths = marked
            .where((it) => it.asset != null && it.asset!.hasRemote)
            .map((it) => it.asset!.remote!.path)
            .toList();
        final cli = marked.first.asset!.remote!.cli;
        final rsp = await cli.delete(DeleteRequest(paths: paths));
        if (!rsp.success) {
          throw Exception(rsp.message);
        }
        deleted = marked;
        for (final it in marked) {
          assetModel.removeRemoteAsset(it.asset!);
          final id = await findLocalIDByAsset(it.asset!);
          if (id != null) stateModel.removeSyncedPhotos([id]);
        }
        await stateModel.saveSyncedIDs();
      } else {
        // Telegram: borrado remoto entrada a entrada con el gancho
        // del frente de Telegram.
        final db = TelegramDb.instance;
        final deletedLocalIds = <String>[];
        for (final it in marked) {
          final entry = it.entry!;
          var ok = false;
          try {
            ok = await TelegramService.deleteEntry(entry);
          } catch (_) {
            ok = false;
          }
          if (ok) {
            deleted.add(it);
            deletedLocalIds.add(entry.localId);
            // Limpieza idempotente del histórico local: si
            // deleteEntry ya lo retiró, esto no hace nada.
            db.entries.removeWhere((e) => e.key == entry.key);
          } else {
            failed++;
          }
        }
        if (deleted.isNotEmpty) {
          await db.saveLocal();
          db.revision.value++;
          stateModel.removeSyncedPhotos(deletedLocalIds);
          await stateModel.saveSyncedIDs();
        }
      }
    } catch (e) {
      // Fallo en lote (local/remoto): no se da nada por borrado y se
      // vuelve a la revisión para reintentar, deshacer o salir.
      if (!mounted) return;
      setState(() => _phase = _Phase.reviewing);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${l10n.swipeDeleteFailed(marked.length)}: $e')),
      );
      return;
    }
    if (!mounted) return;
    setState(() {
      _phase = _Phase.done;
      _deletedCount = deleted.length;
      _failedCount = failed;
      _freedBytes =
          deleted.fold(0, (sum, it) => sum + (it.sizeBytes ?? 0));
      _freedIsEstimate = deleted.any((it) => it.sizeBytes == null);
    });
  }

  String _formatBytes(int bytes, {bool estimate = false}) {
    final prefix = estimate ? '≈ ' : '';
    if (bytes < 1024) return '$prefix$bytes B';
    if (bytes < 1024 * 1024) {
      return '$prefix${(bytes / 1024).toStringAsFixed(0)} KB';
    }
    if (bytes < 1024 * 1024 * 1024) {
      return '$prefix${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
    }
    return '$prefix${(bytes / 1024 / 1024 / 1024).toStringAsFixed(2)} GB';
  }

  String _formatDuration(Duration d) {
    final m = d.inMinutes;
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    if (m >= 60) {
      final h = d.inHours;
      final mm = (m % 60).toString().padLeft(2, '0');
      return '$h:$mm:$s';
    }
    return '$m:$s';
  }

  Widget _cardImage(_SwipeItem item) {
    final a = item.asset;
    if (a != null && item.entry == null) {
      item.imageFuture ??= a.imageDataAsync();
      return FutureBuilder<Uint8List>(
        future: item.imageFuture,
        builder: (context, snap) {
          if (snap.hasData && snap.data!.isNotEmpty) {
            return Image.memory(snap.data!, fit: BoxFit.cover);
          }
          if (a.loadThumbnailFinished()) {
            return Image(image: a.thumbnailProvider(), fit: BoxFit.cover);
          }
          return const Center(child: CircularProgressIndicator());
        },
      );
    }
    // Telegram: miniatura de la copia local si existe; si no, la
    // vista previa sin cifrar; si no, icono.
    if (a != null) {
      if (!a.loadThumbnailFinished()) {
        a.thumbnailDataAsync().then((_) {
          if (mounted) setState(() {});
        });
      } else {
        return Image(image: a.thumbnailProvider(), fit: BoxFit.cover);
      }
    }
    final entry = item.entry;
    if (entry != null && !entry.encrypted && entry.previewFileId != null) {
      item.previewFuture ??= () async {
        try {
          return await TelegramService.fileDownloadUrl(entry.previewFileId!);
        } catch (_) {
          return null;
        }
      }();
      return FutureBuilder<String?>(
        future: item.previewFuture,
        builder: (context, snap) {
          final url = snap.data;
          if (url != null && url.isNotEmpty) {
            return Image.network(url,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => _cardPlaceholder(item));
          }
          return _cardPlaceholder(item);
        },
      );
    }
    return _cardPlaceholder(item);
  }

  Widget _cardPlaceholder(_SwipeItem item) {
    final entry = item.entry;
    return Container(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: Center(
        child: Icon(
          entry != null && entry.encrypted
              ? Icons.lock_outline
              : item.isVideo
                  ? Icons.videocam_outlined
                  : Icons.image_outlined,
          size: 72,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }

  Widget _card(_SwipeItem item) {
    final l10n = AppLocalizations.of(context)!;
    final locale = Localizations.localeOf(context).languageCode;
    final dateText = DateFormat.yMMMd(locale).add_Hm().format(item.date);
    final metaParts = <String>[
      dateText,
      if (item.sizeBytes != null) _formatBytes(item.sizeBytes!),
    ];
    final showVideo =
        _videoController != null && _videoIndex == _index;
    var dragFraction = _dragX.abs() / 110;
    if (dragFraction > 1.0) dragFraction = 1.0;
    return GestureDetector(
      onHorizontalDragUpdate: (details) {
        if (_phase != _Phase.reviewing) return;
        setState(() => _dragX += details.delta.dx);
      },
      onHorizontalDragEnd: (details) {
        if (_phase != _Phase.reviewing) return;
        final velocity = details.primaryVelocity ?? 0;
        if (_dragX < -90 || velocity < -650) {
          _decide(true);
        } else if (_dragX > 90 || velocity > 650) {
          _decide(false);
        } else {
          setState(() => _dragX = 0);
        }
      },
      onTap: item.isVideo ? () => _toggleVideo(item) : null,
      child: Transform.translate(
        offset: Offset(_dragX, 0),
        child: Transform.rotate(
          angle: _dragX / 1400,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(24),
            child: Stack(
              fit: StackFit.expand,
              children: [
                Container(
                  color:
                      Theme.of(context).colorScheme.surfaceContainerHighest,
                ),
                if (showVideo)
                  Container(
                    color: Colors.black,
                    child: Center(
                      child: AspectRatio(
                        aspectRatio:
                            _videoController!.value.aspectRatio == 0
                                ? 16 / 9
                                : _videoController!.value.aspectRatio,
                        child: VideoPlayer(_videoController!),
                      ),
                    ),
                  )
                else
                  _cardImage(item),
                if (item.isVideo && !showVideo)
                  Center(
                    child: Container(
                      padding: const EdgeInsets.all(14),
                      decoration: const BoxDecoration(
                        color: Colors.black45,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.play_arrow,
                          color: Colors.white, size: 44),
                    ),
                  ),
                if (item.isVideo && item.duration != null)
                  Positioned(
                    top: 12,
                    right: 12,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: Colors.black54,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(_formatDuration(item.duration!),
                          style: const TextStyle(color: Colors.white)),
                    ),
                  ),
                if (_dragX < -8)
                  Positioned(
                    top: 16,
                    right: 16,
                    child: Opacity(
                      opacity: dragFraction,
                      child: _badge(l10n.delete, Colors.red),
                    ),
                  ),
                if (_dragX > 8)
                  Positioned(
                    top: 16,
                    left: 16,
                    child: Opacity(
                      opacity: dragFraction,
                      child: _badge(l10n.swipeKeep, Colors.green),
                    ),
                  ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(16, 28, 16, 14),
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Colors.transparent, Colors.black54],
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (item.name.isNotEmpty)
                          Text(item.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w600)),
                        Text(metaParts.join(' · '),
                            style: const TextStyle(color: Colors.white70)),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _badge(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(text.toUpperCase(),
          style: const TextStyle(
              color: Colors.white, fontWeight: FontWeight.bold)),
    );
  }

  Widget _header() {
    final l10n = AppLocalizations.of(context)!;
    final total = _items.length;
    var current = _index + 1;
    if (current > total) current = total;
    if (total == 0) current = 0;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: Column(
        children: [
          Text(l10n.swipeProgress(current, total),
              style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 6),
          LinearProgressIndicator(
            value: total == 0 ? 0 : _index / total,
            minHeight: 6,
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            alignment: WrapAlignment.center,
            children: [
              Chip(
                avatar: const Icon(Icons.delete_outline,
                    size: 18, color: Colors.red),
                label: Text(l10n.swipeToDelete(_markedCount)),
              ),
              Chip(
                avatar:
                    const Icon(Icons.check, size: 18, color: Colors.green),
                label: Text(l10n.swipeKept(_keptCount)),
              ),
              Chip(
                avatar: const Icon(Icons.sd_storage_outlined, size: 18),
                label: Text(l10n.swipeSpaceToFree(_formatBytes(
                    _markedBytes,
                    estimate: _markedBytesIncomplete))),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _actionButtons() {
    final l10n = AppLocalizations.of(context)!;
    final enabled = _phase == _Phase.reviewing && !_finished;
    Widget button(IconData icon, String label, Color color,
        VoidCallback? onPressed) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 72,
            height: 72,
            child: OutlinedButton(
              onPressed: onPressed,
              style: OutlinedButton.styleFrom(
                shape: const CircleBorder(),
                side: BorderSide(color: color, width: 2),
                foregroundColor: color,
                padding: EdgeInsets.zero,
              ),
              child: Icon(icon, size: 34),
            ),
          ),
          const SizedBox(height: 4),
          Text(label),
        ],
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 10, 24, 6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              button(Icons.close, l10n.delete, Colors.red,
                  enabled ? () => _decide(true) : null),
              button(Icons.check, l10n.swipeKeep, Colors.green,
                  enabled ? () => _decide(false) : null),
            ],
          ),
          const SizedBox(height: 6),
          Text(l10n.swipeHint,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant)),
        ],
      ),
    );
  }

  Widget _summaryBody() {
    final l10n = AppLocalizations.of(context)!;
    final done = _phase == _Phase.done;
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(done ? Icons.check_circle_outline : Icons.swap_horiz,
              size: 72,
              color: Theme.of(context).colorScheme.primary),
          const SizedBox(height: 16),
          Text(l10n.swipeDoneTitle,
              style: Theme.of(context).textTheme.headlineSmall,
              textAlign: TextAlign.center),
          const SizedBox(height: 12),
          Text(
            done
                ? l10n.swipeSummary(_keptCount, _deletedCount,
                    _formatBytes(_freedBytes, estimate: _freedIsEstimate))
                : l10n.swipeMarkedSummary(
                    _keptCount,
                    _markedCount,
                    _formatBytes(_markedBytes,
                        estimate: _markedBytesIncomplete)),
            textAlign: TextAlign.center,
          ),
          if (done && _failedCount > 0) ...[
            const SizedBox(height: 8),
            Text(l10n.swipeDeleteFailed(_failedCount),
                textAlign: TextAlign.center,
                style: TextStyle(
                    color: Theme.of(context).colorScheme.error)),
          ],
          const SizedBox(height: 24),
          if (_phase == _Phase.deleting)
            Column(
              children: [
                const CircularProgressIndicator(),
                const SizedBox(height: 12),
                Text(l10n.swipeDeleting),
              ],
            )
          else if (done)
            FilledButton(
              onPressed: () {
                _allowPop = true;
                Navigator.pop(context);
              },
              child: Text(l10n.swipeClose),
            )
          else ...[
            if (_markedCount > 0)
              FilledButton.icon(
                onPressed: () => _confirmAndDelete(exiting: false),
                icon: const Icon(Icons.delete_outline),
                label: Text(l10n.swipeDeleteNow(_markedCount)),
              ),
            const SizedBox(height: 10),
            TextButton(
              onPressed: () {
                _allowPop = true;
                Navigator.pop(context);
              },
              child: Text(_markedCount > 0
                  ? l10n.swipeDiscardAndExit
                  : l10n.swipeClose),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final canPop = _allowPop ||
        _phase == _Phase.done ||
        (_phase == _Phase.reviewing && _markedCount == 0);
    return PopScope(
      canPop: canPop,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop || _phase == _Phase.deleting) return;
        // Salir con marcadas: confirmación final antes de borrar.
        _confirmAndDelete(exiting: true);
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.title ?? l10n.swipeDelete),
          actions: [
            IconButton(
              tooltip: l10n.swipeUndo,
              icon: const Icon(Icons.undo),
              onPressed: (_phase == _Phase.reviewing &&
                      _decisions.isNotEmpty)
                  ? _undo
                  : null,
            ),
          ],
        ),
        body: SafeArea(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _items.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(l10n.swipeEmpty,
                            textAlign: TextAlign.center),
                      ),
                    )
                  : Column(
                      children: [
                        _header(),
                        Expanded(
                          child: _finished ||
                                  _phase != _Phase.reviewing
                              ? _summaryBody()
                              : Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                      16, 8, 16, 4),
                                  child: _card(_items[_index]),
                                ),
                        ),
                        if (!_finished && _phase == _Phase.reviewing)
                          _actionButtons(),
                      ],
                    ),
        ),
      ),
    );
  }
}
