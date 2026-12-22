package arquivos

import "core:os"
import "core:testing"

@(test)
testar_ler_local :: proc(t: ^testing.T) {
	local, ok := ler_local("src/main.odin:12:5:	fmt.println(x)")
	testing.expect(t, ok)
	testing.expect_value(t, local, Local{"src/main.odin", 12, 5})

	local, ok = ler_local("a.c:7: int x = 1;")
	testing.expect(t, ok)
	testing.expect_value(t, local, Local{"a.c", 7, 0})

	_, ok = ler_local("  ag: 3 resultados")
	testing.expect(t, !ok)
	_, ok = ler_local("sem dois pontos")
	testing.expect(t, !ok)
}

@(test)
testar_procurar_tags :: proc(t: ^testing.T) {
	conteudo := "!_TAG_FILE_SORTED\t1\t/0=unsorted/\n" +
		"abrir\tsrc/a.odin\t/^abrir :: proc() {$/;\"\tp\n" +
		"abrir\tsrc/b.c\t42;\"\tf\n" +
		"abrir_aba\tsrc/c.odin\t/^abrir_aba :: proc$/;\"\tp\n" +
		"fechar\tsrc/a.odin\t/^fechar :: proc() {$/\n"
	achadas := make([dynamic]Tag, context.temp_allocator)
	procurar_tags(transmute([]u8)conteudo, "abrir", &achadas)
	testing.expect_value(t, len(achadas), 2)
	testing.expect_value(t, achadas[0], Tag{"src/a.odin", "/^abrir :: proc() {$/"})
	testing.expect_value(t, achadas[1], Tag{"src/b.c", "42"})

	procurar_tags(transmute([]u8)conteudo, "fechar", &achadas)
	testing.expect_value(t, len(achadas), 1) // formato do ctags do BSD, sem campos extras
	testing.expect_value(t, achadas[0].endereco, "/^fechar :: proc() {$/")
}

@(test)
testar_linha_do_endereco :: proc(t: ^testing.T) {
	conteudo := transmute([]u8)string("package a\r\n\nabrir :: proc() {\n\tx := a/b\n}\n")
	numero, texto := linha_do_endereco(conteudo, "/^abrir :: proc() {$/")
	testing.expect_value(t, numero, 3)
	testing.expect_value(t, texto, "abrir :: proc() {")
	numero, texto = linha_do_endereco(conteudo, "/^package a$/")
	testing.expect_value(t, numero, 1)
	testing.expect_value(t, texto, "package a") // sem o \r
	numero, _ = linha_do_endereco(conteudo, "/^\tx := a\\/b$/")
	testing.expect_value(t, numero, 4)
	numero, _ = linha_do_endereco(conteudo, "/^abrir/") // sem $: prefixo
	testing.expect_value(t, numero, 3)
	numero, texto = linha_do_endereco(conteudo, "4")
	testing.expect_value(t, numero, 4)
	testing.expect_value(t, texto, "\tx := a/b")
	numero, _ = linha_do_endereco(conteudo, "/^sumiu$/")
	testing.expect_value(t, numero, 0)
}

@(test)
testar_achar_arquivo_tags_sobe_pastas :: proc(t: ^testing.T) {
	pasta := criar_pasta_teste(t)
	defer os.remove_all(pasta)
	funda := juntar(juntar(pasta, "a"), "b")
	testing.expect_value(t, os.make_directory_all(funda), nil)
	testing.expect_value(t, os.write_entire_file(juntar(pasta, "tags"), ""), nil)

	caminho, ok := achar_arquivo_tags(funda)
	testing.expect(t, ok)
	testing.expect_value(t, caminho, juntar(pasta, "tags"))
}

@(test)
testar_achar_programa :: proc(t: ^testing.T) {
	caminho, ok := achar_programa("sh")
	testing.expect(t, ok)
	testing.expect(t, len(caminho) > 0)
	_, ok = achar_programa("programa-que-nao-existe-texter")
	testing.expect(t, !ok)
}
