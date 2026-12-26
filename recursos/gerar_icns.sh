#!/bin/sh
# Regera recursos/texter.icns a partir de recursos/icone.svg.
# Só é preciso rodar depois de mudar o SVG; o .icns gerado fica versionado,
# para que o build não dependa do Swift. Requer macOS 14+ (NSImage lê SVG).
set -eu
cd "$(dirname "$0")"

temporario=$(mktemp -d)
trap 'rm -rf "$temporario"' EXIT

swiftc -O rasterizar.swift -o "$temporario/rasterizar"
conjunto="$temporario/texter.iconset"
mkdir "$conjunto"
for lado in 16 32 128 256 512; do
	"$temporario/rasterizar" icone.svg "$conjunto/icon_${lado}x${lado}.png" "$lado"
	"$temporario/rasterizar" icone.svg "$conjunto/icon_${lado}x${lado}@2x.png" $((lado * 2))
done
iconutil -c icns "$conjunto" -o texter.icns
python3 recomprimir_icns.py texter.icns
echo "recursos/texter.icns gerado"
