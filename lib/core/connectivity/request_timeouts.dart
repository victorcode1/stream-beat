/// Limites para que una conexion muerta (tunel, cambio de red) no deje una
/// peticion esperando para siempre. Son holgados: una red lenta que responde
/// no debe cortarse.
library;

/// Respuestas pequeñas: datos de un video, busquedas o enlaces.
const requestTimeout = Duration(seconds: 12);

/// youtube_explode baja la pagina completa del video antes de responder.
const youtubePageTimeout = Duration(seconds: 25);

/// Tiempo sin recibir ni un byte dentro de una descarga en curso.
const downloadIdleTimeout = Duration(seconds: 30);
