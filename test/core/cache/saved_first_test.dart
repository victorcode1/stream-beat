import 'dart:async';
import 'dart:io';

import 'package:flow_music/core/cache/json_cache.dart';
import 'package:flow_music/core/cache/saved_first.dart';
import 'package:flow_music/core/connectivity/internet_status_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:internet_connection_monitor/internet_connection_monitor.dart';

const _key = CacheKey('lista', version: 1);

void main() {
  late Directory directory;
  late JsonCache cache;
  late List<Completer<List<String>>> requests;
  late StreamController<InternetStatus> network;

  final provider = FutureProvider.autoDispose<List<String>>(
    (ref) => ref.savedFirst(
      SavedSource(
        key: _key,
        fetch: () {
          final request = Completer<List<String>>();
          requests.add(request);
          return request.future;
        },
        encode: (value) => value,
        decode: (json) => (json as List).cast<String>(),
        canReplace: (value, _) => value.isNotEmpty,
      ),
    ),
  );

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('saved_first_test_');
    Hive.init(directory.path);
    cache = JsonCache();
    await cache.open();
    requests = [];
    network = StreamController.broadcast();
  });

  tearDown(() async {
    await network.close();
    await Hive.close();
    await directory.delete(recursive: true);
  });

  /// Abre la pantalla y devuelve los estados por los que pasa.
  (ProviderContainer, List<AsyncValue<List<String>>>) open() {
    final container = ProviderContainer(
      overrides: [
        jsonCacheProvider.overrideWithValue(cache),
        internetStatusProvider.overrideWith((ref) => network.stream),
      ],
      retry: (_, _) => null,
    );
    addTearDown(container.dispose);
    final states = <AsyncValue<List<String>>>[];
    container.listen(
      provider,
      (_, next) => states.add(next),
      fireImmediately: true,
    );
    return (container, states);
  }

  Future<void> save(String json) => cache.write(cache.begin(_key), json);

  test('sin nada guardado carga y guarda', () async {
    final (container, states) = open();
    expect(states.single.isLoading, isTrue);

    requests.single.complete(['a']);

    expect(await container.read(provider.future), ['a']);
    await pumpEventQueue();
    expect(cache.read(_key)?.json, '["a"]');
    expect(requests, hasLength(1));
  });

  test('muestra lo guardado en el primer cuadro y lo renueva', () async {
    await save('["viejo"]');
    final (_, states) = open();
    expect(states.single.isLoading, isFalse);
    expect(states.single.value, ['viejo']);

    requests.single.complete(['nuevo']);
    await pumpEventQueue();

    expect(states.last.value, ['nuevo']);
    expect(states.every((state) => state.hasValue), isTrue);
    expect(cache.read(_key)?.json, '["nuevo"]');
    // La renovacion no provoca otra peticion.
    expect(requests, hasLength(1));
  });

  test('si la renovacion trae lo mismo no avisa a la pantalla', () async {
    await save('["a"]');
    final (_, states) = open();
    requests.single.complete(['a']);
    await pumpEventQueue();
    expect(states, hasLength(1));
  });

  test('una renovacion fallida o vacia conserva lo guardado', () async {
    for (final fail in [true, false]) {
      requests.clear();
      await save('["a"]');
      final (container, states) = open();
      if (fail) {
        requests.single.completeError(const SocketException('sin red'));
      } else {
        requests.single.complete([]);
      }
      await pumpEventQueue();
      expect(states, hasLength(1));
      expect(states.single.value, ['a']);
      expect(cache.read(_key)?.json, '["a"]');
      container.dispose();
    }
  });

  test('sin red muestra lo guardado y renueva al volver', () async {
    await save('["a"]');
    final (_, states) = open();
    requests.single.completeError(const SocketException('sin red'));
    await pumpEventQueue();
    network.add(InternetStatus.offline);
    await pumpEventQueue();
    expect(requests, hasLength(1));

    network.add(InternetStatus.online);
    await pumpEventQueue();
    expect(requests, hasLength(2));
    requests.last.complete(['b']);
    await pumpEventQueue();
    expect(states.last.value, ['b']);
    expect(states.every((state) => state.hasValue), isTrue);
  });

  test('una entrada danada se ignora y se pide de nuevo', () async {
    for (final json in ['{no es json', '{"otra":"forma"}']) {
      requests.clear();
      await save(json);
      final (container, states) = open();
      expect(states.single.isLoading, isTrue);
      requests.single.complete(['a']);
      expect(await container.read(provider.future), ['a']);
      container.dispose();
    }
  });

  test('la respuesta de una peticion reemplazada no se muestra', () async {
    await save('["a"]');
    final (container, states) = open();
    container.invalidate(provider);
    await pumpEventQueue();
    expect(requests, hasLength(2));

    requests.last.complete(['nueva']);
    await pumpEventQueue();
    requests.first.complete(['tardia']);
    await pumpEventQueue();

    expect(states.last.value, ['nueva']);
    expect(cache.read(_key)?.json, '["nueva"]');
  });
}
