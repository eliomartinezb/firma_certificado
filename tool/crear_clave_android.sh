#!/bin/bash
# Crea la clave con la que se firma la app para Google Play, y android/key.properties,
# que Gradle usa para encontrarla. Ninguno de los dos se sube a GitHub.
#
#   tool/crear_clave_android.sh [archivo.jks]
set -euo pipefail
umask 077
cd "$(dirname "$0")/.."
jks=${1:-$HOME/claves/puno-y-letra.jks}
props=android/key.properties
command -v keytool >/dev/null || { echo 'Falta keytool, que viene con Java.' >&2; exit 1; }
for f in "$jks" "$props"; do
  [ ! -e "$f" ] || { echo "Ya existe $f; no se cambia nada." >&2; exit 1; }
done

read -rsp 'Contraseña nueva para la clave (6 caracteres o más): ' KEY_PASS; echo
read -rsp 'Repítala: ' again; echo
[ "$KEY_PASS" = "$again" ] || { echo 'No coinciden.' >&2; exit 1; }
[[ "$KEY_PASS" =~ ^[[:graph:]]{6,}$ ]] || { echo 'Use 6 caracteres o más, sin espacios.' >&2; exit 1; }
export KEY_PASS

mkdir -p "$(dirname "$jks")"
jks="$(cd "$(dirname "$jks")" && pwd)/$(basename "$jks")"
keytool -genkeypair -keystore "$jks" -storetype PKCS12 -alias publicar \
  -keyalg RSA -keysize 4096 -validity 10000 -dname 'CN=Puno y Letra, C=EC' -storepass:env KEY_PASS
escaped=${KEY_PASS//\\/\\\\}
printf 'storeFile=%s\nstorePassword=%s\nkeyAlias=publicar\nkeyPassword=%s\n' \
  "${jks//\\/\\\\}" "$escaped" "$escaped" > "$props"

echo "Clave creada en $jks"
echo 'Guarde una copia de ese archivo y de la contraseña fuera de este computador.'
