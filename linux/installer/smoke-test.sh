#!/bin/bash
# Instala el .deb recien creado, abre la app bajo Xvfb, guarda una captura y desinstala.
set -euo pipefail

edition=${1:?main|radio}
case "$edition" in
  main)
    name="StreamBeat Music"
    pkg="streambeat-music"
    app_id="com.victorflores.streambeatmusic"
    ;;
  radio)
    name="StreamBeat Radio"
    pkg="streambeat-radio"
    app_id="com.victorflores.streambeat"
    ;;
  *)
    echo "Edición inválida: $edition" >&2
    exit 1
    ;;
esac

deb=$(find out -maxdepth 1 -name '*-Linux.deb' | head -n1)
[[ -n "$deb" ]] || { echo "No se encontró el .deb en out/" >&2; exit 1; }

sudo apt-get install -y "./$deb"
[[ -x "/usr/bin/$pkg" ]] || { echo "No se instaló /usr/bin/$pkg" >&2; exit 1; }

data="$HOME/.local/share/$app_id"
mkdir -p out

xvfb-run -a -s "-screen 0 1280x800x24" bash -c "
  openbox >/dev/null 2>&1 &
  WM_PID=\$!
  sleep 2
  /usr/bin/$pkg > out/app_stdout.log 2>&1 &
  APP_PID=\$!
  sleep 25
  scrot -z out/captura.png || import -window root out/captura.png
  if ! kill -0 \$APP_PID 2>/dev/null; then
    echo 'La app se cerró sola.' >&2
    cat out/app_stdout.log >&2
    kill \$WM_PID 2>/dev/null || true
    exit 1
  fi
  kill \$APP_PID 2>/dev/null || true
  wait \$APP_PID 2>/dev/null || true
  kill \$WM_PID 2>/dev/null || true
"

if [[ -f "$data/playback_log.txt" ]]; then
  cp "$data/playback_log.txt" out/playback_log.txt
fi

if ! ls "$data"/*.hive >/dev/null 2>&1; then
  echo "Aviso: no se encontraron archivos .hive en $data (contenido:)" >&2
  ls -la "$data" >&2 || true
fi

sudo apt-get remove -y "$pkg"
if [[ -e "/opt/$pkg/flow_music" ]]; then
  echo "La desinstalación dejó el ejecutable en /opt/$pkg/flow_music" >&2
  exit 1
fi
echo "$name se instala, abre y se desinstala correctamente."
