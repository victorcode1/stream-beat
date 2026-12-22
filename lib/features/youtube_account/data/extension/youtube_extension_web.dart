import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

const _page = 'streambeat-web';
const _extension = 'streambeat-extension';
const _downloadUrl = 'streambeat-extension.zip';
const _timeout = Duration(seconds: 30);

final _pending = <int, Completer<Map<String, Object?>>>{};
int _lastId = 0;
bool _listening = false;

/// La extension marca la pagina antes de que arranque la app.
bool get youtubeExtensionInstalled =>
    web.document.documentElement?.hasAttribute('data-streambeat-extension') ??
    false;

/// Envia un mensaje a la extension y espera su respuesta.
Future<Map<String, Object?>> callYouTubeExtension(
  String type, [
  Map<String, Object?> payload = const {},
]) {
  _listen();
  final id = ++_lastId;
  final completer = _pending[id] = Completer();
  final message = {'source': _page, 'id': id, 'type': type, 'payload': payload};
  web.window.postMessage(
    jsonEncode(message).toJS,
    web.window.location.origin.toJS,
  );
  return completer.future
      .timeout(_timeout)
      .whenComplete(() => _pending.remove(id));
}

void _listen() {
  if (_listening) return;
  _listening = true;
  web.window.addEventListener('message', _onMessage.toJS);
}

void _onMessage(web.MessageEvent event) {
  if (event.origin != web.window.location.origin) return;
  final data = event.data;
  if (!data.isA<JSString>()) return;

  final Object? message;
  try {
    message = jsonDecode((data as JSString).toDart);
  } on FormatException {
    return;
  }
  if (message is! Map || message['source'] != _extension) return;
  final reply = message['reply'];
  _pending[message['id']]?.complete(
    reply is Map ? reply.cast<String, Object?>() : const {},
  );
}

/// Descarga la extension que publica la propia web (`extension/pack.mjs`).
void downloadYouTubeExtension() {
  web.HTMLAnchorElement()
    ..href = _downloadUrl
    ..download = _downloadUrl
    ..click();
}

/// Recarga la pagina para que entre la extension recien instalada.
void reloadPage() => web.window.location.reload();
