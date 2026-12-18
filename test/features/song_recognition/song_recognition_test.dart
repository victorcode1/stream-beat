import 'package:flow_music/features/song_recognition/data/song_recognition_service.dart';
import 'package:flow_music/features/song_recognition/presentation/controllers/song_recognition_controller.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('parseStationTitle', () {
    test('splits "Artist - Title"', () {
      final song = parseStationTitle('Bad Bunny - DtMF');
      expect(song?.artist, 'Bad Bunny');
      expect(song?.title, 'DtMF');
      expect(song?.fromStation, isTrue);
    });

    test('keeps dashes inside the title', () {
      final song = parseStationTitle('Daddy Yankee – Gasolina - Remix');
      expect(song?.artist, 'Daddy Yankee');
      expect(song?.title, 'Gasolina - Remix');
    });

    test('ignores the station name, ads and links', () {
      expect(
        parseStationTitle('Los 40 - En vivo', stationName: 'Los 40'),
        isNull,
      );
      expect(parseStationTitle('Publicidad - Comercial'), isNull);
      expect(parseStationTitle('Visit www.radio.com - now'), isNull);
      expect(parseStationTitle('Solo un texto'), isNull);
      expect(parseStationTitle(''), isNull);
      expect(parseStationTitle(null), isNull);
    });
  });

  group('SongRecognitionService', () {
    const channel = MethodChannel('streambeat/song_recognition');
    final calls = <String>[];
    late Future<Object?> Function(MethodCall call) handler;

    setUp(() {
      calls.clear();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) {
            calls.add(call.method);
            return handler(call);
          });
    });

    tearDown(() {
      debugDefaultTargetPlatformOverride = null;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    test('uses the title the station sends without Shazam', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      handler = (call) async => 'Karol G - Si Antes Te Hubiera Conocido';

      final song = await const SongRecognitionService().identifyRadio(
        streamUrl: 'https://radio.example/stream',
      );

      expect(song.artist, 'Karol G');
      expect(calls, ['readStationTitle']);
    });

    for (final platform in [TargetPlatform.iOS, TargetPlatform.macOS]) {
      test('falls back to Shazam on ${platform.name}', () async {
        debugDefaultTargetPlatformOverride = platform;
        handler = (call) async => switch (call.method) {
          'readStationTitle' => 'Radio Mix FM',
          _ => {'title': 'Tusa', 'artist': 'Karol G', 'artworkUrl': ''},
        };

        expect(SongRecognitionService.supportsRadio, isTrue);
        expect(SongRecognitionService.supportsMicrophone, isTrue);

        final song = await const SongRecognitionService().identifyRadio(
          streamUrl: 'https://radio.example/stream',
          stationName: 'Radio Mix FM',
        );

        expect(song.title, 'Tusa');
        expect(song.fromStation, isFalse);
        expect(calls, ['readStationTitle', 'recognizeStream']);
      });
    }

    test('Android only reports what the station sends', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      handler = (call) async => null;

      await expectLater(
        const SongRecognitionService().identifyRadio(
          streamUrl: 'https://radio.example/stream',
        ),
        throwsA(
          isA<SongRecognitionException>().having(
            (e) => e.failure,
            'failure',
            SongRecognitionFailure.noMatch,
          ),
        ),
      );
      expect(calls, ['readStationTitle']);
    });

    test('maps native error codes', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      handler = (call) async =>
          throw PlatformException(code: 'unsupported_stream');

      await expectLater(
        const SongRecognitionService().recognizeMicrophone(),
        throwsA(
          isA<SongRecognitionException>().having(
            (e) => e.failure,
            'failure',
            SongRecognitionFailure.unsupportedStream,
          ),
        ),
      );
    });
  });

  group('SongRecognitionController', () {
    const song = RecognizedSong(title: 'Tusa', artist: 'Karol G');

    test('goes from listening to found', () async {
      final controller = SongRecognitionController(recognize: () async => song);
      final start = controller.start();
      expect(controller.phase, SongRecognitionPhase.listening);
      await start;
      expect(controller.phase, SongRecognitionPhase.found);
      expect(controller.song, song);
      controller.dispose();
    });

    test('reports why it failed and can retry', () async {
      var attempts = 0;
      final controller = SongRecognitionController(
        recognize: () async {
          if (attempts++ == 0) {
            throw const SongRecognitionException(
              SongRecognitionFailure.noMatch,
            );
          }
          return song;
        },
      );
      await controller.start();
      expect(controller.phase, SongRecognitionPhase.failed);
      expect(controller.failure, SongRecognitionFailure.noMatch);

      await controller.start();
      expect(controller.phase, SongRecognitionPhase.found);
      controller.dispose();
    });
  });
}
