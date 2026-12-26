#!/bin/sh
# Uso: ./build.sh            -> build de desenvolvimento (bin/texter-debug)
#      ./build.sh release    -> build de produção, otimizado para tamanho (bin/texter)
#      ./build.sh app        -> build de produção empacotado em bin/texter.app (com ícone)
#      ./build.sh instalar   -> o mesmo que app, copiado para /Applications (aparece no Raycast)
set -eu
cd "$(dirname "$0")"
mkdir -p bin

compilar_release() {
	raylib/compilar.sh
	# Com force_load, o raylib enxuto é ligado antes do que vem com o Odin, que fica de fora.
	odin build src -out:bin/texter -o:size -vet -strict-style \
		-extra-linker-flags:"-dead_strip -Wl,-no_exported_symbols -Wl,-force_load,bin/raylib/libraylib.a"
	strip bin/texter
	ls -lh bin/texter | awk '{print "bin/texter: " $5}'
}

# O macOS só mostra o ícone no Dock para um pacote .app: o GLFW do raylib
# ignora SetWindowIcon nessa plataforma.
empacotar_app() {
	pacote=bin/texter.app
	rm -rf "$pacote"
	mkdir -p "$pacote/Contents/MacOS" "$pacote/Contents/Resources"
	cp bin/texter "$pacote/Contents/MacOS/texter"
	cp recursos/Info.plist "$pacote/Contents/Info.plist"
	cp recursos/texter.icns "$pacote/Contents/Resources/texter.icns"
	echo "$pacote pronto"
}

instalar_app() {
	destino=/Applications/texter.app
	rm -rf "$destino"
	ditto bin/texter.app "$destino"
	# Avisa o Launch Services já, para o Raycast e o Spotlight verem a versão nova.
	/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$destino"
	echo "instalado em $destino"
}

case "${1:-}" in
	release)
		compilar_release
		;;
	app)
		compilar_release
		empacotar_app
		;;
	instalar)
		compilar_release
		empacotar_app
		instalar_app
		;;
	*)
		odin build src -out:bin/texter-debug -debug -vet -strict-style
		;;
esac
