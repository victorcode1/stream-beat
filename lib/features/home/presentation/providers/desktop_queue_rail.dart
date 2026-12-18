import 'package:flow_music/core/utils/tv_mode.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// El panel y sus botones cuentan como una sola región al hacer clic.
const desktopQueueTapGroup = 'streambeat.desktopQueueRail';

/// Visibilidad del riel derecho ("A continuación" / "Letra") del reproductor
/// de escritorio.
///
/// El diseno pone un boton de cola en la barra superior para plegarlo: en
/// ventanas angostas el riel de 316px se come el reproductor, y quien solo
/// quiere escuchar prefiere la carátula a pantalla completa. Empieza abierto,
/// como en el mockup, salvo en el televisor: alli la pantalla es baja y el
/// reproductor necesita el ancho. Solo lo consume el shell de escritorio.
final desktopQueueRailVisibleProvider =
    NotifierProvider<DesktopQueueRailController, bool>(
      DesktopQueueRailController.new,
    );

class DesktopQueueRailController extends Notifier<bool> {
  @override
  bool build() => !isTvDevice;

  void toggle() => state = !state;

  void close() => state = false;
}
