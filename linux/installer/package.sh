#!/bin/bash
# Empaqueta una compilacion Linux de StreamBeat en un .deb en out/.
set -euo pipefail

edition=${1:?main|radio}
case "$edition" in
  main)
    name="StreamBeat Music"
    pkg="streambeat-music"
    app_id="com.victorflores.streambeatmusic"
    comment="Búsqueda y reproducción de música, además de radio en vivo."
    extra_depends=""
    ;;
  radio)
    name="StreamBeat Radio"
    pkg="streambeat-radio"
    app_id="com.victorflores.streambeat"
    comment="Emisoras en vivo, mapa mundial y favoritos."
    # audioplayers enlaza con GStreamer aunque el sonido salga por libmpv, y
    # Sentry con curl.
    extra_depends=", libgstreamer1.0-0, libgstreamer-plugins-base1.0-0"
    extra_depends+=", libcurl4t64 | libcurl4"
    ;;
  *)
    echo "Edición inválida: $edition" >&2
    exit 1
    ;;
esac

bundle="app/build/linux/x64/release/bundle"
if [[ ! -x "$bundle/flow_music" ]]; then
  echo "No se encontró el binario en $bundle/flow_music" >&2
  exit 1
fi

ver_line=$(grep -m1 -E '^version: [0-9]+\.[0-9]+\.[0-9]+\+[0-9]+' app/pubspec.yaml)
version=$(echo "$ver_line" | sed -E 's/^version: ([0-9]+\.[0-9]+\.[0-9]+)\+.*/\1/')
build=$(echo "$ver_line" | sed -E 's/^version: [0-9]+\.[0-9]+\.[0-9]+\+([0-9]+).*/\1/')

file_stem="$(echo "$name" | tr ' ' '-')-$version-$build-Linux"
stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT

mkdir -p \
  "$stage/DEBIAN" \
  "$stage/opt/$pkg" \
  "$stage/usr/bin" \
  "$stage/usr/share/applications" \
  "$stage/usr/share/icons/hicolor/512x512/apps"

cp -a "$bundle/." "$stage/opt/$pkg/"

cat > "$stage/usr/bin/$pkg" <<EOF
#!/bin/sh
exec "/opt/$pkg/flow_music" "\$@"
EOF
chmod 755 "$stage/usr/bin/$pkg"

icon_src="app/assets/branding/flow_music_icon_rounded_1024.png"
if [[ -f "$icon_src" ]]; then
  cp "$icon_src" "$stage/usr/share/icons/hicolor/512x512/apps/$pkg.png"
fi

cat > "$stage/usr/share/applications/$pkg.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=$name
Comment=$comment
Exec=$pkg %U
Icon=$pkg
Terminal=false
Categories=AudioVideo;Audio;Player;
StartupWMClass=flow_music
X-Application-ID=$app_id
EOF

cat > "$stage/DEBIAN/control" <<EOF
Package: $pkg
Version: $version-$build
Section: sound
Priority: optional
Architecture: amd64
Maintainer: Victor Flores <victorcode1@users.noreply.github.com>
Depends: libgtk-3-0t64 | libgtk-3-0, libmpv2 | libmpv1, libasound2t64 | libasound2, libpulse0, xdg-utils$extra_depends
Description: $name
 $comment
EOF

mkdir -p out
dpkg-deb --root-owner-group --build "$stage" "out/$file_stem.deb"
git -C app rev-parse HEAD > out/commit.txt
sha256sum "out/$file_stem.deb"
