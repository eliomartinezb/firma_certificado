#!/bin/sh
# Compila la app y crea build/firma-movil_<versión>_<arquitectura>.deb (Debian, Ubuntu y derivados).
set -eu
cd "$(dirname "$0")/../.."

arch=$(dpkg --print-architecture)
case "$arch" in
  amd64) dir=x64 ;;
  arm64) dir=arm64 ;;
  *) echo "Arquitectura no admitida: $arch" >&2; exit 1 ;;
esac
version=$(sed -n 's/^version: *\([^+ ]*\).*/\1/p' pubspec.yaml)
id=com.eliomartinezb.punoyletra

flutter build linux --release

root=$(mktemp -d)
trap 'rm -rf "$root"' EXIT
chmod 755 "$root"
mkdir -p "$root/DEBIAN" "$root/opt/firma-movil" "$root/usr/bin"
cp -R "build/linux/$dir/release/bundle/." "$root/opt/firma-movil/"
ln -s /opt/firma-movil/firma_movil "$root/usr/bin/firma-movil"
install -Dm644 linux/packaging/com.eliomartinezb.punoyletra.policy "$root/usr/share/polkit-1/actions/com.eliomartinezb.punoyletra.policy"
install -Dm644 "linux/packaging/$id.desktop" "$root/usr/share/applications/$id.desktop"
for size in 128 256 512; do
  install -Dm644 "macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_$size.png" \
    "$root/usr/share/icons/hicolor/${size}x$size/apps/$id.png"
done
chmod -R u=rwX,go=rX "$root/opt"

cat > "$root/DEBIAN/control" <<CONTROL
Package: firma-movil
Version: $version
Architecture: $arch
Maintainer: Puño y Letra <hello@eliomartinezb.com>
Section: utils
Priority: optional
Depends: libgtk-3-0, libsecret-1-0, polkitd | policykit-1, xdg-desktop-portal
Recommends: gnome-keyring | kwalletmanager
Description: Firma y verifica documentos PDF con certificados .p12
CONTROL

out="build/firma-movil_${version}_$arch.deb"
dpkg-deb --root-owner-group --build "$root" "$out"
echo "Listo: $out"
