package arquivos

import "core:os"
import "core:testing"

@(test)
testar_listar_pasta_ordena_e_marca_pastas :: proc(t: ^testing.T) {
	pasta := criar_pasta_teste(t)
	defer os.remove_all(pasta)
	testing.expect_value(t, os.write_entire_file(juntar(pasta, "b.txt"), "b"), nil)
	testing.expect_value(t, os.write_entire_file(juntar(pasta, "A.txt"), "a"), nil)
	testing.expect_value(t, os.make_directory(juntar(pasta, "src")), nil)
	testing.expect_value(t, os.symlink(juntar(pasta, "src"), juntar(pasta, "atalho")), nil)

	listagem, erro := listar_pasta(pasta)
	defer destruir_listagem(&listagem)
	testing.expect_value(t, erro, nil)
	testing.expect_value(t, len(listagem.entradas), 4)
	esperadas := [?]Entrada_Pasta{{"A.txt", false}, {"atalho", true}, {"b.txt", false}, {"src", true}}
	for esperada, i in esperadas {
		testing.expect_value(t, listagem.entradas[i], esperada)
	}
}

@(test)
testar_listar_pasta_inexistente :: proc(t: ^testing.T) {
	_, erro := listar_pasta("/nao/existe/texter")
	testing.expect_value(t, erro, os.Error(.Not_Exist))
}

@(test)
testar_filtrar_prefixo_antes_de_trecho :: proc(t: ^testing.T) {
	entradas := [?]Entrada_Pasta{{".git", true}, {"Main.odin", false}, {"domain.odin", false}, {"util.odin", false}}
	candidatos := make([dynamic]int, context.temp_allocator)

	filtrar_entradas(entradas[:], "", &candidatos)
	testing.expect_value(t, len(candidatos), 3) // a oculta fica de fora

	filtrar_entradas(entradas[:], "mAi", &candidatos)
	testing.expect_value(t, len(candidatos), 2)
	testing.expect_value(t, candidatos[0], 1) // começa com o termo
	testing.expect_value(t, candidatos[1], 2) // só contém o termo

	filtrar_entradas(entradas[:], ".g", &candidatos)
	testing.expect_value(t, len(candidatos), 1)
	testing.expect_value(t, candidatos[0], 0)

	filtrar_entradas(entradas[:], "nada", &candidatos)
	testing.expect_value(t, len(candidatos), 0)
}

@(test)
testar_separar_caminho :: proc(t: ^testing.T) {
	pasta, termo := separar_caminho("/a/b/ar")
	testing.expect_value(t, pasta, "/a/b/")
	testing.expect_value(t, termo, "ar")
	pasta, termo = separar_caminho("relativo")
	testing.expect_value(t, pasta, "")
	testing.expect_value(t, termo, "relativo")
}

@(test)
testar_atalhos_de_pasta :: proc(t: ^testing.T) {
	novo, ok := aplicar_atalho_de_pasta("/a/b//", "/Users/eu", context.temp_allocator)
	testing.expect(t, ok)
	testing.expect_value(t, novo, "/")
	novo, ok = aplicar_atalho_de_pasta("/a/b/~/", "/Users/eu/", context.temp_allocator)
	testing.expect(t, ok)
	testing.expect_value(t, novo, "/Users/eu/")
	novo, ok = aplicar_atalho_de_pasta("~/", "/Users/eu", context.temp_allocator)
	testing.expect_value(t, novo, "/Users/eu/")
	_, ok = aplicar_atalho_de_pasta("/a/b~/", "/Users/eu", context.temp_allocator)
	testing.expect(t, !ok)
}

@(test)
testar_subir_pasta :: proc(t: ^testing.T) {
	testing.expect_value(t, subir_pasta("/a/b/"), "/a/")
	testing.expect_value(t, subir_pasta("/a/"), "/")
	testing.expect_value(t, subir_pasta("/"), "/")
	testing.expect_value(t, subir_pasta("a/"), "")
}
