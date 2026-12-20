import 'package:flutter/material.dart';
import 'package:img_syncer/design_tokens.dart';
import 'package:img_syncer/event_bus.dart';
import 'package:img_syncer/storageform/smbform.dart';
import 'package:img_syncer/storageform/webdavform.dart';
import 'package:img_syncer/storageform/nfsform.dart';
import 'package:img_syncer/state_model.dart';
import 'package:img_syncer/global.dart';
import 'package:img_syncer/telegram_route.dart';
import 'package:img_syncer/wdfotos_settings.dart';
import 'package:provider/provider.dart';

Drive getDrive(String drive) {
  return driveName.entries
      .firstWhere((element) => element.value == drive,
          orElse: () => const MapEntry(Drive.smb, "SMB"))
      .key;
}

/// Lista de almacenamientos (varias nubes). La predeterminada (★) recibe las
/// subidas de la sincronización; la de visionado es la que muestra Nube.
class SettingStorageRoute extends StatelessWidget {
  const SettingStorageRoute({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(l10n.storageSetting)),
      body: const SettingStorageRouteBody(),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => Navigator.push(
          context,
          MaterialPageRoute(
              builder: (context) => const EditStorageRoute()),
        ),
        icon: const Icon(Icons.add),
        label: Text(l10n.addStorage),
      ),
    );
  }
}

class SettingStorageRouteBody extends StatelessWidget {
  const SettingStorageRouteBody({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Consumer<SettingModel>(
      builder: (context, model, child) {
        final storages = WdFotosSettings.storages;
        if (storages.isEmpty) {
          return Center(child: Text(l10n.setRemoteStroage));
        }
        return ListView(
          children: [
            for (final s in storages)
              ListTile(
                leading: Icon(
                  s.isTelegram
                      ? Icons.send_outlined
                      : s.id == WdFotosSettings.defaultStorageId
                          ? Icons.star
                          : Icons.cloud_outlined,
                ),
                title: Text(s.name),
                subtitle: Text(
                  '${s.drive} · ${s.summary}'
                  '${s.id == WdFotosSettings.defaultStorageId ? ' · ${l10n.defaultStorage}' : ''}'
                  '${s.id == WdFotosSettings.viewStorageId ? ' · ${l10n.viewStorage}' : ''}',
                ),
                trailing: PopupMenuButton<String>(
                  onSelected: (action) async {
                    if (action == 'default') {
                      await WdFotosSettings.setDefault(s.id);
                    } else if (action == 'view') {
                      await WdFotosSettings.setView(s.id);
                      await WdFotosSettings.applyView();
                      eventBus.fire(RemoteRefreshEvent(refreshUnSync: false));
                    } else if (action == 'edit') {
                      if (context.mounted) {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                              builder: (context) => s.isTelegram
                                  ? const TelegramRoute()
                                  : EditStorageRoute(existing: s)),
                        );
                      }
                    } else if (action == 'delete') {
                      await WdFotosSettings.deleteStorage(s.id);
                    }
                  },
                  itemBuilder: (context) => [
                    PopupMenuItem(
                        value: 'default', child: Text(l10n.setAsDefault)),
                    PopupMenuItem(
                        value: 'view', child: Text(l10n.viewStorage)),
                    PopupMenuItem(
                        value: 'edit', child: Text(l10n.editStorage)),
                    PopupMenuItem(
                        value: 'delete', child: Text(l10n.deleteStorage)),
                  ],
                ),
                onTap: () async {
                  await WdFotosSettings.setView(s.id);
                  await WdFotosSettings.applyView();
                  eventBus.fire(RemoteRefreshEvent(refreshUnSync: false));
                  if (s.isTelegram && context.mounted) {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (context) => const TelegramRoute()),
                    );
                  }
                },
              ),
          ],
        );
      },
    );
  }
}

/// Crear/editar un almacenamiento: nombre, tipo y formulario del tipo.
class EditStorageRoute extends StatefulWidget {
  const EditStorageRoute({Key? key, this.existing}) : super(key: key);
  final CloudStorageConfig? existing;

  @override
  State<EditStorageRoute> createState() => _EditStorageRouteState();
}

class _EditStorageRouteState extends State<EditStorageRoute> {
  late Drive currentDrive;
  late final TextEditingController nameController;

  @override
  void initState() {
    super.initState();
    currentDrive = getDrive(widget.existing?.drive ?? 'WebDAV');
    nameController =
        TextEditingController(text: widget.existing?.name ?? '');
  }

  Future<void> _onSaved(Map<String, String> fields) async {
    final name = nameController.text.trim().isEmpty
        ? driveName[currentDrive]!
        : nameController.text.trim();
    final config = CloudStorageConfig(
      id: widget.existing?.id ??
          DateTime.now().millisecondsSinceEpoch.toString(),
      name: name,
      drive: driveName[currentDrive]!,
      fields: fields,
    );
    await WdFotosSettings.saveStorage(config,
        makeDefault: WdFotosSettings.storages.isEmpty);
    settingModel.setRemoteStorageSetted(true);
    assetModel.remoteLastError = null;
    if (WdFotosSettings.viewStorageId == config.id) {
      await WdFotosSettings.applyStorage(config, force: true);
      eventBus.fire(RemoteRefreshEvent(refreshUnSync: true));
    }
  }

  @override
  Widget build(BuildContext context) {
    final initial = (widget.existing != null &&
            getDrive(widget.existing!.drive) == currentDrive)
        ? widget.existing!.fields
        : null;
    late Widget form;
    switch (currentDrive) {
      case Drive.smb:
        form = SMBForm(initialFields: initial, onSavedFields: _onSaved);
        break;
      case Drive.webDav:
        form = WebDavForm(initialFields: initial, onSavedFields: _onSaved);
        break;
      case Drive.nfs:
        form = NFSForm(initialFields: initial, onSavedFields: _onSaved);
        break;
      case Drive.telegram:
        // Telegram se configura en su propia pantalla (token y Chat ID
        // van al almacén seguro, no a este formulario).
        form = Padding(
          padding: const EdgeInsets.all(16),
          child: FilledButton.icon(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                  builder: (context) => const TelegramRoute()),
            ),
            icon: const Icon(Icons.send_outlined),
            label: Text(l10n.telegram),
          ),
        );
        break;
    }
    return Scaffold(
      appBar: AppBar(
          title: Text(widget.existing == null
              ? l10n.addStorage
              : l10n.editStorage)),
      body: SingleChildScrollView(
        child: Column(
          children: [
            Container(
              padding: EdgeInsets.symmetric(
                  horizontal: AppSpacing.paddingLarge,
                  vertical: AppSpacing.paddingSmall),
              child: TextField(
                controller: nameController,
                decoration: InputDecoration(
                  border: const OutlineInputBorder(),
                  labelText: l10n.storageName,
                ),
              ),
            ),
            Container(
              padding: EdgeInsets.symmetric(
                  horizontal: AppSpacing.paddingLarge,
                  vertical: AppSpacing.paddingSmall),
              child: TextField(
                readOnly: true,
                controller:
                    TextEditingController(text: driveName[currentDrive]),
                decoration: InputDecoration(
                    labelText: l10n.remoteStorageType,
                    suffixIcon: PopupMenuButton<String>(
                      icon: const Icon(Icons.arrow_drop_down),
                      itemBuilder: (BuildContext context) {
                        return driveName.values
                            .map((String value) => PopupMenuItem<String>(
                                  value: value,
                                  child: Text(value),
                                ))
                            .toList();
                      },
                      onSelected: (String value) => setState(() {
                        currentDrive = getDrive(value);
                      }),
                    )),
              ),
            ),
            const Divider(height: 15),
            form,
          ],
        ),
      ),
    );
  }
}
