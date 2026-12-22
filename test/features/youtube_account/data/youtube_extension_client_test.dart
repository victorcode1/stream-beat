import 'dart:convert';

import 'package:flow_music/features/youtube_account/data/youtube_extension_client.dart';
import 'package:flow_music/features/youtube_account/data/youtube_music_account_repository.dart';
import 'package:flow_music/features/youtube_account/data/youtube_music_cookie.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

void main() {
  late Map<String, Object?> sent;

  YouTubeExtensionClient clientWith(Map<String, Object?> reply) {
    return YouTubeExtensionClient((type, [payload = const {}]) async {
      expect(type, 'request');
      sent = payload;
      return reply;
    });
  }

  test('la cuenta pide por la extension con sesion y sin cookies', () async {
    final repository = YouTubeMusicAccountRepository(
      YouTubeMusicCookie.extensionSession,
      client: clientWith({'status': 200, 'body': '{"nombre":"canción"}'}),
    );
    await repository.like('abc');

    expect(sent['method'], 'POST');
    expect(
      sent['url'],
      startsWith('https://music.youtube.com/youtubei/v1/like/like'),
    );
    expect(sent['signedIn'], isTrue);
    expect(sent['headers'], {
      'content-type': startsWith('application/json'),
      'accept-language': isNotEmpty,
    });
    final body = jsonDecode(sent['body']! as String) as Map;
    expect(body['target'], {'videoId': 'abc'});
  });

  test('sin sesion el pedido va como invitado', () async {
    final response = await clientWith({
      'status': 200,
      'body': 'canción',
    }).get(Uri.https('music.youtube.com', '/youtubei/v1/browse'));

    expect(sent['signedIn'], isFalse);
    expect(utf8.decode(response.bodyBytes), 'canción');
  });

  test('sesion cerrada en el navegador es sesion vencida', () {
    final repository = YouTubeMusicAccountRepository(
      YouTubeMusicCookie.extensionSession,
      client: clientWith({'status': 401, 'body': ''}),
    );
    expect(
      repository.fetchPlaylists(),
      throwsA(isA<YouTubeMusicSessionExpired>()),
    );
  });

  test('un fallo de la extension es un error de red', () {
    expect(
      clientWith({'error': 'sin permiso'}).get(Uri.https('music.youtube.com')),
      throwsA(isA<http.ClientException>()),
    );
  });
}
