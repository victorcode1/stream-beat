import 'dart:async';
import 'package:easy_localization/easy_localization.dart';
import 'package:flow_music/app/main_app_controller.dart';
import 'package:flow_music/core/routes/routes.dart';
import 'package:flow_music/core/theme/custom_theme.dart';
import 'package:flow_music/core/utils/main_controller.dart';
import 'package:flow_music/features/settings/presentation/controllers/accent_color_controller.dart';
import 'package:flow_music/features/settings/presentation/controllers/theme_mode_controller.dart';
import 'package:flow_music/features/settings/presentation/controllers/visual_style_controller.dart';
import 'package:flow_music/features/account/presentation/providers/local_user_data_providers.dart';
import 'package:flow_music/features/settings/data/settings_local_data_source.dart';
import 'package:flow_music/features/daily_recommendations/presentation/widgets/daily_recommendation_listener.dart';
import 'package:flow_music/features/monetization/presentation/widgets/subscription_promo_listener.dart';
import 'package:flow_music/features/radio/presentation/widgets/particles_fly.dart';
import 'package:flow_music/features/settings/presentation/controllers/particle_sphere_controller.dart';
import 'package:flow_music/shared/widgets/flow_ambient_background.dart';
import 'package:flow_music/shared/widgets/particle_sphere.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class MainApp extends ConsumerStatefulWidget {
  const MainApp({super.key});

  @override
  ConsumerState<MainApp> createState() => _MainAppState();
}

class _MainAppState extends ConsumerState<MainApp> with WidgetsBindingObserver {
  late final MainAppController _appController;
  int _lastAppliedLocalRevision = 0;

  /// Mouse o dedo sobre la app, para que la esfera de particulas reaccione.
  final _spherePointer = ValueNotifier<Offset?>(null);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _appController = ref.read(mainAppControllerProvider);
    _appController.initialize();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _appController.dispose();
    _spherePointer.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_appController.refreshPurchases());
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = ref.watch(mainController);
    final router = ref.read(routeProvider);
    final themeMode = ref.watch(themeModeControllerProvider);
    final accent = ref.watch(accentColorControllerProvider);
    final style = ref.watch(visualStyleControllerProvider);
    final localRevision = ref.watch(localUserDataRevisionProvider);
    if (localRevision != _lastAppliedLocalRevision) {
      _lastAppliedLocalRevision = localRevision;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _applyLocalLocale();
      });
    }

    return MaterialApp.router(
      debugShowCheckedModeBanner: false,
      routerConfig: router,
      localizationsDelegates: context.localizationDelegates,
      supportedLocales: context.supportedLocales,
      locale: context.locale,
      theme: CustomTheme.light(accent.color, style),
      darkTheme: CustomTheme.dark(accent.color, style),
      // Mola y Carteles son mundos oscuros: no cambian con la apariencia.
      themeMode: style.alwaysDark ? ThemeMode.dark : themeMode,
      builder: (context, child) {
        return SubscriptionPromoListener(
          child: DailyRecommendationListener(
            child: FlowAmbientBackground(
              child: _FixedBackground(
                pointer: _spherePointer,
                child: ScaffoldMessenger(
                  key: controller.scaffoldMessage,
                  child: child ?? const SizedBox(),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _applyLocalLocale() async {
    final tag = const SettingsLocalDataSource().read().locale;
    final requested = tag == null || tag.isEmpty
        ? WidgetsBinding.instance.platformDispatcher.locale
        : _localeFromTag(tag);
    final supported = context.supportedLocales.where(
      (locale) => locale.languageCode == requested.languageCode,
    );
    final locale = supported.firstWhere(
      (candidate) => candidate.countryCode == requested.countryCode,
      orElse: () => supported.isEmpty
          ? context.fallbackLocale ?? const Locale('en')
          : supported.first,
    );
    if (context.locale != locale) await context.setLocale(locale);
  }

  Locale _localeFromTag(String tag) {
    final parts = tag.split(RegExp('[-_]'));
    return parts.length > 1
        ? Locale(parts.first, parts[1])
        : Locale(parts.first);
  }
}

/// Fondo fijo de la app, igual en todas las pantallas y sin desmontarse al
/// navegar: solo cambia el contenido de arriba. Capas, de abajo arriba:
/// esfera de particulas, red de particulas y la app.
class _FixedBackground extends ConsumerWidget {
  const _FixedBackground({required this.pointer, required this.child});

  final ValueNotifier<Offset?> pointer;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final compact = MediaQuery.sizeOf(context).width < 600;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return _PointerTracker(
      pointer: pointer,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ParticleSphere(
            key: const ValueKey('particle-sphere'),
            pointer: pointer,
            visible: ref.watch(particleSphereEnabledProvider),
            // Menos puntos en el telefono: menos trabajo.
            particleCount: compact ? 2000 : 4500,
            opacity: dark ? 0.5 : 0.7,
            paused: reduceMotion,
          ),
          RepaintBoundary(
            key: const ValueKey('particle-net'),
            child: IgnorePointer(
              child: ParticlesFly(
                numberOfParticles: compact ? 96 : 132,
                speedOfParticles: 0.2,
                maxParticleSize: dark ? 1.55 : 1.6,
                intensity: dark ? 1 : 1.45,
                paused: reduceMotion,
                child: const SizedBox.expand(),
              ),
            ),
          ),
          child,
        ],
      ),
    );
  }
}

/// Sigue el mouse o el dedo sin quitarle los toques a la app: solo escucha.
class _PointerTracker extends StatelessWidget {
  const _PointerTracker({required this.pointer, required this.child});

  final ValueNotifier<Offset?> pointer;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    void follow(PointerEvent event) => pointer.value = event.position;
    void release(PointerEvent event) {
      // El mouse sigue encima al soltar; el dedo no.
      if (event.kind != PointerDeviceKind.mouse) pointer.value = null;
    }

    return MouseRegion(
      opaque: false,
      onExit: (_) => pointer.value = null,
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: follow,
        onPointerMove: follow,
        onPointerHover: follow,
        onPointerUp: release,
        onPointerCancel: release,
        child: child,
      ),
    );
  }
}
