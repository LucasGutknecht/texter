#!/bin/sh
# Uso: ./build.sh            -> build de desenvolvimento (bin/texter-debug)
#      ./build.sh release    -> build de produção, otimizado para tamanho (bin/texter)
set -eu
cd "$(dirname "$0")"
mkdir -p bin

if [ "${1:-}" = "release" ]; then
	odin build src -out:bin/texter -o:size -vet -strict-style \
		-extra-linker-flags:"-dead_strip"
	strip bin/texter
	ls -lh bin/texter | awk '{print "bin/texter: " $5}'
else
	odin build src -out:bin/texter-debug -debug -vet -strict-style
fi
