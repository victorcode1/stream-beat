#!/bin/bash
# Instala el .deb en distribuciones recien creadas, que no tienen las librerias
# de compilacion del servidor, y comprueba que no le falte ninguna a la app.
set -euo pipefail

check='
  set -e
  export DEBIAN_FRONTEND=noninteractive
  apt-get update -qq
  apt-get install -y -qq --no-install-recommends /out/*-Linux.deb >/dev/null
  missing=$(ldd /opt/*/flow_music 2>&1 | grep "not found" || true)
  # Los plugins usan las librerias del paquete. La de Java solo la pide jni, que
  # en Linux no se carga.
  plugins=$(LD_LIBRARY_PATH=$(echo /opt/*/lib) ldd /opt/*/lib/*.so 2>&1 |
    grep "not found" | grep -v libjvm || true)
  missing="$missing$plugins"
  ldconfig -p | grep -q "libmpv\.so" || missing="$missing libmpv"
  [ -z "$missing" ] || { echo "$missing" | sort -u; exit 1; }
'

failed=0
for image in ubuntu:22.04 ubuntu:24.04 debian:12 debian:13; do
  if docker run --rm -v "$PWD/out:/out:ro" "$image" sh -c "$check"; then
    echo "$image: OK"
  else
    echo "$image: FALLO"
    failed=1
  fi
done
exit "$failed"
