import 'package:easy_localization/easy_localization.dart';
import 'package:flow_music/app/auto_close_scope.dart';
import 'package:flow_music/app/main_app_controller.dart';
import 'package:flow_music/core/routes/routes.dart';
import 'package:flow_music/core/theme/custom_theme.dart';
import 'package:flow_music/core/theme/flow_scroll_behavior.dart';
import 'package:flow_music/core/utils/main_controller.dart';
import 'package:flow_music/core/utils/tv_mode.dart';
import 'package:flow_music/features/autoplay/presentation/controllers/cache_status_controller.dart';
import 'package:flow_music/features/settings/presentation/controllers/accent_color_controller.dart';
import 'package:flow_music/features/radio/presentation/widgets/particles_fly.dart';
import 'package:flow_music/features/settings/presentation/controllers/auto_close_controller.dart';
import 'package:flow_music/features/settings/presentation/controllers/particle_sphere_controller.dart';
import 'package:flow_music/features/settings/presentation/controllers/visual_style_controller.dart';
import 'package:flow_music/features/settings/presentation/controllers/theme_mode_controller.dart';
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

  /// Mouse o dedo sobre la app, para que la esfera de particulas reaccione.
  final _spherePointer = ValueNotifier<Offset?>(null);

  @override
  void initState() {
    super.initState();
    _appController = ref.read(mainAppControllerProvider);
    WidgetsBinding.instance.addObserver(this);
    _appController.initialize();
  }

  @override
  void dispose() {
    _appController.dispose();
    WidgetsBinding.instance.removeObserver(this);
    _spherePointer.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _appController.handleAppLifecycleState(state);
  }

  @override
  Widget build(BuildContext context) {
    final controller = ref.watch(mainController);
    final router = ref.read(routeProvider);
    final themeMode = ref.watch(themeModeControllerProvider);
    final accent = ref.watch(accentColorControllerProvider);
    final style = ref.watch(visualStyleControllerProvider);

    ref.listen<CacheStatus>(
      cacheStatusControllerProvider,
      _appController.handleCacheStatusChanged,
    );
    return MaterialApp.router(
      debugShowCheckedModeBanner: false,
      routerConfig: router,
      scrollBehavior: const FlowScrollBehavior(),
      // En el televisor el boton central del control remoto activa lo enfocado.
      shortcuts: isTvDevice ? tvShortcuts : null,
      localizationsDelegates: context.localizationDelegates,
      supportedLocales: context.supportedLocales,
      locale: context.locale,
      theme: CustomTheme.light(accent.color, style),
      darkTheme: CustomTheme.dark(accent.color, style),
      // Mola y Carteles son mundos oscuros: no cambian con la apariencia.
      themeMode: style.alwaysDark ? ThemeMode.dark : themeMode,
      builder: (context, child) {
        final content = FlowAmbientBackground(
          child: ValueListenableBuilder<RouteInformation>(
            valueListenable: router.routeInformationProvider,
            child: ScaffoldMessenger(
              key: controller.scaffoldMessage,
              child: child ?? const SizedBox(),
            ),
            builder: (context, route, navigator) {
              return Consumer(
                child: navigator,
                builder: (context, ref, navigator) {
                  final dark = Theme.of(context).brightness == Brightness.dark;
                  final compact = MediaQuery.sizeOf(context).width < 600;
                  final reduceMotion = MediaQuery.disableAnimationsOf(context);
                  final showSphere = ref.watch(particleSphereEnabledProvider);
                  // Capas, de abajo arriba: esfera, red de particulas y app.
                  // El fondo es el mismo en todas las pantallas y no se
                  // desmonta al navegar: solo cambia el contenido de arriba.
                  return _PointerTracker(
                    pointer: _spherePointer,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        ParticleSphere(
                          key: const ValueKey('particle-sphere'),
                          pointer: _spherePointer,
                          visible: showSphere,
                          routePath: route.uri.path,
                          // Menos puntos en el telefono: menos trabajo.
                          particleCount: compact ? 2000 : 4500,
                          opacity: dark ? 0.5 : 0.7,
                          paused: reduceMotion,
                        ),
                        // La red va en todas las pantallas, Inicio incluido.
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
                        if (navigator != null)
                          isTvDevice
                              ? Padding(
                                  padding: tvSafeMargin(
                                    MediaQuery.sizeOf(context),
                                  ),
                                  child: navigator,
                                )
                              : navigator,
                      ],
                    ),
                  );
                },
              );
            },
          ),
        );
        // En el televisor: lienzo 16:9 fijo y, encima, el anillo que marca
        // el elemento enfocado con el control remoto.
        final scaled = isTvDevice
            ? Stack(
                fit: StackFit.expand,
                children: [
                  TvCanvas(child: content),
                  TvFocusRing(color: accent.color),
                ],
              )
            : content;
        return supportsAutoClose ? AutoCloseScope(child: scaled) : scaled;
      },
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
