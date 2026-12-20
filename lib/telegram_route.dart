import 'package:flutter/material.dart';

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
  /// y chats de la cuenta. Al tocar uno queda guardado como destino.
  Future<void> _chooseDestination() async {
    List<TelegramChatChoice> chats;
    try {
      chats = await TelegramClientService.instance.listChats();
    } catch (e) {
      _snack(telegramErrorText(e));
      return;
    }
    if (!mounted) return;
    final search = TextEditingController();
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

  Future<void> _save() async {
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
    _snack(l10n.telegramSaved);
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
/// que se muestra. Las vistas previas en claro se cargan con su
/// file_id; las cifradas muestran candado (no hay miniatura en claro).
class TelegramHistoryView extends StatefulWidget {
  const TelegramHistoryView({Key? key, this.shrinkWrap = false})
      : super(key: key);
  final bool shrinkWrap;

  @override
  State<TelegramHistoryView> createState() => _TelegramHistoryViewState();
}

class _TelegramHistoryViewState extends State<TelegramHistoryView> {
  final Map<String, String?> _previewUrls = {};

  @override
  void initState() {
    super.initState();
    TelegramDb.instance.revision.addListener(_refresh);
    TelegramService.refreshDb().then((_) {
      if (mounted) setState(() {});
    });
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    TelegramDb.instance.revision.removeListener(_refresh);
    super.dispose();
  }

  Widget _leading(TelegramEntry e) {
    if (e.encrypted || e.previewFileId == null) {
      return CircleAvatar(
        child: Icon(e.encrypted
            ? Icons.lock_outline
            : Icons.image_outlined),
      );
    }
    final fileId = e.previewFileId!;
    if (!_previewUrls.containsKey(fileId)) {
      _previewUrls[fileId] = null;
      TelegramService.fileDownloadUrl(fileId).then((url) {
        if (mounted) setState(() => _previewUrls[fileId] = url);
      });
    }
    final url = _previewUrls[fileId];
    if (url == null) {
      return const CircleAvatar(child: Icon(Icons.image_outlined));
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: Image.network(url,
          width: 48, height: 48, fit: BoxFit.cover,
          errorBuilder: (_, __, ___) =>
              const CircleAvatar(child: Icon(Icons.broken_image_outlined))),
    );
  }

  @override
  Widget build(BuildContext context) {
    final entries = TelegramDb.instance.sorted;
    if (entries.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(24),
        child: Center(child: Text(l10n.telegramNoHistory)),
      );
    }
    return ListView.builder(
      shrinkWrap: widget.shrinkWrap,
      physics: widget.shrinkWrap
          ? const NeverScrollableScrollPhysics()
          : null,
      itemCount: entries.length,
      itemBuilder: (context, i) {
        final e = entries[i];
        final date = e.date.length >= 10 ? e.date.substring(0, 10) : e.date;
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
        );
      },
    );
  }
}
