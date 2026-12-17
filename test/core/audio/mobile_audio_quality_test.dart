import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flow_music/core/audio/mobile_audio_quality.dart';
import 'package:flow_music/features/radio/data/radio_hls_quality.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'raises the cellular budget after quick starts and lowers it on stalls',
    () async {
      var enabled = true;
      var types = [ConnectivityResult.mobile];
      var now = DateTime(2026);
      final quality = MobileAudioQuality(
        enabled: () => enabled,
        connectionTypes: () async => types,
        now: () => now,
      );
      expect(await quality.bitrateBudget(), 64000);
      quality.recordStart(const Duration(milliseconds: 500));
      quality.recordStart(const Duration(milliseconds: 800));
      expect(await quality.bitrateBudget(), 128000);

      quality.recordStart(const Duration(seconds: 4));
      expect(await quality.bitrateBudget(), 64000);
      quality.recordStart(Duration.zero);
      quality.recordStart(Duration.zero);
      now = now.add(const Duration(minutes: 4));
      expect(await quality.bitrateBudget(), 64000);

      types = [ConnectivityResult.mobile, ConnectivityResult.wifi];
      expect(await quality.bitrateBudget(), isNull);
      types = [ConnectivityResult.mobile];
      enabled = false;
      expect(await quality.bitrateBudget(), isNull);
    },
  );

  test('picks a lower rendition from the original station master', () {
    const master = '''
#EXTM3U
#EXT-X-STREAM-INF:BANDWIDTH=54000,CODECS="mp4a.40.2"
small/audio.m3u8
#EXT-X-STREAM-INF:BANDWIDTH=105000,CODECS="mp4a.40.2"
medium/audio.m3u8
#EXT-X-STREAM-INF:BANDWIDTH=192000,AUDIO="external"
large/audio.m3u8
''';
    final uri = Uri.parse('https://station.example/live/master.m3u8');
    expect(
      selectRadioHlsVariant(master, uri: uri, budget: 64000),
      'https://station.example/live/small/audio.m3u8',
    );
    expect(
      selectRadioHlsVariant(master, uri: uri, budget: 128000),
      'https://station.example/live/medium/audio.m3u8',
    );
    expect(
      selectRadioHlsVariant(
        '#EXTM3U\n#EXTINF:6,\naac-1.ts',
        uri: uri,
        budget: 64000,
      ),
      isNull,
    );
    expect(
      selectRadioHlsVariant(
        master,
        uri: uri,
        budget: 64000,
        allowsUrl: (url) => !url.contains('/small/'),
      ),
      isNull,
    );
  });
}
