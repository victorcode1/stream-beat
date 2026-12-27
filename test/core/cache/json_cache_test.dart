import 'dart:io';

import 'package:flow_music/core/cache/json_cache.dart';
import 'package:flow_music/core/cache/storable_url.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';

void main() {
  late Directory directory;
  var now = DateTime(2026, 12, 26);

  JsonCache newCache({int maxEntries = 10, int maxBytes = 10000}) => JsonCache(
    maxEntries: maxEntries,
    maxBytes: maxBytes,
    maxEntryBytes: 1000,
    maxAge: const Duration(days: 30),
    clock: () => now,
  );

  CacheKey key(String name, {int version = 1, String? privateTag}) => CacheKey(
    name,
    version: version,
    tags: {'tag-$name'},
    privateTag: privateTag,
  );

  Future<void> save(JsonCache cache, CacheKey key, [String json = '1']) async {
    await cache.open();
    await cache.write(cache.begin(key), json);
  }

  /// Cierra la caja y la vuelve a abrir, como al reiniciar la app.
  Future<JsonCache> restart({int maxEntries = 10}) async {
    if (Hive.isBoxOpen(jsonCacheBoxName)) {
      await Hive.box<dynamic>(jsonCacheBoxName).close();
    }
    final cache = newCache(maxEntries: maxEntries);
    await cache.open();
    return cache;
  }

  setUp(() async {
    now = DateTime(2026, 12, 26);
    directory = await Directory.systemTemp.createTemp('content_cache_test_');
    Hive.init(directory.path);
  });

  tearDown(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });

  test('conserva lo guardado y su fecha al reabrir', () async {
    await save(newCache(), key('a'), '{"x":"ñ"}');
    final savedAt = now;
    now = now.add(const Duration(days: 1));

    final entry = (await restart()).read(key('a'));

    expect(entry?.json, '{"x":"ñ"}');
    expect(entry?.savedAt, savedAt);
  });

  test('ignora otra version, lo caducado y lo danado', () async {
    var cache = newCache();
    await save(cache, key('version'));
    await save(cache, key('caduca'));
    final box = Hive.box<dynamic>(jsonCacheBoxName);
    await box.put('e:roto', 'basura');
    await box.put('e:sin-json', {'format': 1, 'version': 1});
    await box.put(7, 'ajeno');

    expect(cache.read(key('version', version: 2)), isNull);

    now = now.add(const Duration(days: 31));
    cache = await restart();
    expect(cache.read(key('caduca')), isNull);
    expect(Hive.box<dynamic>(jsonCacheBoxName).isEmpty, isTrue);
  });

  test('recrea su caja danada sin tocar las del usuario', () async {
    final favorites = await Hive.openBox<dynamic>('favorites');
    await favorites.put('song', 'mia');
    File(
      '${directory.path}/$jsonCacheBoxName.hive',
    ).writeAsBytesSync([for (var i = 0; i < 400; i++) i % 7]);

    final cache = newCache();
    await save(cache, key('a'));

    expect((await restart()).read(key('a'))?.json, '1');
    expect(favorites.get('song'), 'mia');
  });

  test('si la caja no abre sigue funcionando en memoria', () async {
    // Una carpeta en el sitio del archivo impide abrir y recrear la caja.
    Directory(
      '${directory.path}/$jsonCacheBoxName.hive/ocupada',
    ).createSync(recursive: true);
    final cache = newCache();

    await save(cache, key('a'));

    expect(cache.read(key('a'))?.json, '1');
    expect(await cache.sizeInBytes(), 0);
    await cache.clear();
    expect(cache.read(key('a')), isNull);
  });

  test('al pasar el limite de entradas borra lo menos usado', () async {
    var cache = newCache(maxEntries: 2);
    await save(cache, key('a'));
    now = now.add(const Duration(minutes: 1));
    await save(cache, key('b'));
    now = now.add(const Duration(minutes: 1));
    cache.read(key('a'));

    // El orden de uso sobrevive a un reinicio.
    cache = await restart(maxEntries: 2);
    now = now.add(const Duration(minutes: 1));
    await save(cache, key('c'));

    expect(cache.read(key('b')), isNull);
    expect(cache.read(key('a')), isNotNull);
    expect(cache.read(key('c')), isNotNull);
  });

  test('respeta el limite de tamano y descarta lo enorme', () async {
    final cache = newCache(maxBytes: 1000);
    await save(cache, key('a'), '"${'a' * 598}"');
    await save(cache, key('b'), '"${'b' * 598}"');
    await save(cache, key('c'), '"${'c' * 2000}"');

    expect(cache.read(key('a')), isNull);
    expect(cache.read(key('b')), isNotNull);
    expect(cache.read(key('c')), isNull);
    expect(await cache.sizeInBytes(), 600);
  });

  test(
    'vaciar deja el tamano en cero y anula lo que estaba en curso',
    () async {
      final cache = newCache();
      await save(cache, key('a'));
      final late = cache.begin(key('b'));
      expect(await cache.sizeInBytes(), 1);

      await cache.clear();
      await cache.write(late, '2');

      expect(await cache.sizeInBytes(), 0);
      expect(cache.read(key('b')), isNull);
      expect((await restart()).read(key('a')), isNull);
    },
  );

  test('borrar un grupo anula sus peticiones en curso, no las demas', () async {
    final cache = newCache();
    await save(cache, key('a'));
    final lateA = cache.begin(key('a'));
    final lateB = cache.begin(key('b'));

    await cache.removeTag('tag-a');
    await cache.write(lateA, '2');
    await cache.write(lateB, '3');

    expect(cache.read(key('a')), isNull);
    expect(cache.read(key('b'))?.json, '3');
  });

  test('borrar un grupo antes de abrir la caja tambien lo borra', () async {
    await save(newCache(), key('a', privateTag: 'cuenta'));
    await Hive.box<dynamic>(jsonCacheBoxName).close();

    final cache = newCache();
    await cache.removeTag('cuenta');

    expect(await cache.sizeInBytes(), 0);
    expect(cache.read(key('a', privateTag: 'cuenta')), isNull);
  });

  test('borrar mientras la caja se abre no se pierde', () async {
    // Se borra en distintos momentos de la apertura.
    for (var turns = 0; turns < 60; turns += 3) {
      final private = key('a', privateTag: 'cuenta');
      await save(await restart(), private);
      await Hive.box<dynamic>(jsonCacheBoxName).close();

      final cache = newCache();
      final opening = cache.open();
      for (var i = 0; i < turns; i++) {
        await Future<void>.delayed(Duration.zero);
      }
      await Future.wait([opening, cache.removeTag('cuenta')]);

      expect(await cache.sizeInBytes(), 0, reason: 'tras $turns turnos');
      final reopened = await restart();
      expect(await reopened.sizeInBytes(), 0, reason: 'tras $turns turnos');
    }
  });

  test('una respuesta vieja no pisa la de una peticion posterior', () async {
    final cache = newCache();
    await cache.open();
    final first = cache.begin(key('a'));
    final second = cache.begin(key('a'));

    await cache.write(second, '"nueva"');
    await cache.write(first, '"vieja"');

    expect(cache.read(key('a'))?.json, '"nueva"');
  });

  test('un grupo privado conserva su espacio al reiniciar', () async {
    final private = key('a', privateTag: 'cuenta');
    var cache = newCache();
    await save(cache, private);
    final id = cache.idOf(private);

    cache = await restart();
    expect(cache.idOf(private), id);
    expect(cache.read(private), isNotNull);
    expect(cache.read(key('a')), isNull);

    await cache.removeTag('cuenta');
    expect(cache.idOf(private), isNot(id));
  });

  test('lo temporal pasa a disco solo al pedirlo', () async {
    final cache = newCache();
    await cache.open();
    await cache.write(cache.begin(key('a')), '1', persist: false);
    await cache.write(cache.begin(key('b')), '2', persist: false);
    expect(cache.read(key('a'))?.json, '1');
    expect(await cache.sizeInBytes(), 0);

    await cache.persistTag('tag-a');

    final reopened = await restart();
    expect(reopened.read(key('a'))?.json, '1');
    expect(reopened.read(key('b')), isNull);
  });

  test('no guarda enlaces temporales ni firmados', () async {
    final cache = newCache();
    await save(
      cache,
      key('a'),
      '"https://rr1.googlevideo.com/videoplayback?sig=1"',
    );
    expect(cache.read(key('a')), isNull);

    const cover = 'https://lh3.googleusercontent.com/abc=w544-h544';
    expect(storableArtworkUrl(cover), cover);
    expect(
      storableArtworkUrl('https://i.ytimg.com/vi/ID/hq720.jpg?sqp=a&rs=b'),
      'https://i.ytimg.com/vi/ID/hqdefault.jpg',
    );
    expect(storableArtworkUrl('https://i9.ytimg.com/s_p/L/x.jpg?rs=b'), isNull);
    expect(storableArtworkUrl('https://rr1.googlevideo.com/x'), isNull);
  });
}
