import 'package:flutter/foundation.dart';
import 'package:flow_music/core/utils/tv_mode.dart';
import 'package:flutter/material.dart';

/// Ancho minimo que necesita el shell de escritorio para respirar (sidebar de
/// 232px + contenido). Los runners de escritorio lo usan como tamano minimo de
/// ventana; ya no decide que diseno se dibuja.
const double flowWideLayoutBreakpoint = 900;
const double flowContentMaxWidth = 1320;

/// `true` cuando la app corre sobre un sistema de escritorio (macOS, Windows o
/// Linux), incluido el navegador de un equipo de escritorio.
///
/// La variante de escritorio se decide **por plataforma, no por ancho de
/// ventana**: encoger la ventana en macOS no convierte la app en un movil, y
/// el salto de shell a mitad de sesion hacia que el rediseno se perdiera al
/// redimensionar (sidebar y barra superior desaparecian y volvian las tarjetas
/// moviles). Lo que se adapta al ancho es el contenido — rejillas y columnas
/// cuentan celdas con `LayoutBuilder` — no el shell.
///
/// En web `defaultTargetPlatform` refleja el sistema del navegador, asi que
/// esta misma condicion deja el shell de escritorio en un navegador de
/// escritorio y el movil en un telefono.
///
/// Los televisores (Android TV) tambien usan este shell: la pantalla es 16:9
/// apaisada y el shell movil, pensado para un telefono vertical, se rompe.
bool get supportsFlowDesktopShell =>
    isTvDevice ||
    switch (defaultTargetPlatform) {
      TargetPlatform.macOS ||
      TargetPlatform.windows ||
      TargetPlatform.linux => true,
      TargetPlatform.android ||
      TargetPlatform.iOS ||
      TargetPlatform.fuchsia => false,
    };

/// `true` cuando la pantalla se dibuja dentro del shell de escritorio.
///
/// Toma el `context` por consistencia con el resto de helpers de este archivo
/// (y para poder volver a depender de el sin tocar cada llamada).
bool useFlowDesktopShell(BuildContext context) => supportsFlowDesktopShell;

/// Margen lateral del area de contenido: 40px en escritorio (mockup
/// "StreamBeat — Rediseño"), 16px en movil.
double flowContentInset(BuildContext context) =>
    useFlowDesktopShell(context) ? 40 : 16;

/// Hueco reservado al pie de las listas.
///
/// En movil el mini player flota por encima del contenido y hay que dejarle
/// sitio o tapa el ultimo item. En escritorio la barra de reproduccion es una
/// fila mas del shell y no invade la lista, asi que reservar 100px solo deja un
/// vacio al final.
double flowListBottomInset(BuildContext context) =>
    useFlowDesktopShell(context) ? 32 : 100;

/// Ancho maximo de una lista de canciones: en pantallas grandes las filas
/// no se estiran de borde a borde.
const double flowSongListMaxWidth = 860;

/// Margen lateral de una lista de canciones: [minimum] en movil y, en
/// pantallas anchas, lo necesario para centrarla en [flowSongListMaxWidth].
/// Usar como padding del ListView deja la barra de scroll en el borde.
double flowSongListInset(double width, {double minimum = 20}) {
  final centered = (width - flowSongListMaxWidth) / 2;
  return centered > minimum ? centered : minimum;
}
