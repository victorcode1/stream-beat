import 'dart:convert';

import 'package:flow_music/features/youtube_account/data/extension/youtube_extension.dart';
import 'package:http/http.dart' as http;

typedef YouTubeExtensionCall =
    Future<Map<String, Object?>> Function(
      String type, [
      Map<String, Object?> payload,
    ]);

/// Encabezado interno que pide la sesion a la extension; no sale a la red.
const youtubeExtensionSessionHeader = 'x-streambeat-session';

/// Cliente para hablar con YouTube: directo en las apps y, en la web, por la
/// extension si esta instalada.
http.Client createYouTubeClient() =>
    youtubeExtensionInstalled ? YouTubeExtensionClient() : http.Client();

/// Manda las peticiones por la extension, que les pone la sesion del
/// navegador. La pagina nunca recibe las cookies.
class YouTubeExtensionClient extends http.BaseClient {
  YouTubeExtensionClient([this._call = callYouTubeExtension]);

  final YouTubeExtensionCall _call;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final body = await request.finalize().bytesToString();
    final reply = await _call('request', {
      'method': request.method,
      'url': '${request.url}',
      'headers': {
        for (final name in const ['content-type', 'accept-language'])
          name: ?request.headers[name],
      },
      'body': body,
      'signedIn': request.headers.containsKey(youtubeExtensionSessionHeader),
    });
    final status = reply['status'];
    if (status is! int) {
      throw http.ClientException(
        'YouTube extension failed: ${reply['error']}',
        request.url,
      );
    }
    final bytes = utf8.encode('${reply['body'] ?? ''}');
    return http.StreamedResponse(
      Stream.value(bytes),
      status,
      contentLength: bytes.length,
      request: request,
    );
  }
}
