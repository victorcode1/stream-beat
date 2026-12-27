import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flow_music/core/connectivity/network_change_watcher.dart';
import 'package:flow_music/features/history/data/playback_history_entry.dart';
import 'package:flow_music/features/history/presentation/controllers/playback_history_controller.dart';
import 'package:flow_music/features/home/data/home_suggestions_cache.dart';
import 'package:flow_music/features/home/data/home_suggestions_repository.dart';
import 'package:flow_music/features/search/data/models/youtube_search_suggestion.dart';
import 'package:flutter/widgets.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart' show Provider;
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'home_suggestions_provider.g.dart';

/// Cuantas canciones del historial se pasan al repositorio como semillas.
const int _maxHistorySeeds = 8;

final homeSuggestionsRepositoryProvider = Provider<HomeSuggestionsRepository>(
  (ref) => HomeSuggestionsRepository(),
);

/// Avisos del sistema cuando el telefono cambia de red.
final homeConnectionChangesProvider = Provider<Stream<ConnectionTypes>>(
  (ref) => Connectivity().onConnectivityChanged,
);

/// Carga la lista de sugerencias iniciales para mostrar en `home` cuando no
/// hay query ni reproduccion activa.
///
/// Al abrir la app se pinta lo ultimo que quedo guardado en disco, para no
/// dejar al usuario mirando el loading. Si esa tanda ya paso su hora
/// ([homeSuggestionsCacheTtl]) se renueva en segundo plano y la pantalla se
/// actualiza sola cuando llega la nueva. Si no llega, se queda la guardada: solo
/// hay error cuando no hay nada que mostrar. Al volver la red se reintenta.
///
/// `keepAlive: true` para que la lista no se pida cada vez que el usuario
/// vuelva al estado `Suggested` despues de buscar o reproducir.
@Riverpod(keepAlive: true)
class HomeSuggestions extends _$HomeSuggestions {
  /// Sube en cada refresco: es lo que hace que la tanda cambie (otras semillas
  /// del historial, otra ventana del top del pais).
  int _rotation = 0;

  /// Tanda buena que hay en pantalla y en disco.
  CachedHomeSuggestions? _current;

  /// Numeran los pedidos: uno viejo que llega tarde no pisa a uno mas nuevo.
  int _lastRequest = 0;
  int _lastAccepted = 0;

  /// Sin `async` a proposito: con una tanda guardada el primer cuadro ya sale
  /// con las canciones, sin pasar por el loading.
  @override
  FutureOr<HomeSuggestionsResult> build() {
    _watchNetwork();
    final saved = _current ??= const HomeSuggestionsCache().read();
    if (saved == null) return _firstLoad();

    if (saved.isStale) unawaited(_reload());
    return saved.result;
  }

  /// Pide otra tanda (boton de refrescar / pull to refresh). Deja en pantalla
  /// la tanda anterior mientras llega la nueva.
  ///
  /// Devuelve false si no se pudo renovar.
  Future<bool> refresh() {
    _rotation++;
    return _reload();
  }

  Future<HomeSuggestionsResult> _firstLoad() async {
    try {
      return await _load();
    } catch (_) {
      // Otro pedido pudo llegar mientras este fallaba.
      final current = _current;
      if (current == null) rethrow;
      return current.result;
    }
  }

  Future<bool> _reload() async {
    try {
      final result = await _load();
      if (ref.mounted) state = AsyncValue.data(result);
      return true;
    } catch (error, stackTrace) {
      debugPrint('Home suggestions could not be renewed: $error');
      if (ref.mounted && _current == null) {
        state = AsyncValue.error(error, stackTrace);
      }
      return false;
    }
  }

  /// Pide una tanda y la guarda. Lanza si no trae nada mejor que la actual.
  Future<HomeSuggestionsResult> _load() async {
    final request = ++_lastRequest;
    final recentlyPlayed = _recentlyPlayed();
    final fetched = await ref
        .read(homeSuggestionsRepositoryProvider)
        .load(rotation: _rotation, recentlyPlayed: recentlyPlayed);

    final previous = _current;
    if (previous != null && request < _lastAccepted) return previous.result;
    if (previous == null && fetched.suggestions.isEmpty) return fetched;

    final renewed = previous == null
        ? CachedHomeSuggestions(result: fetched, savedAt: DateTime.now())
        : previous.renewedWith(
            fetched,
            expectsForYou: recentlyPlayed.isNotEmpty,
          );
    if (renewed == null) throw StateError('Empty home suggestions');

    _lastAccepted = request;
    _current = renewed;
    // La pantalla no espera al disco.
    unawaited(
      const HomeSuggestionsCache().write(
        renewed.result,
        savedAt: renewed.savedAt,
      ),
    );
    return renewed.result;
  }

  /// Al volver la red, renueva la tanda si caduco o si no habia ninguna.
  void _watchNetwork() {
    final watcher = NetworkChangeWatcher(
      changes: ref.read(homeConnectionChangesProvider),
      check: ref.read(connectionTypesProvider),
      onChanged: () {
        if (_current?.isStale ?? true) unawaited(_reload());
      },
    );
    // Deja anotada la red de partida: si se abre sin red, su vuelta se nota.
    unawaited(watcher.check());
    final lifecycle = AppLifecycleListener(
      onResume: () => unawaited(watcher.check()),
    );
    ref.onDispose(() {
      watcher.dispose();
      lifecycle.dispose();
    });
  }

  /// Ultimas canciones escuchadas (sin emisoras), mas recientes primero.
  List<YouTubeSearchSuggestion> _recentlyPlayed() {
    return ref
        .read(playbackHistoryControllerProvider)
        .where((entry) => entry.kind == PlaybackHistoryKind.song)
        .take(_maxHistorySeeds)
        .map(
          (entry) => YouTubeSearchSuggestion(
            videoId: entry.id,
            displayText: entry.title,
            channelTitle: entry.subtitle,
            thumbnailUrl: entry.thumbnailUrl,
          ),
        )
        .toList(growable: false);
  }
}
