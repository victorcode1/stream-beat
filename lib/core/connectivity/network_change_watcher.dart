import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

typedef ConnectionTypes = List<ConnectivityResult>;

/// Consulta por que redes sale el telefono ahora mismo.
final connectionTypesProvider = Provider<Future<ConnectionTypes> Function()>(
  (ref) =>
      () => Connectivity().checkConnectivity(),
);

/// El sistema confirma que no hay ninguna red. Solo se consulta en moviles; un
/// fallo o una respuesta tardia cuentan como que si la hay.
Future<bool> hasNoNetwork(Future<ConnectionTypes> Function() check) async {
  final isPhone =
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.android);
  return isPhone && isWithoutNetwork(await _typesOrEmpty(check));
}

/// La unica salida a Internet son los datos moviles.
Future<bool> isOnlyMobileData(Future<ConnectionTypes> Function() check) async {
  final types = await _typesOrEmpty(check);
  return types.contains(ConnectivityResult.mobile) &&
      !types.contains(ConnectivityResult.wifi) &&
      !types.contains(ConnectivityResult.ethernet);
}

/// Hay una red que no gasta datos moviles. Ante la duda, no.
Future<bool> isOnWifi(Future<ConnectionTypes> Function() check) async {
  final types = await _typesOrEmpty(check);
  return types.contains(ConnectivityResult.wifi) ||
      types.contains(ConnectivityResult.ethernet);
}

bool isWithoutNetwork(ConnectionTypes types) =>
    types.length == 1 && types.single == ConnectivityResult.none;

Future<ConnectionTypes> _typesOrEmpty(
  Future<ConnectionTypes> Function() check,
) async {
  try {
    return await check().timeout(const Duration(milliseconds: 500));
  } catch (_) {
    return const [];
  }
}

/// Avisa cuando el telefono pasa a otra red (de wifi a datos o al reves) o
/// recupera la que perdio.
///
/// iOS no entrega los cambios que ocurren en segundo plano: [check] los
/// detecta al volver a la app.
class NetworkChangeWatcher {
  NetworkChangeWatcher({
    required Stream<ConnectionTypes> changes,
    required Future<ConnectionTypes> Function() check,
    required void Function() onChanged,
    this.settleTime = const Duration(seconds: 1),
  }) : _check = check,
       _onChanged = onChanged {
    _subscription = changes.listen(_report, onError: _ignoreError);
  }

  final Future<ConnectionTypes> Function() _check;
  final void Function() _onChanged;

  /// Al cambiar de red llegan varios avisos seguidos; se atiende el ultimo.
  final Duration settleTime;

  late final StreamSubscription<ConnectionTypes> _subscription;
  Set<ConnectivityResult>? _last;
  Timer? _settle;
  bool _disposed = false;

  Future<void> check() async {
    try {
      final types = await _check();
      if (!_disposed) _report(types);
    } catch (error) {
      _ignoreError(error);
    }
  }

  void _report(ConnectionTypes types) {
    final current = types.toSet();
    final previous = _last;
    if (current.isEmpty || setEquals(previous, current)) return;
    _last = current;
    _settle?.cancel();
    if (previous == null || isWithoutNetwork(types)) return;
    _settle = Timer(settleTime, _onChanged);
  }

  void _ignoreError(Object error) {
    debugPrint('Could not read the network type: $error');
  }

  void dispose() {
    _disposed = true;
    _settle?.cancel();
    unawaited(_subscription.cancel());
  }
}
