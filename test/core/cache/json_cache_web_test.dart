@TestOn('browser')
library;

import 'package:flow_music/core/cache/json_cache.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';

void main() {
  test('en la web conserva, borra y vacia', () async {
    const key = CacheKey('a', version: 1, privateTag: 'cuenta');
    var cache = JsonCache(boxName: 'content_cache_web_test');
    await cache.open();
    await cache.clear();
    await cache.write(cache.begin(key), '{"x":"ñ"}');
    await Hive.box<dynamic>('content_cache_web_test').close();

    cache = JsonCache(boxName: 'content_cache_web_test');
    await cache.open();
    expect(cache.read(key)?.json, '{"x":"ñ"}');
    expect(await cache.sizeInBytes(), greaterThan(0));

    await cache.removeTag('cuenta');
    expect(cache.read(key), isNull);
    expect(await cache.sizeInBytes(), 0);
  });
}
