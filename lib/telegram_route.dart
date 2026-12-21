import 'dart:io';

import 'package:chewie/chewie.dart';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import 'package:img_syncer/global.dart';
import 'package:img_syncer/state_model.dart';
import 'package:img_syncer/telegram_client_service.dart';
import 'package:img_syncer/telegram_db.dart';
import 'package:img_syncer/telegram_service.dart';
import 'package:img_syncer/wdfotos_settings.dart';

String telegramErrorText(Object e) {
  if (e is TelegramException) {
    switch (e.code) {
      case 'notConfigured':
        return l10n.telegramNotConfigured;
      case 'needPassword':
        return l10n.telegramNeedPassword;
      case 'tooLarge':
        return '${l10n.uploadFailed}: ${e.detail}';
      case 'downloadUnavailable':
        return e.detail.isEmpty
            ? l10n.telegramDownloadUnavailable
            : '${l10n.telegramDownloadUnavailable}: ${e.detail}';
      case 'decryptFailed':
        return l10n.telegramDecryptFailed;
      case 'webDavNotConfigured':
        return l10n.telegramWebDavNotConfigured;
      default:
        return '${l10n.uploadFailed}: ${e.detail}';
    }
  }
  return '${l10n.uploadFailed}: $e';
}

/// Ajustes de Telegram: bot, chat, tema/hilo, cifrado por defecto,
/// copia JSON en WebDAV, subida total/nueva e histórico.
class TelegramRoute extends StatefulWidget {
  const TelegramRoute({Key? key}) : super(key: key);

  @override
  State<TelegramRoute> createState() => _TelegramRouteState();
}

class _TelegramRouteState extends State<TelegramRoute> {
  final _token = TextEditingController();
  final _chatId = TextEditingController();
  final _topicId = TextEditingController();
  final _webDavUrl = TextEditingController();
  final _webDavUser = TextEditingController();
  final _webDavPassword = TextEditingController();
  final _deviceName = TextEditingController();
  final _apiId = TextEditingController();
  final _apiHash = TextEditingController();
  final _phone = TextEditingController();
  final _code = TextEditingController();
  final _password2fa = TextEditingController();
  bool _encrypt = true;
  bool _busy = false;
  String _progress = '';

  @override
  void initState() {
    super.initState();
    _token.text = WdFotosSettings.telegramToken;
    _chatId.text = WdFotosSettings.telegramChatId;
    _topicId.text = WdFotosSettings.telegramTopicId;
    _webDavUrl.text = WdFotosSettings.telegramWebDavUrl;
    _webDavUser.text = WdFotosSettings.telegramWebDavUser;
    _webDavPassword.text = WdFotosSettings.telegramWebDavPassword;
    _encrypt = WdFotosSettings.telegramEncryptByDefault;
    _apiId.text = WdFotosSettings.telegramApiId;
    _apiHash.text = WdFotosSettings.telegramApiHash;
    _phone.text = WdFotosSettings.telegramPhone;
    TelegramClientService.instance.authState.addListener(_refresh);
    TelegramClientService.instance.lastError.addListener(_refresh);
    TelegramClientService.instance.start();
    TelegramDevice.name().then((name) {
      if (mounted && _deviceName.text.isEmpty) _deviceName.text = name;
    });
    TelegramService.refreshDb().then((_) {
      if (mounted) setState(() {});
    });
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    TelegramClientService.instance.authState.removeListener(_refresh);
    TelegramClientService.instance.lastError.removeListener(_refresh);
    for (final c in [
      _token,
      _chatId,
      _topicId,
      _webDavUrl,
      _webDavUser,
      _webDavPassword,
      _deviceName,
      _apiId,
      _apiHash,
      _phone,
      _code,
      _password2fa,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _connectClient() async {
    if (_apiId.text.trim().isEmpty ||
        _apiHash.text.trim().isEmpty ||
        _phone.text.trim().isEmpty) {
      _snack(l10n.telegramMissingClientFields);
      return;
    }
    _snack(l10n.telegramConnecting);
    await WdFotosSettings.saveTelegramClientConfig(
      apiId: _apiId.text,
      apiHash: _apiHash.text,
      phone: _phone.text,
    );
    await TelegramClientService.instance.start();
    // Si TDLib ya estaba arrancado sin credenciales, reenvía el
    // teléfono para que pida el código.
    final state = TelegramClientService.instance.authState.value;
    if (state == 'waitPhone' && _phone.text.trim().isNotEmpty) {
      await TelegramClientService.instance.submitPhone(_phone.text);
    }
    if (mounted) setState(() {});
  }

  void _snack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(text)));
  }

  String _kindLabel(String kind) {
    switch (kind) {
      case 'channel':
        return l10n.telegramKindChannel;
      case 'group':
        return l10n.telegramKindGroup;
      case 'saved':
        return l10n.telegramSavedMessages;
      default:
        return l10n.telegramKindPrivate;
    }
  }

  /// Selector de destino: buscador primero y debajo grupos, canales
  /// y chats de la cuenta. Por defecto se cargan solo los 50 últimos
  /// utilizados (rápido); la opción «Ver todos» de debajo carga la
  /// lista completa (200, más lenta) sin perder el buscador, que
  /// filtra en ambos modos. Al tocar uno queda guardado como destino.
  Future<void> _chooseDestination() async {
    List<TelegramChatChoice> chats;
    try {
      chats = await TelegramClientService.instance.listChats(limit: 50);
    } catch (e) {
      _snack(telegramErrorText(e));
      return;
    }
    if (!mounted) return;
    final search = TextEditingController();
    var showingAll = false;
    var loadingAll = false;
    final chosen = await showModalBottomSheet<TelegramChatChoice>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final q = search.text.trim().toLowerCase();
          final filtered = chats
              .where((c) => q.isEmpty || c.title.toLowerCase().contains(q))
              .toList();
          return SafeArea(
            child: SizedBox(
              height: MediaQuery.of(ctx).size.height * 0.75,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                    child: TextField(
                      controller: search,
                      autofocus: true,
                      onChanged: (_) => setSheetState(() {}),
                      decoration: InputDecoration(
                        border: const OutlineInputBorder(),
                        prefixIcon: const Icon(Icons.search),
                        labelText: l10n.telegramSearchDestination,
                      ),
                    ),
                  ),
                  ListTile(
                    leading: const Icon(Icons.history_outlined),
                    title: Text(l10n.telegramRecentChats50),
                    trailing: showingAll
                        ? null
                        : const Icon(Icons.check),
                    onTap: loadingAll || !showingAll
                        ? null
                        : () async {
                            setSheetState(() => loadingAll = true);
                            try {
                              final recent = await TelegramClientService
                                  .instance
                                  .listChats(limit: 50);
                              chats = recent;
                              showingAll = false;
                            } catch (e) {
                              _snack(telegramErrorText(e));
                            }
                            if (ctx.mounted) {
                              setSheetState(() => loadingAll = false);
                            }
                          },
                  ),
                  ListTile(
                    leading: const Icon(Icons.list_alt_outlined),
                    title: Text(l10n.telegramShowAllChats),
                    subtitle: Text(l10n.telegramShowAllChatsDesc),
                    trailing: loadingAll
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                                strokeWidth: 2),
                          )
                        : showingAll
                            ? const Icon(Icons.check)
                            : null,
                    onTap: loadingAll || showingAll
                        ? null
                        : () async {
                            setSheetState(() => loadingAll = true);
                            try {
                              final all = await TelegramClientService
                                  .instance
                                  .listChats(limit: 200);
                              chats = all;
                              showingAll = true;
                            } catch (e) {
                              _snack(telegramErrorText(e));
                            }
                            if (ctx.mounted) {
                              setSheetState(() => loadingAll = false);
                            }
                          },
                  ),
                  const Divider(height: 1),
                  Expanded(
                    child: ListView.builder(
                      itemCount: filtered.length,
                      itemBuilder: (_, i) {
                        final c = filtered[i];
                        final selected = c.kind == 'saved'
                            ? WdFotosSettings.telegramTargetChatId.isEmpty
                            : WdFotosSettings.telegramTargetChatId ==
                                c.id.toString();
                        return ListTile(
                          leading: Icon(c.kind == 'channel'
                              ? Icons.campaign_outlined
                              : c.kind == 'group'
                                  ? Icons.group_outlined
                                  : c.kind == 'saved'
                                      ? Icons.bookmark_outline
                                      : Icons.person_outline),
                          title: Text(c.title,
                              maxLines: 1, overflow: TextOverflow.ellipsis),
                          subtitle: Text(_kindLabel(c.kind)),
                          trailing:
                              selected ? const Icon(Icons.check) : null,
                          onTap: () => Navigator.pop(ctx, c),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    search.dispose();
    if (chosen == null) return;
    if (chosen.kind == 'saved') {
      await WdFotosSettings.saveTelegramTarget('', '');
    } else {
      await WdFotosSettings.saveTelegramTarget(
          chosen.id.toString(), chosen.title);
    }
    _snack('${l10n.telegramDestination}: ${chosen.title}');
    if (mounted) setState(() {});
  }

  Future<void> _save({bool quiet = false}) async {
    await WdFotosSettings.saveTelegramConfig(
      token: _token.text,
      chatId: _chatId.text,
      topicId: _topicId.text,
      encryptByDefault: _encrypt,
      webDavUrl: _webDavUrl.text,
      webDavUser: _webDavUser.text,
      webDavPassword: _webDavPassword.text,
    );
    await TelegramDevice.setName(_deviceName.text);
    if (!quiet) _snack(l10n.telegramSaved);
    if (mounted) setState(() {});
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } catch (e) {
      _snack(telegramErrorText(e));
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _progress = '';
        });
      }
    }
  }

  Future<void> _upload({required bool onlyNew}) async {
    await _save();
    await _run(() async {
      final assets = List.of(assetModel.localAssets);
      final result = await TelegramService.uploadAssets(
        assets,
        onlyNew: onlyNew,
        onProgress: (done, total, failed) {
          if (mounted) {
            setState(() =>
                _progress = '${l10n.telegramUploading}: $done/$total');
          }
        },
      );
      _snack(
          '${l10n.telegramDone}: ${result.uploaded} / ${result.skipped} / ${result.failed}');
    });
  }

  Widget _field(TextEditingController controller, String label,
      {bool obscure = false, TextInputType? keyboard}) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: TextField(
        controller: controller,
        obscureText: obscure,
        keyboardType: keyboard,
        autocorrect: false,
        enableSuggestions: false,
        decoration: InputDecoration(
          border: const OutlineInputBorder(),
          labelText: label,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final configured = WdFotosSettings.telegramConfigured;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.telegram)),
      body: ListView(
        children: [
          ListTile(
            leading: const Icon(Icons.send_outlined),
            title: Text(l10n.telegram),
            subtitle: Text(l10n.telegramDesc),
          ),
          _field(_token, l10n.telegramBotToken, obscure: true),
          _field(_chatId, l10n.telegramChatId,
              keyboard: TextInputType.text),
          _field(_topicId, l10n.telegramTopicId,
              keyboard: TextInputType.number),
          const Divider(height: 32),
          ListTile(
            leading: const Icon(Icons.account_circle_outlined),
            title: Text(l10n.telegramClientTitle),
            subtitle: Text(l10n.telegramClientDesc),
          ),
          _field(_apiId, l10n.telegramApiId,
              keyboard: TextInputType.number),
          _field(_apiHash, l10n.telegramApiHash, obscure: true),
          _field(_phone, l10n.telegramPhone,
              keyboard: TextInputType.phone),
          Builder(builder: (context) {
            final client = TelegramClientService.instance;
            final state = client.authState.value;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ListTile(
                  leading: Icon(state == 'ready'
                      ? Icons.check_circle_outline
                      : Icons.info_outline),
                  title: Text(state == 'ready'
                      ? l10n.telegramSessionReady
                      : state == 'waitCode'
                          ? l10n.telegramWaitCode
                          : state == 'waitPassword'
                              ? l10n.telegramWaitPassword
                              : state == 'connecting' ||
                                      state == 'waitParameters' ||
                                      state == 'waitPhone'
                                  ? l10n.telegramConnecting
                                  : l10n.telegramSessionClosed),
                  subtitle: client.lastError.value.isEmpty
                      ? null
                      : Text(client.lastError.value),
                ),
                if (state == 'waitCode') ...[
                  _field(_code, l10n.telegramCode,
                      keyboard: TextInputType.number),
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: FilledButton.icon(
                      onPressed: _busy
                          ? null
                          : () => _run(() async {
                                await client.submitCode(_code.text);
                                _code.clear();
                              }),
                      icon: const Icon(Icons.pin_outlined),
                      label: Text(l10n.telegramSendCode),
                    ),
                  ),
                ],
                if (state == 'waitPassword') ...[
                  _field(_password2fa, l10n.telegramPassword2fa,
                      obscure: true),
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: FilledButton.icon(
                      onPressed: _busy
                          ? null
                          : () => _run(() async {
                                await client
                                    .submitPassword(_password2fa.text);
                                _password2fa.clear();
                              }),
                      icon: const Icon(Icons.password_outlined),
                      label: Text(l10n.telegramSendCode),
                    ),
                  ),
                ],
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      FilledButton.icon(
                        onPressed:
                            _busy ? null : () => _run(_connectClient),
                        icon: const Icon(Icons.login_outlined),
                        label: Text(l10n.telegramConnect),
                      ),
                      if (state == 'ready')
                        OutlinedButton.icon(
                          onPressed: _busy
                              ? null
                              : () => _run(() async {
                                    await client.logout();
                                  }),
                          icon: const Icon(Icons.logout_outlined),
                          label: Text(l10n.telegramLogout),
                        ),
                    ],
                  ),
                ),
                if (state == 'ready') ...[
                  ListTile(
                    leading: const Icon(Icons.folder_outlined),
                    title: Text(l10n.telegramDestination),
                    subtitle: Text(
                        WdFotosSettings.telegramTargetChatTitle.isEmpty
                            ? l10n.telegramSavedMessages
                            : WdFotosSettings.telegramTargetChatTitle),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: _busy ? null : () => _run(_chooseDestination),
                  ),
                ],
              ],
            );
          }),
          const Divider(height: 32),
          SwitchListTile(
            secondary: const Icon(Icons.lock_outlined),
            title: Text(l10n.telegramEncryptByDefault),
            subtitle: Text(_encrypt
                ? l10n.telegramEncryptDesc
                : l10n.telegramPlainWarning),
            value: _encrypt,
            onChanged: (v) => setState(() => _encrypt = v),
          ),
          ListTile(
            leading: const Icon(Icons.password_outlined),
            title: Text(l10n.encryptionPassword),
            subtitle: Text(settingModel.encryptionPassword.isEmpty
                ? l10n.telegramNeedPassword
                : '••••••••'),
          ),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.cloud_outlined),
            title: Text(l10n.telegramWebDavBackup),
          ),
          _field(_webDavUrl, l10n.telegramWebDavUrl,
              keyboard: TextInputType.url),
          _field(_webDavUser, l10n.username),
          _field(_webDavPassword, l10n.password, obscure: true),
          _field(_deviceName, l10n.telegramDeviceName),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                FilledButton.icon(
                  onPressed: _busy ? null : _save,
                  icon: const Icon(Icons.save_outlined),
                  label: Text(l10n.save),
                ),
                FilledButton.tonalIcon(
                  onPressed: _busy
                      ? null
                      : () => _run(() async {
                            await _save();
                            final bot =
                                await TelegramService.testConnection();
                            _snack(bot.isEmpty
                                ? l10n.telegramConnectionOk
                                : '${l10n.telegramConnectionOk}: @$bot');
                          }),
                  icon: const Icon(Icons.network_check_outlined),
                  label: Text(l10n.telegramTestConnection),
                ),
                if (configured) ...[
                  FilledButton.tonalIcon(
                    onPressed: _busy
                        ? null
                        : () async {
                            await WdFotosSettings.setDefault(
                                WdFotosSettings.telegramStorageId);
                            _snack(l10n.defaultStorage);
                            if (mounted) setState(() {});
                          },
                    icon: const Icon(Icons.star_outline),
                    label: Text(l10n.setAsDefault),
                  ),
                  FilledButton.tonalIcon(
                    onPressed: _busy
                        ? null
                        : () async {
                            await WdFotosSettings.setView(
                                WdFotosSettings.telegramStorageId);
                            _snack(l10n.viewStorage);
                            if (mounted) setState(() {});
                          },
                    icon: const Icon(Icons.visibility_outlined),
                    label: Text(l10n.viewStorage),
                  ),
                ],
              ],
            ),
          ),
          if (_busy || _progress.isNotEmpty)
            ListTile(
              leading: const CircularProgressIndicator(),
              title: Text(_progress.isEmpty
                  ? l10n.telegramUploading
                  : _progress),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                FilledButton.icon(
                  onPressed: _busy ? null : () => _upload(onlyNew: true),
                  icon: const Icon(Icons.cloud_upload_outlined),
                  label: Text(l10n.telegramUploadNew),
                ),
                FilledButton.tonalIcon(
                  onPressed: _busy ? null : () => _upload(onlyNew: false),
                  icon: const Icon(Icons.sync_outlined),
                  label: Text(l10n.telegramUploadAll),
                ),
                OutlinedButton.icon(
                  onPressed: _busy
                      ? null
                      : () => _run(() async {
                            await _save();
                            await TelegramService.refreshDb();
                            if (mounted) setState(() {});
                          }),
                  icon: const Icon(Icons.refresh_outlined),
                  label: Text(l10n.telegramRefreshHistory),
                ),
                OutlinedButton.icon(
                  onPressed: _busy
                      ? null
                      : () => _run(() async {
                            // Guarda antes para usar la URL tal como
                            // está escrita, aunque no se haya pulsado
                            // Guardar.
                            await _save(quiet: true);
                            if (_webDavUrl.text.trim().isEmpty) {
                              _snack(l10n.telegramWebDavNotConfigured);
                              return;
                            }
                            if (mounted) {
                              setState(() =>
                                  _progress = l10n.telegramPushWebDavIndex);
                            }
                            final ok =
                                await TelegramService.pushIndexToWebDav();
                            _snack(ok
                                ? l10n.telegramWebDavPushOk
                                : l10n.telegramWebDavPushFailed);
                            if (mounted) setState(() {});
                          }),
                  icon: const Icon(Icons.cloud_upload_outlined),
                  label: Text(l10n.telegramPushWebDavIndex),
                ),
              ],
            ),
          ),
          const Divider(height: 32),
          ListTile(
            leading: const Icon(Icons.history_outlined),
            title: Text(l10n.telegramHistory),
            subtitle: Text('${TelegramDb.instance.entries.length}'),
          ),
          const TelegramHistoryView(shrinkWrap: true),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}

/// Histórico del JSON (local + fusionado desde WebDAV). En la pestaña
/// Nube, cuando el almacenamiento de visionado es Telegram, esto es lo
/// que se muestra. Cada entrada muestra su miniatura local
/// (telegram_thumbs/, solo en este dispositivo, también si la subida
/// va cifrada); las entradas antiguas sin miniatura local caen a la
/// vista previa en claro por file_id o al icono con candado. Al tocar
/// una entrada se descarga el original de Telegram y se muestra
/// (imagen a pantalla completa o vídeo con reproductor).
class TelegramHistoryView extends StatefulWidget {
  const TelegramHistoryView({Key? key, this.shrinkWrap = false})
      : super(key: key);
  final bool shrinkWrap;

  @override
  State<TelegramHistoryView> createState() => _TelegramHistoryViewState();
}

class _TelegramHistoryViewState extends State<TelegramHistoryView> {
  final Map<String, String?> _previewUrls = {};
  final Map<String, Future<File?>> _thumbFiles = {};
  int? _previewCount;
  bool _regenerating = false;

  @override
  void initState() {
    super.initState();
    TelegramDb.instance.revision.addListener(_refresh);
    TelegramDb.lastError.addListener(_refresh);
    TelegramService.refreshDb(forceRebuild: true).then((_) {
      if (mounted) setState(() {});
      _updateDiag();
    });
    _updateDiag();
  }

  void _refresh() {
    if (mounted) setState(() {});
    _updateDiag();
  }

  Future<void> _updateDiag() async {
    final n = await TelegramDb.instance.countLocalPreviews();
    if (mounted && n != _previewCount) {
      setState(() => _previewCount = n);
    }
  }

  @override
  void dispose() {
    TelegramDb.instance.revision.removeListener(_refresh);
    TelegramDb.lastError.removeListener(_refresh);
    super.dispose();
  }

  Widget _thumbBox(Widget child) {
    return SizedBox(
      width: 72,
      height: 72,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: child,
      ),
    );
  }

  Widget _iconThumb(TelegramEntry e) {
    return _thumbBox(Container(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: Icon(e.encrypted
          ? Icons.lock_outline
          : e.isVideo
              ? Icons.movie_outlined
              : Icons.image_outlined),
    ));
  }

  /// Miniatura con insignias: candado si va cifrado y play si es vídeo.
  Widget _withBadges(TelegramEntry e, Widget thumb) {
    if (!e.encrypted && !e.isVideo) return thumb;
    return Stack(
      children: [
        thumb,
        if (e.isVideo)
          const Positioned.fill(
            child: Icon(Icons.play_circle_outline,
                color: Colors.white, size: 28),
          ),
        if (e.encrypted)
          const Positioned(
            right: 2,
            bottom: 2,
            child: Icon(Icons.lock, color: Colors.white, size: 14),
          ),
      ],
    );
  }

  Widget _networkPreview(TelegramEntry e) {
    if (e.encrypted || e.previewFileId == null) {
      return _iconThumb(e);
    }
    final fileId = e.previewFileId!;
    if (!_previewUrls.containsKey(fileId)) {
      _previewUrls[fileId] = null;
      TelegramService.fileDownloadUrl(fileId).then((url) {
        if (mounted) setState(() => _previewUrls[fileId] = url);
      });
    }
    final url = _previewUrls[fileId];
    if (url == null) return _iconThumb(e);
    return _withBadges(
      e,
      _thumbBox(Image.network(url,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => _iconThumb(e))),
    );
  }

  /// Preview de la entrada: primero la interna (por id); si falta
  /// en este dispositivo se regenera automáticamente al abrir la
  /// vista (copia local, preview de Telegram u original reducido)
  /// y queda guardada internamente. Antes, si el índice traía
  /// thumbFile pero el archivo no existía aquí, nunca se regeneraba
  /// y la fila quedaba con el icono para siempre.
  Widget _leading(TelegramEntry e) {
    // La clave incluye thumbFile y mensaje: si la entrada se
    // resube o su preview se regenera, no se sirve el futuro viejo
    // (antes un fallo quedaba cacheado toda la sesión).
    final cacheKey = '${e.key}|${e.thumbFile}|${e.chatId}|${e.originalMessageId}';
    final future = _thumbFiles.putIfAbsent(cacheKey, () async {
      final local = await TelegramDb.localThumbFile(e);
      if (local != null) return local;
      if (mounted && !_regenerating) {
        setState(() => _regenerating = true);
      }
      final regenerated = await TelegramService.ensureThumb(e);
      if (regenerated == null) {
        // Un fallo no queda cacheado: la próxima reconstrucción de
        // la vista lo reintenta (antes el futuro nulo quedaba en
        // _thumbFiles y la fila no se recuperaba en la sesión).
        _thumbFiles.remove(cacheKey);
      }
      if (mounted) {
        setState(() => _regenerating = false);
        _updateDiag();
      }
      return regenerated;
    });
    return FutureBuilder<File?>(
      future: future,
      builder: (context, snapshot) {
        final file = snapshot.data;
        if (file == null) {
          if (snapshot.connectionState != ConnectionState.done) {
            return _thumbBox(const Center(
              child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ));
          }
          return _networkPreview(e);
        }
        return _withBadges(
          e,
          _thumbBox(Image.file(file,
              key: ValueKey<String>('${file.path}|${e.thumbFile}'),
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => _iconThumb(e))),
        );
      },
    );
  }

  /// Diagnóstico visible: entradas en el índice y previews internas
  /// en este dispositivo, para saber qué pasa sin adivinar.
  Widget _diagHeader(int total) {
    final previews = _previewCount;
    final error = TelegramDb.lastError.value;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 8, 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.info_outline, size: 16),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '${l10n.telegramDiagEntries}: $total · '
                  '${l10n.telegramDiagPreviews}: ${previews ?? '…'}'
                  '${_regenerating ? ' · ${l10n.telegramDiagRegenerating}' : ''}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
              IconButton(
                icon: const Icon(Icons.refresh, size: 18),
                tooltip: l10n.telegramRebuildIndex,
                onPressed: () async {
                  _thumbFiles.clear();
                  await TelegramService.refreshDb(forceRebuild: true);
                  if (mounted) setState(() {});
                  _updateDiag();
                },
              ),
            ],
          ),
          if (error.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(left: 22, bottom: 4),
              child: Text(
                error,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.error),
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final entries = TelegramDb.instance.sorted;
    final Widget body;
    if (entries.isEmpty) {
      body = Padding(
        padding: const EdgeInsets.all(24),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.send_outlined, size: 48),
              const SizedBox(height: 12),
              Text(l10n.telegramNoHistory,
                  textAlign: TextAlign.center),
              const SizedBox(height: 8),
              Text(l10n.telegramNoHistoryHint,
                  textAlign: TextAlign.center),
            ],
          ),
        ),
      );
    } else {
      body = ListView.builder(
        shrinkWrap: widget.shrinkWrap,
        physics: widget.shrinkWrap
            ? const NeverScrollableScrollPhysics()
            : null,
        itemCount: entries.length,
        itemBuilder: (context, i) {
          final e = entries[i];
          final date =
              e.date.length >= 10 ? e.date.substring(0, 10) : e.date;
          return ListTile(
            leading: _leading(e),
            title: Text(e.name, overflow: TextOverflow.ellipsis),
            subtitle: Text(
              '$date · ${e.deviceName} · '
              '${e.encrypted ? l10n.telegramEncrypted : l10n.telegramPlain}'
              '${e.chatTitle != null && e.chatTitle!.isNotEmpty ? ' · ${e.chatTitle}' : ''}'
              '${e.topicId != null ? ' · topic ${e.topicId}' : ''}'
              '${e.originalMessageId != null ? ' · #${e.originalMessageId}' : ''}',
            ),
            trailing: Icon(e.encrypted
                ? Icons.lock_outline
                : Icons.lock_open_outlined),
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => TelegramEntryViewer(entry: e),
                ),
              );
            },
          );
        },
      );
    }
    if (widget.shrinkWrap) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [_diagHeader(entries.length), body],
      );
    }
    return Column(
      children: [
        _diagHeader(entries.length),
        Expanded(child: body),
      ],
    );
  }
}

/// Visor de una entrada del histórico: descarga el original de
/// Telegram (con progreso visible; si va cifrado se descifra entero
/// a temporal antes de mostrar/reproducir, sin streaming) y lo
/// muestra a pantalla completa: imagen con zoom o vídeo con
/// video_player/chewie (lib/video_route.dart espera un Asset de la
/// galería, no encaja con un File descargado).
class TelegramEntryViewer extends StatefulWidget {
  const TelegramEntryViewer({Key? key, required this.entry})
      : super(key: key);
  final TelegramEntry entry;

  @override
  State<TelegramEntryViewer> createState() => _TelegramEntryViewerState();
}

class _TelegramEntryViewerState extends State<TelegramEntryViewer> {
  File? _file;
  String? _error;
  int _received = 0;
  int _total = 0;
  VideoPlayerController? _videoController;
  ChewieController? _chewieController;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _chewieController?.dispose();
    _videoController?.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _file = null;
      _error = null;
      _received = 0;
      _total = widget.entry.size;
    });
    try {
      final file = await TelegramService.downloadEntryOriginal(
        widget.entry,
        onProgress: (received, total) {
          if (mounted) {
            setState(() {
              _received = received;
              if (total > 0) _total = total;
            });
          }
        },
      );
      if (!mounted) return;
      if (widget.entry.isVideo) {
        final controller = VideoPlayerController.file(file);
        await controller.initialize();
        if (!mounted) {
          await controller.dispose();
          return;
        }
        _videoController = controller;
        _chewieController = ChewieController(
          videoPlayerController: controller,
          autoPlay: true,
          looping: false,
          allowFullScreen: true,
          allowMuting: true,
          showControls: true,
        );
      }
      if (mounted) setState(() => _file = file);
    } catch (e) {
      if (mounted) {
        setState(() => _error = e is TelegramException
            ? telegramErrorText(e)
            : '${l10n.telegramDownloadUnavailable}: $e');
      }
    }
  }

  String _mb(int bytes) => (bytes / (1024 * 1024)).toStringAsFixed(1);

  @override
  Widget build(BuildContext context) {
    final e = widget.entry;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(e.name, overflow: TextOverflow.ellipsis),
        actions: [
          Icon(e.encrypted
              ? Icons.lock_outline
              : Icons.lock_open_outlined),
          const SizedBox(width: 16),
        ],
      ),
      body: Center(child: _body()),
    );
  }

  Widget _body() {
    final error = _error;
    if (error != null) {
      return Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.cloud_off_outlined,
                color: Colors.white, size: 48),
            const SizedBox(height: 16),
            Text(error,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white)),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _load,
              icon: const Icon(Icons.download_outlined),
              label: Text(l10n.download),
            ),
          ],
        ),
      );
    }
    final file = _file;
    if (file == null) {
      final double? fraction = _total > 0
          ? (_received / _total).clamp(0.0, 1.0).toDouble()
          : null;
      return Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(color: Colors.white),
            const SizedBox(height: 16),
            Text(
              _total > 0
                  ? '${l10n.telegramDownloading}: '
                      '${_mb(_received)} / ${_mb(_total)} MB'
                  : l10n.telegramDownloading,
              style: const TextStyle(color: Colors.white),
            ),
            const SizedBox(height: 12),
            LinearProgressIndicator(value: fraction),
          ],
        ),
      );
    }
    if (widget.entry.isVideo) {
      final chewie = _chewieController;
      if (chewie == null) {
        return const CircularProgressIndicator(color: Colors.white);
      }
      return Chewie(controller: chewie);
    }
    return InteractiveViewer(
      minScale: 0.5,
      maxScale: 5,
      child: Image.file(
        file,
        fit: BoxFit.contain,
        errorBuilder: (_, __, ___) => Padding(
          padding: const EdgeInsets.all(24),
          child: Text(l10n.telegramDownloadUnavailable,
              style: const TextStyle(color: Colors.white)),
        ),
      ),
    );
  }
}
