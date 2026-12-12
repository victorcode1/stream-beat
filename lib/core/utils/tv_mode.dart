import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

const MethodChannel _deviceChannel = MethodChannel('streambeat/device');

/// Permite probar el modo TV en un emulador o en escritorio:
/// `flutter run --dart-define=FLOW_TV=true`.
const bool _forceTv = bool.fromEnvironment('FLOW_TV');

bool _isTv = _forceTv;

/// `true` cuando la app corre en un televisor (Android TV / Google TV).
///
/// Se resuelve una sola vez al arrancar con [detectTvDevice], asi el shell no
/// cambia a mitad de sesion.
bool get isTvDevice => _isTv;

/// Pregunta al sistema si el dispositivo es un televisor y, si lo es, deja el
/// foco siempre visible: con el control remoto no hay puntero que lo delate.
Future<void> detectTvDevice() async {
  if (!_isTv && !kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    try {
      _isTv = await _deviceChannel.invokeMethod<bool>('isTelevision') ?? false;
    } on PlatformException {
      _isTv = false;
    } on MissingPluginException {
      _isTv = false;
    }
  }
  if (_isTv) {
    FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.alwaysTraditional;
  }
}

/// Teclas del control remoto que activan el elemento enfocado, ademas de las
/// que Flutter ya trae (flechas para moverse, Enter y Espacio para activar).
///
/// El boton central del D-pad llega como `select`; algunos mandos genericos lo
/// envian como `gameButtonA` o `numpadEnter`.
Map<ShortcutActivator, Intent> get tvShortcuts => {
  ...WidgetsApp.defaultShortcuts,
  const SingleActivator(LogicalKeyboardKey.select): const ActivateIntent(),
  const SingleActivator(LogicalKeyboardKey.enter): const ActivateIntent(),
  const SingleActivator(LogicalKeyboardKey.numpadEnter): const ActivateIntent(),
  const SingleActivator(LogicalKeyboardKey.gameButtonA): const ActivateIntent(),
};

/// Margen de seguridad del televisor (overscan): algunos paneles recortan los
/// bordes, y Android TV recomienda dejar ~5% libre. Se aplica solo al
/// contenido; el fondo animado sigue llegando a los bordes.
EdgeInsets tvSafeMargin(Size size) => EdgeInsets.symmetric(
  horizontal: size.width * 0.035,
  vertical: size.height * 0.035,
);

/// Ajusta [base] para verse a tres metros con el control remoto: el elemento
/// enfocado se pinta con el acento, bien visible, en vez del velo sutil que
/// basta con mouse.
ThemeData tvTheme(ThemeData base) {
  final colors = base.colorScheme;
  final focusFill = colors.primary.withValues(alpha: 0.28);
  final focusBorder = BorderSide(color: colors.primary, width: 2.5);

  WidgetStateProperty<Color?> overlay(Color? fallback) =>
      WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.focused)) return focusFill;
        return fallback;
      });

  WidgetStateProperty<BorderSide?> side() =>
      WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.focused)) return focusBorder;
        return null;
      });

  ButtonStyle focusStyle(ButtonStyle? style) => (style ?? const ButtonStyle())
      .copyWith(overlayColor: overlay(null), side: side());

  return base.copyWith(
    focusColor: focusFill,
    iconButtonTheme: IconButtonThemeData(
      style: focusStyle(base.iconButtonTheme.style),
    ),
    textButtonTheme: TextButtonThemeData(
      style: focusStyle(base.textButtonTheme.style),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: focusStyle(base.filledButtonTheme.style),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: focusStyle(base.outlinedButtonTheme.style),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: focusStyle(base.elevatedButtonTheme.style),
    ),
    switchTheme: base.switchTheme.copyWith(
      overlayColor: overlay(base.switchTheme.overlayColor?.resolve({})),
    ),
  );
}

/// Lienzo fijo del televisor: dibuja la app a [width] puntos de ancho y la
/// escala hasta llenar la pantalla.
///
/// Cada televisor reporta una densidad distinta (960x540, 1280x720 o
/// 1920x1080 puntos para el mismo panel 1080p), asi que sin esto el mismo
/// diseno sale diminuto en uno y apretado en otro. Con el lienzo fijo todos
/// ven la misma composicion, y [textScale] agranda el texto para leerlo desde
/// el sofa (~3 m).
class TvCanvas extends StatelessWidget {
  const TvCanvas({super.key, required this.child});

  /// Ancho logico del lienzo: deja sitio al riel, al contenido en columnas y
  /// a la barra de reproduccion del shell 16:9.
  static const double width = 1280;

  /// Aumento del texto respecto al de escritorio.
  static const double textScale = 1.15;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final screen = media.size;
    if (screen.isEmpty) return child;

    final scale = screen.width / width;
    final canvas = screen / scale;
    final systemText = media.textScaler.scale(1);

    return FittedBox(
      fit: BoxFit.fill,
      alignment: Alignment.topLeft,
      child: SizedBox.fromSize(
        size: canvas,
        child: MediaQuery(
          data: media.copyWith(
            size: canvas,
            devicePixelRatio: media.devicePixelRatio * scale,
            padding: media.padding / scale,
            viewPadding: media.viewPadding / scale,
            viewInsets: media.viewInsets / scale,
            textScaler: TextScaler.linear(systemText * textScale),
          ),
          child: child,
        ),
      ),
    );
  }
}

/// Anillo de foco global del televisor.
///
/// Muchas tarjetas, chips y filas pintan sus propios colores y tapan el velo
/// de foco de Material, asi que con el control remoto no se sabia donde
/// estaba el cursor. Este anillo se dibuja encima de toda la app, sobre el
/// rectangulo del elemento enfocado, y lo sigue al moverse o desplazarse la
/// lista. Funciona con cualquier widget enfocable sin tocarlo.
class TvFocusRing extends StatefulWidget {
  const TvFocusRing({super.key, required this.color});

  final Color color;

  @override
  State<TvFocusRing> createState() => _TvFocusRingState();
}

class _TvFocusRingState extends State<TvFocusRing>
    with SingleTickerProviderStateMixin {
  final _rect = ValueNotifier<Rect?>(null);
  late final Ticker _ticker = createTicker(_onTick);

  @override
  void initState() {
    super.initState();
    _ticker.start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _rect.dispose();
    super.dispose();
  }

  /// Sigue al foco cada cuadro: el elemento puede moverse sin que cambie el
  /// foco (lista que se desplaza, contenido que carga).
  void _onTick(Duration _) {
    final target = _targetRect();
    final current = _rect.value;
    if (target == null || current == null) {
      if (target != current) _rect.value = target;
      return;
    }
    if (target == current) return;
    // Se desliza hacia el destino en ~120 ms: se ve el movimiento sin
    // retrasar la siguiente pulsacion.
    final next = Rect.lerp(current, target, 0.45)!;
    final settled =
        (next.topLeft - target.topLeft).distance < 0.5 &&
        (next.bottomRight - target.bottomRight).distance < 0.5;
    _rect.value = settled ? target : next;
  }

  Rect? _targetRect() {
    final node = FocusManager.instance.primaryFocus;
    if (node == null || node is FocusScopeNode || node.context == null) {
      return null;
    }
    if (FocusManager.instance.highlightMode != FocusHighlightMode.traditional) {
      return null;
    }
    final rect = node.rect;
    final screen = MediaQuery.sizeOf(context);
    // Nodos que cubren casi toda la pantalla son contenedores, no botones.
    if (rect.isEmpty ||
        rect.width * rect.height > screen.width * screen.height * 0.5) {
      return null;
    }
    return rect.inflate(3);
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          size: Size.infinite,
          painter: _FocusRingPainter(_rect, widget.color),
        ),
      ),
    );
  }
}

class _FocusRingPainter extends CustomPainter {
  _FocusRingPainter(this.rect, this.color) : super(repaint: rect);

  final ValueNotifier<Rect?> rect;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final r = rect.value;
    if (r == null) return;
    final radius = Radius.circular((r.shortestSide / 2).clamp(6, 16));
    final shape = RRect.fromRectAndRadius(r, radius);
    canvas
      ..drawRRect(
        shape,
        Paint()
          ..color = color.withValues(alpha: 0.35)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 10
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
      )
      ..drawRRect(
        shape,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3,
      )
      ..drawRRect(
        shape.deflate(3),
        Paint()
          ..color = Colors.white.withValues(alpha: 0.85)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1,
      );
  }

  @override
  bool shouldRepaint(_FocusRingPainter old) =>
      old.color != color || old.rect != rect;
}

/// Da el foco inicial a un control al aparecer en el televisor.
///
/// `autofocus` no basta: el ambito de foco recuerda el ultimo elemento
/// enfocado (p. ej. la entrada del riel) y lo restaura antes. Este widget lo
/// pide de forma explicita una vez que el control ya esta en pantalla.
class TvInitialFocus extends StatefulWidget {
  const TvInitialFocus({super.key, required this.builder});

  final Widget Function(FocusNode node) builder;

  @override
  State<TvInitialFocus> createState() => _TvInitialFocusState();
}

class _TvInitialFocusState extends State<TvInitialFocus> {
  final _node = FocusNode(debugLabel: 'tv-initial-focus');

  @override
  void initState() {
    super.initState();
    if (!isTvDevice) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _node.requestFocus();
    });
  }

  @override
  void dispose() {
    _node.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(_node);
}
