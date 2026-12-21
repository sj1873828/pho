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
  const TelegramClientSent(
      {this.messageId, this.chatId, this.fileId, this.fileUniqueId});
  final int? messageId;
  /// Chat REAL al que llegó el mensaje (puede diferir del destino
  /// pedido si TDLib cayó a Mensajes guardados): es el que debe
  /// guardar el índice junto al message_id.
  final int? chatId;
  final String? fileId;
  final String? fileUniqueId;
}

/// Un destino posible de subida: grupo, canal o chat.
class TelegramChatChoice {
  const TelegramChatChoice({
    required this.id,
    required this.title,
    required this.kind,
    this.isForum = false,
  });
  final int id;
  final String title;
  /// saved | group | channel | private
  final String kind;
  final bool isForum;
}

/// Un mensaje con documento/foto del historial de un chat, tal como
/// lo devuelve getChatHistory. Sirve para reconstruir el índice de
/// wdFotos desde el propio Telegram si el JSON local está vacío o
/// roto: el historial del chat destino es la fuente de verdad de
/// respaldo y la vista Nube → Telegram se autorrepara desde ahí.
class TelegramHistoryMessage {
  const TelegramHistoryMessage({
    required this.chatId,
    required this.messageId,
    required this.date,
    required this.isOutgoing,
    required this.fileName,
    required this.fileSize,
    required this.mimeType,
    required this.isPhoto,
  });
  final int chatId;
  final int messageId;

  /// Fecha del mensaje (segundos Unix, como la da TDLib).
  final int date;
  final bool isOutgoing;

  /// Nombre del documento en Telegram (en wdFotos, opaco `.bin`).
  final String fileName;
  final int fileSize;
  final String mimeType;

  /// true si el contenido es una foto (preview en claro vía bot),
  /// false si es un documento (original o preview cifrada).
  final bool isPhoto;
}

class _ResolvedChat {
  const _ResolvedChat(this.id, this.isForum);
  final int id;
  final bool isForum;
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
  // Resultados de envío que llegaron antes de registrar la espera
  // (archivo pequeño confirmado al instante): sin este colchón la
  // espera nunca se completaba y la subida quedaba colgada.
  final Map<int, Map<String, dynamic>> _earlySendResults =
      <int, Map<String, dynamic>>{};
  final Map<int, String> _earlySendErrors = <int, String>{};
  // Descargas en curso por file_id de TDLib: progreso y fin
  // (updateFile), con sondeo getFile de respaldo en downloadMessageFile.
  final Map<int, void Function(int received, int total)> _downloadProgress =
      <int, void Function(int received, int total)>{};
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
        } else {
          if (_earlySendResults.length > 64) _earlySendResults.clear();
          _earlySendResults[oldId] = Map<String, dynamic>.from(msg);
        }
      }
    } else if (type == 'updateFile') {
      final file = obj['file'];
      if (file is Map) {
        final id = file['id'];
        final callback = id is int ? _downloadProgress[id] : null;
        if (callback != null) {
          final local = file['local'];
          final received =
              local is Map && local['downloaded_size'] is int
                  ? local['downloaded_size'] as int
                  : 0;
          var total = file['expected_size'] is int
              ? file['expected_size'] as int
              : 0;
          if (total <= 0 && file['size'] is int) {
            total = file['size'] as int;
          }
          callback(received, total);
        }
      }
    } else if (type == 'updateMessageSendFailed') {
      final oldId = obj['old_message_id'];
      if (oldId is int) {
        final waiter = _sendWaiters.remove(oldId);
        if (waiter != null && !waiter.isCompleted) {
          waiter.completeError(
              Exception('Telegram: envío fallido ${obj['error'] ?? ''}'));
        } else {
          if (_earlySendErrors.length > 64) _earlySendErrors.clear();
          _earlySendErrors[oldId] = '${obj['error'] ?? ''}';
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
        'application_version': '1.0.9',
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

  Future<_ResolvedChat> _savedMessages() async {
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
    return _ResolvedChat(id, false);
  }

  Future<_ResolvedChat> _resolveChatId(int? chatId) async {
    if (chatId != null && chatId != 0) {
      try {
        final chat = await _request(<String, dynamic>{
          '@type': 'getChat',
          'chat_id': chatId,
        });
        return _ResolvedChat(chatId, chat['is_forum'] == true);
      } catch (e) {
        // El destino elegido ya no existe: aviso visible, se limpia
        // la elección y se sube a Mensajes guardados.
        lastError.value =
            'El destino elegido ya no existe en Telegram; se sube a Mensajes guardados. ($e)';
        await WdFotosSettings.saveTelegramTarget('', '');
      }
    }
    return _savedMessages();
  }

  /// Grupos, canales y chats disponibles para elegir destino, con
  /// Mensajes guardados el primero. Carga la lista principal de
  /// chats de TDLib hasta [limit] (50 = últimos usados, rápido;
  /// 200 = lista completa, más lento porque se resuelve el título
  /// de cada chat) y resuelve título y tipo de cada uno.
  Future<List<TelegramChatChoice>> listChats({int limit = 200}) async {
    final effectiveLimit = limit < 1 ? 1 : (limit > 500 ? 500 : limit);
    if (!isAuthorized) {
      throw Exception('Telegram: sesión de cuenta no iniciada');
    }
    final choices = <TelegramChatChoice>[];
    final saved = await _savedMessages();
    choices.add(TelegramChatChoice(
        id: saved.id, title: 'Mensajes guardados', kind: 'saved'));
    try {
      await _request(<String, dynamic>{
        '@type': 'loadChats',
        'chat_list': <String, dynamic>{'@type': 'chatListMain'},
        'limit': effectiveLimit,
      });
    } catch (_) {
      // 404 = ya están todos cargados; se sigue con getChats.
    }
    final result = await _request(<String, dynamic>{
      '@type': 'getChats',
      'chat_list': <String, dynamic>{'@type': 'chatListMain'},
      'limit': effectiveLimit,
    });
    final ids = result['chat_ids'];
    if (ids is List) {
      for (final raw in ids) {
        final id = raw is int ? raw : int.tryParse(raw.toString());
        if (id == null || id == saved.id) continue;
        try {
          final chat = await _request(<String, dynamic>{
            '@type': 'getChat',
            'chat_id': id,
          });
          final title = (chat['title'] ?? '').toString().trim();
          if (title.isEmpty) continue;
          var kind = 'private';
          final type = chat['type'];
          if (type is Map) {
            final t = type['@type']?.toString() ?? '';
            if (t == 'chatTypeBasicGroup') {
              kind = 'group';
            } else if (t == 'chatTypeSupergroup') {
              kind = type['is_channel'] == true ? 'channel' : 'group';
            } else if (t == 'chatTypeSecret') {
              continue;
            }
          }
          choices.add(TelegramChatChoice(
            id: id,
            title: title,
            kind: kind,
            isForum: chat['is_forum'] == true,
          ));
        } catch (_) {}
      }
    }
    return choices;
  }

  /// Directorio privado con la sesión TDLib (para la copia completa).
  Future<String> databaseDirectory() async {
    if (_databaseDirectory.isNotEmpty) return _databaseDirectory;
    final support = await getApplicationSupportDirectory();
    return '${support.path}/tdlib';
  }

  /// Cierra TDLib limpiamente y mata el isolate, para poder copiar o
  /// sustituir el directorio de sesión sin archivos abiertos. Con
  /// [start] se vuelve a abrir (la sesión sigue iniciada si la base
  /// de datos es la misma).
  Future<void> closeClient() async {
    if (_isolate == null) return;
    try {
      await _request(<String, dynamic>{'@type': 'close'})
          .timeout(const Duration(seconds: 10));
    } catch (_) {}
    final deadline = DateTime.now().add(const Duration(seconds: 10));
    while (authState.value != 'closed' &&
        DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    _isolate?.kill(priority: Isolate.immediate);
    _isolate = null;
    _toIsolate = null;
    _fromIsolate?.close();
    _fromIsolate = null;
    _pending.clear();
    _sendWaiters.clear();
    _downloadProgress.clear();
    authState.value = 'closed';
  }

  /// Sube [filePath] como documento (calidad original, hasta 2 GB) y
  /// espera a que Telegram confirme el envío. Sin [caption] (o con
  /// caption vacío) no se manda ningún texto: el campo se omite.
  Future<TelegramClientSent> sendDocument({
    required String filePath,
    String caption = '',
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
    final target = await _resolveChatId(chatId);
    final request = <String, dynamic>{
      '@type': 'sendMessage',
      'chat_id': target.id,
      'input_message_content': <String, dynamic>{
        '@type': 'inputMessageDocument',
        'document': <String, dynamic>{
          '@type': 'inputFileLocal',
          'path': filePath,
        },
        // Caption vacío = sin caption: no se incluye el campo.
        if (caption.isNotEmpty)
          'caption': <String, dynamic>{
            '@type': 'formattedText',
            'text': caption,
            'entities': <dynamic>[],
          },
        'disable_content_type_detection': true,
      },
    };
    // El tema/hilo solo tiene sentido en grupos con temas (foro).
    if (topicId != null && target.isForum) {
      request['message_thread_id'] = topicId;
    }
    final sent = await _request(request);
    final tempId = sent['id'];
    Map<String, dynamic> message = sent;
    if (tempId is int) {
      // El id de sendMessage es temporal: el definitivo llega en
      // updateMessageSendSucceeded (old_message_id -> message.id) y
      // es ESE el que se guarda en el índice, nunca el temporal.
      final early = _earlySendResults.remove(tempId);
      final earlyError = _earlySendErrors.remove(tempId);
      if (early != null) {
        message = early;
      } else if (earlyError != null) {
        throw Exception('Telegram: envío fallido $earlyError');
      } else {
        final waiter = Completer<Map<String, dynamic>>();
        _sendWaiters[tempId] = waiter;
        try {
          message = await waiter.future.timeout(const Duration(minutes: 60));
        } on TimeoutException {
          _sendWaiters.remove(tempId);
          throw Exception('Telegram: subida sin confirmar (60 min)');
        }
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
    final sentChatId = message['chat_id'];
    return TelegramClientSent(
      messageId: messageId is int ? messageId : null,
      chatId: sentChatId is int ? sentChatId : target.id,
      fileId: fileId,
      fileUniqueId: fileUniqueId,
    );
  }

  /// Chat efectivo para leer/borrar un mensaje ya subido: el guardado
  /// en la entrada, o Mensajes guardados si la entrada no trae chat
  /// (subida a guardados). A diferencia de _resolveChatId no limpia
  /// el destino elegido ni cae a guardados si el chat ya no existe:
  /// para un mensaje concreto eso daría un falso «no está».
  Future<int> _chatIdForMessage(int? chatId) async {
    if (chatId != null && chatId != 0) {
      try {
        await _request(<String, dynamic>{
          '@type': 'getChat',
          'chat_id': chatId,
        });
      } catch (_) {
        // Se intenta igualmente getMessage/deleteMessages: TDLib
        // puede conocer el mensaje aunque getChat falle.
      }
      return chatId;
    }
    return (await _savedMessages()).id;
  }

  /// Extrae el objeto file de TDLib del contenido de un mensaje
  /// (documento, foto —tamaño mayor—, vídeo, animación, audio…).
  static Map<String, dynamic>? _fileFromContent(dynamic content) {
    if (content is! Map) return null;
    Map<String, dynamic>? asFile(dynamic v) =>
        v is Map && v['@type'] == 'file' && v['id'] is int
            ? Map<String, dynamic>.from(v)
            : null;
    final doc = content['document'];
    if (doc is Map) {
      final f = asFile(doc['document']);
      if (f != null) return f;
    }
    final photo = content['photo'];
    if (photo is Map) {
      final sizes = photo['sizes'];
      if (sizes is List && sizes.isNotEmpty) {
        final last = sizes.last;
        if (last is Map) {
          final f = asFile(last['photo']);
          if (f != null) return f;
        }
      }
    }
    for (final key in ['video', 'animation', 'audio', 'voice_note',
        'video_note', 'sticker']) {
      final holder = content[key];
      if (holder is Map) {
        final f = asFile(holder[key]);
        if (f != null) return f;
      }
    }
    return null;
  }

  /// Descarga el archivo del mensaje [messageId] del chat [chatId]
  /// (null = Mensajes guardados) con la cuenta cliente y devuelve la
  /// ruta local de TDLib ya completa. Progreso por updateFile y
  /// sondeo getFile de respaldo (por si un update se pierde).
  /// No hay streaming: el archivo baja entero antes de devolver.
  Future<String> downloadMessageFile({
    int? chatId,
    required int messageId,
    void Function(int received, int total)? onProgress,
  }) async {
    if (!isAuthorized) {
      throw Exception('Telegram: sesión de cuenta no iniciada');
    }
    final effectiveChatId = await _chatIdForMessage(chatId);
    final message = await _request(<String, dynamic>{
      '@type': 'getMessage',
      'chat_id': effectiveChatId,
      'message_id': messageId,
    });
    final file = _fileFromContent(message['content']);
    if (file == null) {
      throw Exception('Telegram: el mensaje no contiene un archivo');
    }
    final fileId = file['id'] as int;
    var total = file['expected_size'] is int ? file['expected_size'] as int : 0;
    if (total <= 0 && file['size'] is int) total = file['size'] as int;

    String? completedPath(Map<String, dynamic> f) {
      final local = f['local'];
      if (local is Map &&
          local['is_downloading_completed'] == true &&
          (local['path'] ?? '').toString().isNotEmpty) {
        return local['path'].toString();
      }
      return null;
    }

    final already = completedPath(file);
    if (already != null) {
      onProgress?.call(total, total);
      return already;
    }
    if (onProgress != null) {
      _downloadProgress[fileId] = onProgress;
    }
    try {
      final started = await _request(<String, dynamic>{
        '@type': 'downloadFile',
        'file_id': fileId,
        'priority': 32,
        'offset': 0,
        'limit': 0,
        'synchronous': false,
      });
      final doneNow = completedPath(started);
      if (doneNow != null) return doneNow;
      final deadline = DateTime.now().add(const Duration(minutes: 60));
      while (DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(seconds: 1));
        final current = await _request(<String, dynamic>{
          '@type': 'getFile',
          'file_id': fileId,
        });
        final local = current['local'];
        if (local is Map) {
          final received = local['downloaded_size'] is int
              ? local['downloaded_size'] as int
              : 0;
          var expected = current['expected_size'] is int
              ? current['expected_size'] as int
              : total;
          if (expected <= 0 && current['size'] is int) {
            expected = current['size'] as int;
          }
          onProgress?.call(received, expected);
          if (local['is_downloading_completed'] != true &&
              local['is_downloading_active'] != true) {
            if (local['can_be_downloaded'] != true) {
              throw Exception('Telegram: la descarga se interrumpió');
            }
            // Pausada (p. ej. cambio de red): se reanuda.
            await _request(<String, dynamic>{
              '@type': 'downloadFile',
              'file_id': fileId,
              'priority': 32,
              'offset': 0,
              'limit': 0,
              'synchronous': false,
            });
          }
        }
        final path = completedPath(current);
        if (path != null) return path;
      }
      throw Exception('Telegram: descarga sin completar (60 min)');
    } finally {
      _downloadProgress.remove(fileId);
    }
  }

  /// Id del chat de Mensajes guardados de la cuenta.
  Future<int> savedMessagesChatId() async {
    if (!isAuthorized) {
      throw Exception('Telegram: sesión de cuenta no iniciada');
    }
    return (await _savedMessages()).id;
  }

  /// Historial de documentos/fotos de un chat (getChatHistory),
  /// de más reciente a más antiguo. [fromMessageId] 0 = desde el
  /// último; para paginar hacia atrás se pasa el id más antiguo ya
  /// visto. Solo mensajes con documento o foto: el resto del chat
  /// (texto, etc.) no entra en el índice de wdFotos.
  Future<List<TelegramHistoryMessage>> getChatHistoryDocuments({
    required int chatId,
    int fromMessageId = 0,
    int limit = 100,
  }) async {
    if (!isAuthorized) {
      throw Exception('Telegram: sesión de cuenta no iniciada');
    }
    final result = await _request(<String, dynamic>{
      '@type': 'getChatHistory',
      'chat_id': chatId,
      'from_message_id': fromMessageId,
      'offset': 0,
      'limit': limit,
      'only_local': false,
    });
    final messages = result['messages'];
    final out = <TelegramHistoryMessage>[];
    if (messages is! List) return out;
    for (final raw in messages) {
      if (raw is! Map) continue;
      final msg = Map<String, dynamic>.from(raw);
      final id = msg['id'];
      if (id is! int || id == 0) continue;
      final content = msg['content'];
      if (content is! Map) continue;
      final type = content['@type']?.toString() ?? '';
      String fileName = '';
      var fileSize = 0;
      var mimeType = '';
      var isPhoto = false;
      if (type == 'messageDocument') {
        final doc = content['document'];
        if (doc is Map) {
          fileName = (doc['file_name'] ?? '').toString();
          mimeType = (doc['mime_type'] ?? '').toString();
          final file = doc['document'];
          if (file is Map) {
            fileSize = file['size'] is int
                ? file['size'] as int
                : (file['expected_size'] is int
                    ? file['expected_size'] as int
                    : 0);
          }
        }
      } else if (type == 'messagePhoto') {
        isPhoto = true;
        mimeType = 'image/jpeg';
        final file = _fileFromContent(content);
        if (file != null) {
          fileSize = file['size'] is int
              ? file['size'] as int
              : (file['expected_size'] is int
                  ? file['expected_size'] as int
                  : 0);
        }
      } else {
        continue;
      }
      out.add(TelegramHistoryMessage(
        chatId: msg['chat_id'] is int ? msg['chat_id'] as int : chatId,
        messageId: id,
        date: msg['date'] is int ? msg['date'] as int : 0,
        isOutgoing: msg['is_outgoing'] == true,
        fileName: fileName,
        fileSize: fileSize,
        mimeType: mimeType,
        isPhoto: isPhoto,
      ));
    }
    return out;
  }

  /// Borra mensajes del chat [chatId] (null = Mensajes guardados)
  /// para todos (revoke). Lanza si TDLib lo rechaza (p. ej. canal
  /// sin permiso de borrado).
  Future<void> deleteMessages({
    int? chatId,
    required List<int> messageIds,
  }) async {
    if (!isAuthorized) {
      throw Exception('Telegram: sesión de cuenta no iniciada');
    }
    final ids = messageIds.where((id) => id != 0).toList();
    if (ids.isEmpty) return;
    final effectiveChatId = await _chatIdForMessage(chatId);
    await _request(<String, dynamic>{
      '@type': 'deleteMessages',
      'chat_id': effectiveChatId,
      'message_ids': ids,
      'revoke': true,
    });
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
