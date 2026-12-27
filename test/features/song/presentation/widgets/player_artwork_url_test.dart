import 'package:flow_music/features/song/presentation/widgets/modern_player_hero.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the light version keeps the size and drops the black bars', () {
    final url = playerArtworkUrl('https://i.ytimg.com/vi/abc-_1/hqdefault.jpg');
    expect(url, 'https://i.ytimg.com/vi/abc-_1/maxresdefault.jpg');
    expect(
      lightPlayerArtworkUrl(url),
      'https://i.ytimg.com/vi_webp/abc-_1/maxresdefault.webp',
    );
  });

  test('other addresses have no light version', () {
    const urls = [
      'https://lh3.googleusercontent.com/photo=w544-h544',
      'https://i.ytimg.com/vi/abc/maxresdefault.jpg?sqp=signed',
      'https://i.ytimg.com/vi_webp/abc/maxresdefault.webp',
    ];
    expect(urls.map(lightPlayerArtworkUrl), everyElement(isNull));
  });
}
