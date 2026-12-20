import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:img_syncer/asset.dart';
import 'package:img_syncer/gallery_viewer_route.dart';
import 'package:img_syncer/global.dart';
import 'package:img_syncer/l10n/app_localizations.dart';
import 'package:img_syncer/settings_route.dart';
import 'package:img_syncer/state_model.dart';
import 'package:img_syncer/swipe_route.dart';
import 'package:img_syncer/util.dart';
import 'package:img_syncer/wdfotos_data.dart';
import 'package:img_syncer/wdfotos_icon.dart';
import 'package:img_syncer/wdfotos_settings.dart';

/// Pestaña Inicio estilo iOS Collections/Home: Recuerdos, Ancladas,
/// Álbumes, Hoy, Esta semana y Reciente.
class HomeBody extends StatefulWidget {
  const HomeBody({super.key});
  @override
  State<HomeBody> createState() => _HomeBodyState();
}

class _HomeBodyState extends State<HomeBody> {
  DateTime _calMonth = DateTime(DateTime.now().year, DateTime.now().month);
  @override
  void initState() {
    super.initState();
    WdFotosData.instance.addListener(_refresh);
    settingModel.addListener(_refresh);
  }

  @override
  void dispose() {
    WdFotosData.instance.removeListener(_refresh);
    settingModel.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  void _openViewer(List<Asset> assets, int index) {
    final all = assetModel.localAssets;
    final origin = all.indexOf(assets[index]);
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => GalleryViewerRoute(
          useLocal: true,
          originIndex: origin < 0 ? 0 : origin,
        ),
      ),
    );
  }

  Widget _thumb(Asset a, double size, {VoidCallback? onTap}) =>
      _thumbSized(a, size, size, onTap: onTap);

  Widget _thumbSized(Asset a, double width, double height,
      {VoidCallback? onTap}) {
    if (!a.loadThumbnailFinished()) {
      a.thumbnailDataAsync().then((_) {
        if (mounted) setState(() {});
      });
    }
    return GestureDetector(
      onTap: onTap,
      onLongPress: () => _photoMenu(a),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: SizedBox(
          width: width,
          height: height,
          child: a.loadThumbnailFinished()
              ? Image(image: a.thumbnailProvider(), fit: BoxFit.cover)
              : Container(color: Theme.of(context).colorScheme.surfaceContainerHighest),
        ),
      ),
    );
  }

  Future<void> _photoMenu(Asset a) async {
    final l10n = AppLocalizations.of(context)!;
    final data = WdFotosData.instance;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: Icon(data.isPinned(a)
                  ? Icons.push_pin
                  : Icons.push_pin_outlined),
              title: Text(data.isPinned(a) ? l10n.unpin : l10n.pin),
              onTap: () async {
                Navigator.pop(ctx);
                await data.togglePin(a);
              },
            ),
            ListTile(
              leading: const Icon(Icons.photo_album_outlined),
              title: Text(l10n.addToAlbum),
              onTap: () {
                Navigator.pop(ctx);
                _chooseAlbum(a);
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _chooseAlbum(Asset a) async {
    final l10n = AppLocalizations.of(context)!;
    final data = WdFotosData.instance;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final album in data.albums)
              ListTile(
                leading: const Icon(Icons.photo_album_outlined),
                title: Text(album.name),
                trailing: album.items.contains(WdFotosData.keyOf(a))
                    ? const Icon(Icons.check)
                    : null,
                onTap: () async {
                  Navigator.pop(ctx);
                  await data.toggleInAlbum(album, a);
                },
              ),
            ListTile(
              leading: const Icon(Icons.add),
              title: Text(l10n.newAlbum),
              onTap: () {
                Navigator.pop(ctx);
                _createAlbum();
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _createAlbum() async {
    final l10n = AppLocalizations.of(context)!;
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.newAlbum),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: InputDecoration(labelText: l10n.albumName),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(MaterialLocalizations.of(ctx).cancelButtonLabel)),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, controller.text),
              child: Text(l10n.create)),
        ],
      ),
    );
    if (name != null && name.trim().isNotEmpty) {
      await WdFotosData.instance.createAlbum(name);
    }
  }

  Widget _section(String title, List<Asset> assets, {double size = 110}) {
    if (assets.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
          child: Text(title,
              style: Theme.of(context)
                  .textTheme
                  .titleLarge
                  ?.copyWith(fontWeight: FontWeight.bold)),
        ),
        SizedBox(
          height: size,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: assets.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (_, i) =>
                _thumb(assets[i], size, onTap: () => _openViewer(assets, i)),
          ),
        ),
      ],
    );
  }


  /// Cuadrícula uniforme con toda la colección local.
  Widget _gridBody(List<Asset> all) {
    final cols = settingModel.localColumns.clamp(2, 6);
    return GridView.builder(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 110),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: cols,
        mainAxisSpacing: 4,
        crossAxisSpacing: 4,
      ),
      itemCount: all.length,
      itemBuilder: (_, i) => LayoutBuilder(
        builder: (_, c) => _thumbSized(all[i], c.maxWidth, c.maxWidth,
            onTap: () => _openViewer(all, i)),
      ),
    );
  }

  /// Mosaico: columnas con alturas variadas según un patrón fijo.
  Widget _mosaicBody(List<Asset> all) {
    const pattern = <double>[210, 130, 160, 120, 190, 140, 170, 125];
    final cols = 3;
    final columns = List<List<int>>.generate(cols, (_) => <int>[]);
    for (var i = 0; i < all.length; i++) {
      columns[i % cols].add(i);
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 110),
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var c = 0; c < cols; c++) ...[
              if (c > 0) const SizedBox(width: 6),
              Expanded(
                child: Column(
                  children: [
                    for (final i in columns[c]) ...[
                      LayoutBuilder(
                        builder: (_, box) => _thumbSized(
                          all[i],
                          box.maxWidth,
                          pattern[i % pattern.length],
                          onTap: () => _openViewer(all, i),
                        ),
                      ),
                      const SizedBox(height: 6),
                    ],
                  ],
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }

  /// Calendario de verdad: rejilla mensual lunes-domingo, cada día
  /// con la miniatura de su primera foto y contador si hay más.
  /// Flechas para cambiar de mes; tocar un día abre su primera foto.
  Widget _calendarBody(List<Asset> all, String locale) {
    final month = _calMonth;
    final byDay = <int, List<Asset>>{};
    for (final a in all) {
      final d = a.dateCreated();
      if (d.year == month.year && d.month == month.month) {
        byDay.putIfAbsent(d.day, () => <Asset>[]).add(a);
      }
    }
    final first = DateTime(month.year, month.month, 1);
    final daysInMonth = DateTime(month.year, month.month + 1, 0).day;
    final lead = first.weekday - 1; // lunes = 0 huecos
    final cells = lead + daysInMonth;
    final rows = (cells / 7).ceil();
    final now = DateTime.now();
    final weekdays = locale == 'en'
        ? const <String>['M', 'T', 'W', 'T', 'F', 'S', 'S']
        : locale == 'zh'
            ? const <String>['一', '二', '三', '四', '五', '六', '日']
            : const <String>['L', 'M', 'X', 'J', 'V', 'S', 'D'];
    return ListView(
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 110),
      children: [
        Row(
          children: [
            IconButton(
              icon: const Icon(Icons.chevron_left),
              onPressed: () => setState(() =>
                  _calMonth = DateTime(month.year, month.month - 1)),
            ),
            Expanded(
              child: Text(
                wdMonthYear(month, locale),
                textAlign: TextAlign.center,
                style: Theme.of(context)
                    .textTheme
                    .titleLarge
                    ?.copyWith(fontWeight: FontWeight.bold),
              ),
            ),
            IconButton(
              icon: const Icon(Icons.chevron_right),
              onPressed: () => setState(() =>
                  _calMonth = DateTime(month.year, month.month + 1)),
            ),
          ],
        ),
        Row(
          children: [
            for (final w in weekdays)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Text(w,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.labelLarge),
                ),
              ),
          ],
        ),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 7,
            mainAxisSpacing: 3,
            crossAxisSpacing: 3,
            childAspectRatio: 0.82,
          ),
          itemCount: rows * 7,
          itemBuilder: (_, i) {
            final day = i - lead + 1;
            if (day < 1 || day > daysInMonth) {
              return const SizedBox.shrink();
            }
            final items = byDay[day] ?? const <Asset>[];
            final isToday = now.year == month.year &&
                now.month == month.month &&
                now.day == day;
            return GestureDetector(
              onTap: items.isEmpty
                  ? null
                  : () => _openViewer(items, 0),
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  border: isToday
                      ? Border.all(
                          color: Theme.of(context).colorScheme.primary,
                          width: 2)
                      : null,
                  color: items.isEmpty
                      ? Theme.of(context)
                          .colorScheme
                          .surfaceContainerHighest
                          .withOpacity(0.45)
                      : null,
                ),
                clipBehavior: Clip.antiAlias,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (items.isNotEmpty)
                      LayoutBuilder(
                        builder: (_, c) => _thumbSized(
                            items.first, c.maxWidth, c.maxHeight),
                      ),
                    Positioned(
                      top: 2,
                      left: 4,
                      child: Text(
                        '$day',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                          color: items.isEmpty
                              ? Theme.of(context)
                                  .colorScheme
                                  .onSurfaceVariant
                              : Colors.white,
                          shadows: items.isEmpty
                              ? null
                              : const <Shadow>[
                                  Shadow(blurRadius: 4, color: Colors.black)
                                ],
                        ),
                      ),
                    ),
                    if (items.length > 1)
                      Positioned(
                        right: 3,
                        bottom: 3,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 5, vertical: 1),
                          decoration: BoxDecoration(
                            color: Colors.black54,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text('${items.length}',
                              style: const TextStyle(
                                  color: Colors.white, fontSize: 11)),
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final locale = Localizations.localeOf(context).languageCode;
    return Consumer<AssetModel>(
      builder: (context, model, _) {
        final all = model.localAssets
            .where((a) => settingModel.onlyEncrypted
                ? a.isEncrypted
                : settingModel.showEncryptedAlways || !a.isEncrypted)
            .toList();
        final now = DateTime.now();
        bool sameDay(DateTime d, DateTime o) =>
            d.year == o.year && d.month == o.month && d.day == o.day;
        final today = all.where((a) => sameDay(a.dateCreated(), now)).toList();
        final week = all
            .where((a) => a.dateCreated().isAfter(now.subtract(const Duration(days: 7))))
            .take(30)
            .toList();
        final recent = all.take(30).toList();
        final memories = all
            .where((a) {
              final d = a.dateCreated();
              return d.year < now.year && d.month == now.month;
            })
            .take(30)
            .toList();
        final data = WdFotosData.instance;
        final pinned =
            all.where((a) => data.isPinned(a)).toList();
        final style = settingModel.localViewStyle;
        return Scaffold(
          appBar: AppBar(
            toolbarHeight: 70,
            title: Row(
              children: [
                Container(
                  padding: const EdgeInsets.only(right: 4),
                  child: const WdFotosIcon(size: 40),
                ),
                const SizedBox(width: 4),
                Text(
                  'wdFotos',
                  style: Theme.of(context)
                      .textTheme
                      .headlineLarge!
                      .copyWith(fontFamily: 'Sriracha-Regular'),
                ),
              ],
            ),
            actions: [
              IconButton(
                tooltip: style == 'calendar'
                    ? l10n.calendarView
                    : style == 'mosaic'
                        ? l10n.mosaicView
                        : style == 'grid'
                            ? l10n.gridView
                            : l10n.sectionsView,
                icon: Icon(style == 'calendar'
                    ? Icons.calendar_month
                    : style == 'mosaic'
                        ? Icons.dashboard_customize_outlined
                        : style == 'grid'
                            ? Icons.grid_view_outlined
                            : Icons.collections_outlined),
                onPressed: () async {
                  // Rotación: secciones → cuadrícula → mosaico →
                  // calendario → secciones. El modo secciones de
                  // siempre sigue accesible como primer estado.
                  final next = style == 'sections'
                      ? 'grid'
                      : style == 'grid'
                          ? 'mosaic'
                          : style == 'mosaic'
                              ? 'calendar'
                              : 'sections';
                  await WdFotosSettings.setViewStyle(true, next);
                  setState(() {});
                },
              ),
              PopupMenuButton<String>(
                icon: const Icon(Icons.more_vert),
                onSelected: (v) {
                  if (v == 'settings') {
                    Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) => const SettingsRoute()));
                  } else if (v == 'album') {
                    _createAlbum();
                  } else if (v == 'swipe') {
                    Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) => SwipeRoute(
                                source: SwipeSource.local, assets: all)));
                  }
                },
                itemBuilder: (_) => [
                  PopupMenuItem(value: 'album', child: Text(l10n.newAlbum)),
                  PopupMenuItem(
                      value: 'swipe', child: Text(l10n.swipeDelete)),
                  PopupMenuItem(
                      value: 'settings', child: Text(l10n.settings)),
                ],
              ),
            ],
          ),
          body: style == 'grid'
              ? _gridBody(all)
              : style == 'mosaic'
                  ? _mosaicBody(all)
                  : style == 'calendar'
                      ? _calendarBody(all, locale)
                      : ListView(
                          padding: const EdgeInsets.only(bottom: 110),
                          children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Text(
                  wdFullDate(now, locale),
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color:
                          Theme.of(context).colorScheme.onSurfaceVariant),
                ),
              ),
              _section(l10n.memories, memories, size: 150),
              if (pinned.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(l10n.pinned,
                          style: Theme.of(context)
                              .textTheme
                              .titleLarge
                              ?.copyWith(fontWeight: FontWeight.bold)),
                      const SizedBox(height: 6),
                      Text(l10n.noPinned),
                    ],
                  ),
                )
              else
                _section(l10n.pinned, pinned),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(l10n.albums,
                          style: Theme.of(context)
                              .textTheme
                              .titleLarge
                              ?.copyWith(fontWeight: FontWeight.bold)),
                    ),
                    IconButton(
                        icon: const Icon(Icons.add_circle_outline),
                        onPressed: _createAlbum),
                  ],
                ),
              ),
              if (data.albums.isNotEmpty)
                SizedBox(
                  height: 150,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    itemCount: data.albums.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 10),
                    itemBuilder: (_, i) {
                      final album = data.albums[i];
                      final items = all
                          .where((a) =>
                              album.items.contains(WdFotosData.keyOf(a)))
                          .toList();
                      return GestureDetector(
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => AlbumRoute(
                                album: album, assets: items),
                          ),
                        ),
                        onLongPress: () async {
                          final ok = await showDialog<bool>(
                            context: context,
                            builder: (ctx) => AlertDialog(
                              title: Text(l10n.deleteAlbum),
                              content: Text(album.name),
                              actions: [
                                TextButton(
                                    onPressed: () =>
                                        Navigator.pop(ctx, false),
                                    child: Text(MaterialLocalizations.of(ctx)
                                        .cancelButtonLabel)),
                                FilledButton(
                                    onPressed: () =>
                                        Navigator.pop(ctx, true),
                                    child: Text(l10n.delete)),
                              ],
                            ),
                          );
                          if (ok == true) {
                            await WdFotosData.instance.deleteAlbum(album);
                          }
                        },
                        child: SizedBox(
                          width: 120,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (items.isNotEmpty)
                                _thumb(items.first, 110)
                              else
                                Container(
                                  width: 110,
                                  height: 110,
                                  decoration: BoxDecoration(
                                    color: Theme.of(context)
                                        .colorScheme
                                        .surfaceContainerHighest,
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                  child: const Icon(
                                      Icons.photo_album_outlined,
                                      size: 36),
                                ),
                              const SizedBox(height: 4),
                              Text(album.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w600)),
                              Text('${items.length} ${l10n.photosCount}',
                                  style: Theme.of(context)
                                      .textTheme
                                      .bodySmall),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
                            _section(l10n.today, today),
                            _section(l10n.thisWeek, week),
                            _section(l10n.recent, recent),
                          ],
                        ),
        );
      },
    );
  }
}

class AlbumRoute extends StatelessWidget {
  const AlbumRoute({super.key, required this.album, required this.assets});
  final WdAlbum album;
  final List<Asset> assets;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Scaffold(
      appBar: AppBar(
        title: Text(album.name),
        actions: [
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert),
            onSelected: (v) {
              if (v == 'swipe') {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => SwipeRoute(
                      source: SwipeSource.local,
                      assets: assets,
                      title: '${l10n.swipeDelete} · ${album.name}',
                    ),
                  ),
                );
              }
            },
            itemBuilder: (_) => [
              PopupMenuItem(value: 'swipe', child: Text(l10n.swipeDelete)),
            ],
          ),
        ],
      ),
      body: GridView.builder(
        padding: const EdgeInsets.all(8),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 3,
          mainAxisSpacing: 4,
          crossAxisSpacing: 4,
        ),
        itemCount: assets.length,
        itemBuilder: (_, i) {
          final a = assets[i];
          if (!a.loadThumbnailFinished()) a.thumbnailDataAsync();
          return ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: a.loadThumbnailFinished()
                ? Image(image: a.thumbnailProvider(), fit: BoxFit.cover)
                : Container(
                    color: Theme.of(context)
                        .colorScheme
                        .surfaceContainerHighest),
          );
        },
      ),
    );
  }
}
