import 'dart:async';
import 'dart:convert';

import 'package:flow_music/core/cache/json_cache.dart';
import 'package:flow_music/core/connectivity/internet_status_provider.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:internet_connection_monitor/internet_connection_monitor.dart';

/// Como se pide y se guarda el contenido de una pantalla.
class SavedSource<T> {
  const SavedSource({
    required this.key,
    required this.fetch,
    required this.encode,
    required this.decode,
    required this.canReplace,
    this.shouldPersist = _always,
    this.placeholder,
  });

  final CacheKey key;
  final Future<T> Function() fetch;

  /// Convierte a tipos de JSON. Lo que no se pueda guardar va como null.
  final Object? Function(T value) encode;

  /// Lanza si los datos no tienen la forma esperada.
  final T Function(Object? json) decode;

  /// False si la respuesta vino vacia, o a medias y peor que lo guardado
  /// ([saved], null si no hay nada): en ese caso no se guarda.
  final bool Function(T value, T? saved) canReplace;

  /// False para dejar el resultado solo en memoria.
  final bool Function() shouldPersist;

  /// Lo que se muestra sin nada guardado, en vez de «cargando» o un error.
  final T? placeholder;

  static bool _always() => true;
}

/// Respuestas recien renovadas, a la espera de que su provider las recoja.
final _renewedValuesProvider = Provider<_RenewedValues>(
  (ref) => _RenewedValues(),
);

class _RenewedValues {
  static const _validFor = Duration(seconds: 10);

  final Map<String, (Object?, DateTime)> _values = {};

  void put(String id, Object? value) => _values[id] = (value, DateTime.now());

  /// Si nadie la recogio a tiempo se descarta y se vuelve a pedir.
  (T,)? take<T>(String id) {
    final entry = _values.remove(id);
    if (entry == null) return null;
    final (value, at) = entry;
    final isFresh = DateTime.now().difference(at) < _validFor;
    return isFresh && value is T ? (value,) : null;
  }
}

extension SavedFirst on Ref {
  /// Primero lo guardado y la renovacion detras.
  ///
  /// Se devuelve desde el cuerpo de un provider asincrono, que no debe ser
  /// `async`: asi lo guardado sale en el primer cuadro, sin pasar por
  /// «cargando». Al llegar la renovacion el provider se recalcula conservando
  /// su valor; si falla o viene vacia, lo guardado se queda y se reintenta.
  /// Una respuesta que llega cuando el provider ya cambio no se muestra.
  FutureOr<T> savedFirst<T>(SavedSource<T> source) {
    final cache = watch(jsonCacheProvider);
    final loader = _SavedFirstLoader<T>(
      this,
      cache,
      read(_renewedValuesProvider),
      source,
    );
    if (cache.isReady) return loader.load();
    return cache.open().then((_) => loader.load());
  }
}

class _SavedFirstLoader<T> {
  _SavedFirstLoader(this._ref, this._cache, this._renewed, this._source);

  static const _retryDelays = [
    Duration(seconds: 2),
    Duration(seconds: 8),
    Duration(seconds: 30),
  ];

  final Ref _ref;
  final JsonCache _cache;
  final _RenewedValues _renewed;
  final SavedSource<T> _source;

  T? _saved;
  String? _savedJson;
  bool _isWaitingForNetwork = false;

  FutureOr<T> load() {
    final renewed = _renewed.take<T>(_cache.idOf(_source.key));
    if (renewed != null) return renewed.$1;

    final saved = _readSaved();
    if (saved != null) {
      unawaited(_renew());
      return saved.$1;
    }
    final placeholder = _source.placeholder;
    if (placeholder != null) {
      unawaited(_renew());
      return placeholder;
    }
    return _fetchAndSave();
  }

  (T,)? _readSaved() {
    final entry = _cache.read(_source.key);
    if (entry == null) return null;
    try {
      final value = _source.decode(jsonDecode(entry.json));
      _saved = value;
      _savedJson = entry.json;
      return (value,);
    } catch (_) {
      // Entrada danada: se ignora y se pide de nuevo.
      unawaited(_cache.remove(_source.key));
      return null;
    }
  }

  Future<T> _fetchAndSave() async {
    final ticket = _cache.begin(_source.key);
    final value = await _source.fetch();
    if (_source.canReplace(value, null)) {
      try {
        _save(ticket, value);
      } catch (error) {
        debugPrint('Could not save content: ${error.runtimeType}');
      }
    }
    return value;
  }

  String _save(CacheTicket ticket, T value) {
    final json = jsonEncode(_source.encode(value));
    unawaited(_cache.write(ticket, json, persist: _source.shouldPersist()));
    return json;
  }

  Future<void> _renew([int attempt = 0]) async {
    try {
      final id = _cache.idOf(_source.key);
      final ticket = _cache.begin(_source.key);
      final value = await _source.fetch();
      if (!_source.canReplace(value, _saved)) return _retryLater(attempt);
      _show(id, value, _save(ticket, value));
    } catch (error) {
      debugPrint('Keeping saved content: ${error.runtimeType}');
      _retryLater(attempt);
    }
  }

  void _show(String id, T value, String json) {
    if (!_ref.mounted) return;
    // Si no se perdio nada al guardar se muestra la copia: sus imagenes son
    // las mismas que ya se ven y no se vuelven a cargar.
    final copy = _source.decode(jsonDecode(json));
    final isExact = jsonEncode(_source.encode(copy)) == json;
    if (isExact && json == _savedJson) return;
    _renewed.put(id, isExact ? copy : value);
    _ref.invalidateSelf();
  }

  void _retryLater(int attempt) {
    if (!_ref.mounted) return;
    if (!_isWaitingForNetwork) {
      _isWaitingForNetwork = true;
      _ref.listen(internetStatusProvider, (previous, next) {
        final isBack =
            previous?.value == InternetStatus.offline &&
            next.value == InternetStatus.online;
        if (isBack) _ref.invalidateSelf();
      }, onError: (_, _) {});
    }
    if (attempt >= _retryDelays.length) return;
    final timer = Timer(_retryDelays[attempt], () => _renew(attempt + 1));
    _ref.onDispose(timer.cancel);
  }
}
