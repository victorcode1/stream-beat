import 'package:flow_music/features/settings/presentation/controllers/keep_screen_on_controller.dart';
import 'package:flow_music/features/settings/presentation/controllers/screen_wake_lock.dart';
import 'package:flutter/widgets.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class KeepScreenOnScope extends ConsumerStatefulWidget {
  const KeepScreenOnScope({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<KeepScreenOnScope> createState() => _KeepScreenOnScopeState();
}

class _KeepScreenOnScopeState extends ConsumerState<KeepScreenOnScope> {
  late final ScreenWakeLock _wakeLock;
  late final AppLifecycleListener _lifecycle;
  bool _visibleAndEnabled = false;
  bool _foreground = false;

  @override
  void initState() {
    super.initState();
    _wakeLock = ref.read(screenWakeLockProvider);
    _foreground =
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    _lifecycle = AppLifecycleListener(
      onStateChange: (state) {
        _foreground = state == AppLifecycleState.resumed;
        _updateRequest();
      },
    );
  }

  void _updateRequest() {
    _wakeLock.request(this, enabled: _visibleAndEnabled && _foreground);
  }

  @override
  Widget build(BuildContext context) {
    final enabled = ref.watch(keepScreenOnProvider);
    final routeIsCurrent = ModalRoute.isCurrentOf(context) ?? true;
    final tickerEnabled = TickerMode.valuesOf(context).enabled;
    _visibleAndEnabled = enabled && routeIsCurrent && tickerEnabled;
    _updateRequest();
    return widget.child;
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _wakeLock.request(this, enabled: false);
    super.dispose();
  }
}
