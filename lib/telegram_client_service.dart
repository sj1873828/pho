import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
// Con prefijo: el paquete exporta miles de clases TDLib (File, Error…)
// que chocan con dart:io y Flutter si se importan sin prefijo.
import 'package:handy_tdlib_next/handy_tdlib_next.dart' as td;
import 'package:path_provider/path_provider.dart';

import 'package:img_syncer/wdfotos_settings.dart';

/// Resultado de subir un documento con el cliente de cuenta.
class TelegramClientSent {
  const TelegramClientSent({this.messageId, this.fileId, this.fileUniqueId});
  final int? messageId;
  final String? fileId;
  final String? fileUniqueId;
}

/// Cliente de cuenta de Telegram con TDLib (libtdjson).
///
/// A diferencia de la Bot API (50 MB por archivo), aquí la app entra
/// como el propio usuario —teléfono y código, como cualquier cliente
/// de Telegram— y puede subir documentos de hasta 2 GB. La sesión
/// queda en la base de datos privada de TDLib dentro del directorio
/// de la app; api_id, api_hash y teléfono viven solo en SecureStore
/// (ver WdFotosSettings) y nunca en el repositorio.
///
/// Se habla JSON crudo (@type/@extra) para no depender de las clases
/// generadas del paquete. tdReceive bloquea, así que el bucle de
/// recepción corre en un isolate aparte y la interfaz no se congela.
///
/// Estados de autorización en [authState]:
/// closed | waitParameters | waitPhone | waitCode | waitPassword |
/// ready | loggingOut | error
class TelegramClientService {
  TelegramClientService._();

  static final TelegramClientService instance = TelegramClientService._();

  static const int maxClientFileBytes = 2 * 1024 * 1024 * 1024;

  final ValueNotifier<String> authState = ValueNotifier<String>('closed');
  final ValueNotifier<String> lastError = ValueNotifier<String>('');

  Isolate? _isolate;
  SendPort? _toIsolate;
  ReceivePort? _fromIsolate;
  bool _starting = false;
  int _extraCounter = 0;
  final Map<int, Completer<Map<String, dynamic>>> _pending =
      <int, Completer<Map<String, dynamic>>>{};
  final Map<int, Completer<Map<String, dynamic>>> _sendWaiters =
      <int, Completer<Map<String, dynamic>>>{};
  String _databaseDirectory = '';

  bool get isAuthorized => authState.value == 'ready';
  bool get isStarted => _isolate != null;

  /// Arranca TDLib si hay api_id/api_hash/teléfono guardados. Si la
  /// sesión ya estaba iniciada, TDLib pasa directo a `ready` sin
  /// pedir código otra vez.
  Future<void> start() async {
    if (_isolate != null || _starting) return;
    if (!WdFotosSettings.telegramClientConfigured) {
      authState.value = 'closed';
      lastError.value =
          'Faltan api_id, api_hash o teléfono: créalos en my.telegram.org y rellena los tres campos.';
      return;
    }
    _starting = true;
    authState.value = 'connecting';
    lastError.value = '';
    try {
      final support = await getApplicationSupportDirectory();
      _databaseDirectory = '${support.path}/tdlib';
      await Directory(_databaseDirectory).create(recursive: true);
      _fromIsolate = ReceivePort();
      _fromIsolate!.listen(_onIsolateMessage);
      _isolate = await Isolate.spawn(
        _tdlibIsolateMain,
        _fromIsolate!.sendPort,
        debugName: 'tdlib',
      );
      // Por si el primer updateAuthorizationState se perdió: se pide
      // el estado y se procesa igual que un update.
      Future<void>.delayed(const Duration(seconds: 2), () async {
        if (authState.value != 'connecting') return;
        try {
          final state = await _request(<String, dynamic>{
            '@type': 'getAuthorizationState',
          });
          _onAuthState(state['@type']?.toString() ?? '');
        } catch (e) {
          lastError.value = e.toString();
          authState.value = 'error';
        }
      });
    } catch (e) {
      lastError.value = e.toString();
      authState.value = 'error';
    } finally {
      _starting = false;
    }
  }

  /// Arranca y espera a que la sesión esté lista (p. ej. antes de
  /// subir). Devuelve false si falta iniciar sesión con código.
  Future<bool> ensureAuthorized(
      {Duration timeout = const Duration(seconds: 20)}) async {
    if (isAuthorized) return true;
    await start();
    final deadline = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(deadline)) {
      if (isAuthorized) return true;
      final s = authState.value;
      if (s == 'waitCode' || s == 'waitPassword' || s == 'error') {
        return false;
      }
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    return isAuthorized;
  }

  void _onIsolateMessage(dynamic message) {
    if (message is SendPort) {
      _toIsolate = message;
      return;
    }
    if (message is! String) return;
    Map<String, dynamic> obj;
    try {
      final decoded = jsonDecode(message);
      if (decoded is! Map) return;
      obj = Map<String, dynamic>.from(decoded);
    } catch (_) {
      return;
    }
    final extra = obj['@extra'];
    if (extra is int && _pending.containsKey(extra)) {
      _pending.remove(extra)!.complete(obj);
      return;
    }
    final type = obj['@type']?.toString() ?? '';
    if (type == 'wdFotosTdlibError') {
      lastError.value = 'Telegram: ${obj['message'] ?? 'error al arrancar'}';
      authState.value = 'error';
    } else if (type == 'updateAuthorizationState') {
      final state = obj['authorization_state'];
      if (state is Map) {
        _onAuthState(state['@type']?.toString() ?? '');
      }
    } else if (type == 'updateMessageSendSucceeded') {
      final oldId = obj['old_message_id'];
      final msg = obj['message'];
      if (oldId is int && msg is Map) {
        final waiter = _sendWaiters.remove(oldId);
        if (waiter != null && !waiter.isCompleted) {
          waiter.complete(Map<String, dynamic>.from(msg));
        }
      }
    } else if (type == 'updateMessageSendFailed') {
      final oldId = obj['old_message_id'];
      if (oldId is int) {
        final waiter = _sendWaiters.remove(oldId);
        if (waiter != null && !waiter.isCompleted) {
          waiter.completeError(
              Exception('Telegram: envío fallido ${obj['error'] ?? ''}'));
        }
      }
    }
  }

  void _onAuthState(String stateType) {
    switch (stateType) {
      case 'authorizationStateWaitTdlibParameters':
        authState.value = 'waitParameters';
        _sendParameters();
        break;
      case 'authorizationStateWaitPhoneNumber':
        authState.value = 'waitPhone';
        // Teléfono ya guardado: se envía solo y TDLib pedirá el código.
        submitPhone(WdFotosSettings.telegramPhone).then((_) {},
            onError: (Object e) {
          lastError.value = e.toString();
        });
        break;
      case 'authorizationStateWaitCode':
        authState.value = 'waitCode';
        break;
      case 'authorizationStateWaitPassword':
        authState.value = 'waitPassword';
        break;
      case 'authorizationStateReady':
        authState.value = 'ready';
        lastError.value = '';
        break;
      case 'authorizationStateLoggingOut':
        authState.value = 'loggingOut';
        break;
      case 'authorizationStateClosing':
      case 'authorizationStateClosed':
        authState.value = 'closed';
        break;
      default:
        break;
    }
  }

  Future<void> _sendParameters() async {
    final apiId = int.tryParse(WdFotosSettings.telegramApiId) ?? 0;
    try {
      await _request(<String, dynamic>{
        '@type': 'setTdlibParameters',
        'use_test_dc': false,
        'database_directory': _databaseDirectory,
        'files_directory': _databaseDirectory,
        // Clave de la base local de TDLib vacía: la sesión queda en el
        // directorio privado de la app (allowBackup=false), igual que
        // el resto de datos de wdFotos.
        'database_encryption_key': '',
        'use_file_database': true,
        'use_chat_info_database': true,
        'use_message_database': true,
        'use_secret_chats': false,
        'api_id': apiId,
        'api_hash': WdFotosSettings.telegramApiHash,
        'system_language_code': 'es',
        'device_model': 'Android',
        'system_version': '',
        'application_version': '1.0.3',
      });
    } catch (e) {
      lastError.value = e.toString();
      authState.value = 'error';
    }
  }

  Future<Map<String, dynamic>> _request(Map<String, dynamic> request) async {
    // Espera breve a que el isolate esté listo para recibir.
    var waited = 0;
    while (_toIsolate == null && waited < 50) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
      waited++;
    }
    final port = _toIsolate;
    if (port == null) {
      throw Exception('Telegram: cliente no arrancado');
    }
    final extra = ++_extraCounter;
    final completer = Completer<Map<String, dynamic>>();
    _pending[extra] = completer;
    final payload = Map<String, dynamic>.from(request);
    payload['@extra'] = extra;
    port.send(jsonEncode(payload));
    final response = await completer.future
        .timeout(const Duration(minutes: 2), onTimeout: () {
      _pending.remove(extra);
      throw Exception('Telegram: sin respuesta (${request['@type']})');
    });
    if (response['@type'] == 'error') {
      throw Exception(
          'Telegram: ${response['message'] ?? response['code'] ?? 'error'}');
    }
    return response;
  }

  Future<void> submitPhone(String phone) async {
    var number = phone.trim().replaceAll(RegExp(r'[\s-]'), '');
    // Nueve dígitos sin prefijo: se asume España (+34).
    if (RegExp(r'^[6789]\d{8}$').hasMatch(number)) {
      number = '+34$number';
    }
    await _request(<String, dynamic>{
      '@type': 'setAuthenticationPhoneNumber',
      'phone_number': number,
      'settings': <String, dynamic>{
        '@type': 'phoneNumberAuthenticationSettings',
        'allow_flash_call': false,
        'allow_missed_call': false,
        'is_current_phone_number': false,
        'allow_sms_retriever_api': false,
      },
    });
  }

  Future<void> submitCode(String code) async {
    await _request(<String, dynamic>{
      '@type': 'checkAuthenticationCode',
      'code': code.trim(),
    });
  }

  /// Contraseña de verificación en dos pasos, si la cuenta la tiene.
  Future<void> submitPassword(String password) async {
    await _request(<String, dynamic>{
      '@type': 'checkAuthenticationPassword',
      'password': password,
    });
  }

  Future<void> logout() async {
    if (!isStarted) return;
    await _request(<String, dynamic>{'@type': 'logOut'});
  }

  Future<int> _resolveChatId(int? chatId) async {
    if (chatId != null && chatId != 0) {
      // Carga el chat en TDLib; si no existe, el envío fallará con
      // el error de Telegram y se verá en la interfaz.
      try {
        await _request(<String, dynamic>{
          '@type': 'getChat',
          'chat_id': chatId,
        });
      } catch (_) {}
      return chatId;
    }
    // Sin chat configurado: Mensajes guardados (chat del propio usuario).
    final me = await _request(<String, dynamic>{'@type': 'getMe'});
    final userId = me['id'];
    if (userId is! int) {
      throw Exception('Telegram: no se pudo obtener el usuario');
    }
    final chat = await _request(<String, dynamic>{
      '@type': 'createPrivateChat',
      'user_id': userId,
      'force': false,
    });
    final id = chat['id'];
    if (id is! int) {
      throw Exception('Telegram: no se pudo abrir Mensajes guardados');
    }
    return id;
  }

  /// Sube [filePath] como documento (calidad original, hasta 2 GB) y
  /// espera a que Telegram confirme el envío.
  Future<TelegramClientSent> sendDocument({
    required String filePath,
    required String caption,
    int? chatId,
    int? topicId,
  }) async {
    if (!isAuthorized) {
      throw Exception('Telegram: sesión de cuenta no iniciada');
    }
    final file = File(filePath);
    final size = await file.length();
    if (size > maxClientFileBytes) {
      throw Exception('Telegram: archivo mayor de 2 GB');
    }
    final targetChat = await _resolveChatId(chatId);
    final request = <String, dynamic>{
      '@type': 'sendMessage',
      'chat_id': targetChat,
      'input_message_content': <String, dynamic>{
        '@type': 'inputMessageDocument',
        'document': <String, dynamic>{
          '@type': 'inputFileLocal',
          'path': filePath,
        },
        'caption': <String, dynamic>{
          '@type': 'formattedText',
          'text': caption,
          'entities': <dynamic>[],
        },
        'disable_content_type_detection': true,
      },
    };
    if (topicId != null) {
      request['message_thread_id'] = topicId;
    }
    final sent = await _request(request);
    final tempId = sent['id'];
    Map<String, dynamic> message = sent;
    if (tempId is int) {
      final waiter = Completer<Map<String, dynamic>>();
      _sendWaiters[tempId] = waiter;
      try {
        message = await waiter.future.timeout(const Duration(minutes: 60));
      } on TimeoutException {
        _sendWaiters.remove(tempId);
        throw Exception('Telegram: subida sin confirmar (60 min)');
      }
    }
    String? fileId;
    String? fileUniqueId;
    final content = message['content'];
    if (content is Map) {
      final doc = content['document'];
      if (doc is Map) {
        final remote = doc['document'];
        if (remote is Map) {
          final remoteFile = remote['remote'];
          if (remoteFile is Map) {
            fileId = remoteFile['id']?.toString();
            fileUniqueId = remoteFile['unique_id']?.toString();
          }
        }
      }
    }
    final messageId = message['id'];
    return TelegramClientSent(
      messageId: messageId is int ? messageId : null,
      fileId: fileId,
      fileUniqueId: fileUniqueId,
    );
  }
}

/// Isolate de recepción TDLib: tdReceive bloquea hasta su timeout, así
/// que vive fuera del isolate de la interfaz. Recibe peticiones JSON
/// por su SendPort y devuelve cada objeto JSON recibido tal cual.
void _tdlibIsolateMain(SendPort toMain) {
  final inbox = ReceivePort();
  toMain.send(inbox.sendPort);
  var clientId = 0;
  var ready = false;
  final queue = <String>[];
  inbox.listen((dynamic message) {
    if (message is String) {
      if (ready) {
        td.TdPlugin.instance.tdSend(clientId, message);
      } else {
        queue.add(message);
      }
    }
  });
  () async {
    try {
      await td.TdPlugin.initialize();
      clientId = td.TdPlugin.instance.tdCreateClientId();
      ready = true;
      for (final queued in queue) {
        td.TdPlugin.instance.tdSend(clientId, queued);
      }
      queue.clear();
      // Primera petición vacía para que TDLib empiece a emitir estados.
      td.TdPlugin.instance.tdSend(
          clientId, jsonEncode(<String, dynamic>{'@type': 'getOption', 'name': 'version'}));
      while (true) {
        final raw = td.TdPlugin.instance.tdReceive(1);
        if (raw != null && raw.isNotEmpty) {
          toMain.send(raw);
        }
        // tdReceive bloquea el hilo: sin ceder al bucle de eventos,
        // los mensajes del inbox (setTdlibParameters, teléfono…)
        // nunca se procesan y conectar no hace nada. Este await es
        // la corrección del fallo de la 1.0.2.
        await Future<void>.delayed(Duration.zero);
      }
    } catch (e) {
      toMain.send(jsonEncode(<String, dynamic>{
        '@type': 'wdFotosTdlibError',
        'message': e.toString(),
      }));
    }
  }();
}
