import 'package:flow_music/shared/widgets/particle_sphere.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _frames(WidgetTester tester, int count) async {
  for (var i = 0; i < count; i++) {
    await tester.pump(const Duration(milliseconds: 17));
  }
}

void main() {
  testWidgets('la esfera sigue animada en una ventana visible sin foco', (
    tester,
  ) async {
    final binding = tester.binding;
    addTearDown(() {
      particlePlanetTarget.value = null;
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    });
    await tester.pumpWidget(
      const MaterialApp(home: ParticleSphere(particleCount: 200)),
    );
    final sphere = find.descendant(
      of: find.byType(ParticleSphere),
      matching: find.byType(CustomPaint),
    );

    binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    particlePlanetTarget.value = const Rect.fromLTWH(0, 0, 200, 200);
    await _frames(tester, 90);
    expect(sphere, findsOneWidget);

    binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await _frames(tester, 90);
    expect(sphere, findsNothing);

    await tester.pumpWidget(const SizedBox());
  }, variant: const TargetPlatformVariant({TargetPlatform.macOS}));

  testWidgets('la esfera se vuelve planeta y regresa al salir', (tester) async {
    final onRadio = ValueNotifier(false);
    await tester.pumpWidget(
      MaterialApp(
        home: Stack(
          children: [
            const ParticleSphere(particleCount: 200),
            ValueListenableBuilder<bool>(
              valueListenable: onRadio,
              builder: (context, radio, _) => radio
                  ? const Center(
                      child: SizedBox.square(
                        dimension: 200,
                        child: PlanetMorphAnchor(
                          child: ColoredBox(color: Colors.teal),
                        ),
                      ),
                    )
                  : const SizedBox(),
            ),
          ],
        ),
      ),
    );
    final sphere = find.descendant(
      of: find.byType(ParticleSphere),
      matching: find.byType(CustomPaint),
    );
    expect(sphere, findsOneWidget);

    // Entra a Radios: el planeta avisa y la esfera termina escondida.
    onRadio.value = true;
    await _frames(tester, 90);
    expect(particlePlanetTarget.value, isNotNull);
    expect(sphere, findsNothing);

    // Sale de Radios: sin excepciones y la esfera vuelve a pintarse.
    onRadio.value = false;
    await _frames(tester, 3);
    expect(tester.takeException(), isNull);
    expect(particlePlanetTarget.value, isNull);
    expect(sphere, findsOneWidget);
    await _frames(tester, 90);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('cambiar de pantalla anima la esfera sin ocultarla', (
    tester,
  ) async {
    final routePath = ValueNotifier('/home');
    await tester.pumpWidget(
      MaterialApp(
        home: ValueListenableBuilder<String>(
          valueListenable: routePath,
          builder: (context, path, _) =>
              ParticleSphere(particleCount: 200, routePath: path),
        ),
      ),
    );
    final sphere = find.descendant(
      of: find.byType(ParticleSphere),
      matching: find.byType(CustomPaint),
    );
    expect(sphere, findsOneWidget);

    for (final next in [
      '/favorites',
      '/library',
      '/settings',
      '/search',
      '/playSong',
    ]) {
      routePath.value = next;
      await _frames(tester, 25);
      expect(sphere, findsOneWidget);
      await _frames(tester, 40);
      expect(tester.takeException(), isNull);
      expect(sphere, findsOneWidget);
    }

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('triggerParticleTransition anima sin ocultar (cancion/emisora)', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: ParticleSphere(particleCount: 200)),
    );
    final sphere = find.descendant(
      of: find.byType(ParticleSphere),
      matching: find.byType(CustomPaint),
    );
    expect(sphere, findsOneWidget);

    triggerParticleTransition();
    await _frames(tester, 25);
    expect(sphere, findsOneWidget);
    await _frames(tester, 45);
    expect(tester.takeException(), isNull);
    expect(sphere, findsOneWidget);

    await tester.pumpWidget(const SizedBox());
  });
}
