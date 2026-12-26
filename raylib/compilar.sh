#!/bin/sh
# Compila bin/raylib/libraylib.a: o raylib só com o que o texter usa, para o
# executável de produção ficar menor. Ele entra apenas no texter: o raylib que vem
# com o Odin, usado pelos outros programas, não é alterado.
# Na primeira vez baixa o código do raylib (cerca de 3 MB); depois não usa a rede.
set -eu
cd "$(dirname "$0")/.."

VERSAO=6.2
COMMIT=02566453880e06bec97f5b8160fa6fe1e98397ca
REPOSITORIO=https://github.com/raysan5/raylib
FONTE=bin/raylib/fonte-$VERSAO
OBJETOS=bin/raylib/objetos

# As declarações do raylib vêm do Odin e têm de ser da versão compilada aqui.
conferir_versao() {
	versao_do_odin=$(sed -n 's/^VERSION *:: *"\(.*\)"$/\1/p' "$(odin root)/vendor/raylib/raylib.odin")
	if [ "$versao_do_odin" != "$VERSAO" ]; then
		echo "raylib/compilar.sh é para o raylib $VERSAO, mas o Odin traz o $versao_do_odin: atualize VERSAO, COMMIT e enxuto.patch" >&2
		exit 1
	fi
}

baixar_codigo() {
	if [ -d "$FONTE" ]; then
		return
	fi
	rm -rf "$FONTE.parcial"
	git -c advice.detachedHead=false clone --quiet --depth 1 --branch "$VERSAO" --filter=blob:none --sparse "$REPOSITORIO" "$FONTE.parcial"
	git -C "$FONTE.parcial" sparse-checkout set src
	mv "$FONTE.parcial" "$FONTE"
}

# Parte sempre do código original: a correção não se aplica duas vezes.
aplicar_correcao() {
	git -C "$FONTE" checkout --quiet --force "$COMMIT"
	git -C "$FONTE" apply "$PWD/raylib/enxuto.patch"
}

# São as opções do Makefile do raylib, com -Oz e -flto no lugar de -O1. O -x é pelo
# rglfw.c, que inclui código Objective-C. Com SUPPORT_SCREEN_CAPTURE, o raylib grava
# uma captura de tela a cada F12, que no texter é "ir para a definição".
compilar() {
	rm -rf "$OBJETOS"
	mkdir -p "$OBJETOS"
	for modulo in rcore rshapes rtextures rtext rglfw; do
		clang -x objective-c -std=gnu99 -Oz -flto -mmacosx-version-min=11.0 -fno-strict-aliasing \
			-DPLATFORM_DESKTOP_GLFW -DGRAPHICS_API_OPENGL_33 -DSUPPORT_SCREEN_CAPTURE=0 \
			-I"$FONTE/src/external/glfw/include" \
			-c "$FONTE/src/$modulo.c" -o "$OBJETOS/$modulo.o"
	done
	libtool -static -o bin/raylib/libraylib.a "$OBJETOS"/*.o
}

conferir_versao
baixar_codigo
aplicar_correcao
compilar
