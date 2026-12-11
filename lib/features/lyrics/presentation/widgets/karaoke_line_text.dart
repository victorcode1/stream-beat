import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

/// Linea de letra que se va pintando de izquierda a derecha mientras se
/// canta, como en un karaoke.
///
/// La posicion del reproductor llega cada 250 ms; entre una y otra el avance
/// se adelanta con el reloj de pantalla (como mucho [_maxLead]) para que el
/// relleno corra fluido en vez de a saltos.
class KaraokeLineText extends StatefulWidget {
  const KaraokeLineText({
    super.key,
    required this.text,
    required this.style,
    required this.dimColor,
    required this.fillColor,
    required this.start,
    required this.end,
    required this.position,
    this.maxLines,
  });

  final String text;
  final TextStyle? style;

  /// Color de lo que falta por cantar.
  final Color dimColor;

  /// Color de lo ya cantado.
  final Color fillColor;
  final Duration start;
  final Duration end;
  final Duration position;
  final int? maxLines;

  @override
  State<KaraokeLineText> createState() => _KaraokeLineTextState();
}

const _maxLead = Duration(milliseconds: 300);

class _KaraokeLineTextState extends State<KaraokeLineText>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  Duration _elapsed = Duration.zero;
  Duration _positionAt = Duration.zero;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker((elapsed) => setState(() => _elapsed = elapsed));
    _syncTicker();
  }

  @override
  void didUpdateWidget(covariant KaraokeLineText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.position != widget.position) _positionAt = _elapsed;
    _syncTicker();
  }

  /// El reloj solo corre mientras la linea se esta llenando.
  void _syncTicker() {
    final filling =
        widget.position >= widget.start && widget.position < widget.end;
    if (filling && !_ticker.isActive) {
      _elapsed = Duration.zero;
      _positionAt = Duration.zero;
      _ticker.start();
    } else if (!filling && _ticker.isActive) {
      _ticker.stop();
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  double get _progress {
    var lead = _elapsed - _positionAt;
    if (lead > _maxLead) lead = _maxLead;
    final now = widget.position + lead;
    final total = (widget.end - widget.start).inMilliseconds;
    if (total <= 0) return 1;
    return ((now - widget.start).inMilliseconds / total).clamp(0.0, 1.0);
  }

  @override
  Widget build(BuildContext context) {
    final style = DefaultTextStyle.of(context).style.merge(widget.style);
    return Semantics(
      label: widget.text,
      excludeSemantics: true,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final painters = _KaraokePainters.layout(
            text: widget.text,
            style: style,
            dimColor: widget.dimColor,
            fillColor: widget.fillColor,
            maxLines: widget.maxLines,
            maxWidth: constraints.maxWidth,
            textScaler: MediaQuery.textScalerOf(context),
          );
          return CustomPaint(
            size: painters.size,
            painter: _KaraokePainter(painters, _progress),
          );
        },
      ),
    );
  }
}

/// Las dos capas del texto (apagada y rellena) con el mismo acomodo.
class _KaraokePainters {
  _KaraokePainters(this.dim, this.fill);

  factory _KaraokePainters.layout({
    required String text,
    required TextStyle style,
    required Color dimColor,
    required Color fillColor,
    required int? maxLines,
    required double maxWidth,
    required TextScaler textScaler,
  }) {
    TextPainter build(Color color) => TextPainter(
      text: TextSpan(
        text: text,
        style: style.copyWith(color: color),
      ),
      textDirection: TextDirection.ltr,
      maxLines: maxLines,
      ellipsis: maxLines == null ? null : '…',
      textScaler: textScaler,
    )..layout(maxWidth: maxWidth);
    return _KaraokePainters(build(dimColor), build(fillColor));
  }

  final TextPainter dim;
  final TextPainter fill;

  Size get size => dim.size;
}

class _KaraokePainter extends CustomPainter {
  _KaraokePainter(this.painters, this.progress);

  final _KaraokePainters painters;
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    painters.dim.paint(canvas, Offset.zero);
    if (progress <= 0) return;

    // El relleno recorre los renglones en orden: cada uno se llena entero
    // antes de pasar al siguiente, segun su parte del ancho total.
    final lines = painters.dim.computeLineMetrics();
    final totalWidth = lines.fold<double>(0, (sum, line) => sum + line.width);
    var remaining = totalWidth * progress;
    final clip = Path();
    for (final line in lines) {
      if (remaining <= 0) break;
      final top = line.baseline - line.ascent;
      final width = remaining < line.width ? remaining : line.width;
      // Un margen vertical para no cortar acentos ni colas de letras.
      clip.addRect(
        Rect.fromLTWH(
          line.left,
          top - 4,
          width,
          line.ascent + line.descent + 8,
        ),
      );
      remaining -= line.width;
    }
    canvas.save();
    canvas.clipPath(clip);
    painters.fill.paint(canvas, Offset.zero);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_KaraokePainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.painters != painters;
}
