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
	when ODIN_OS != .Windows {
		testing.expect_value(t, os.symlink(juntar(pasta, "src"), juntar(pasta, "atalho")), nil)
	}

	listagem, erro := listar_pasta(pasta)
	defer destruir_listagem(&listagem)
	testing.expect_value(t, erro, nil)
	when ODIN_OS == .Windows {
		testing.expect_value(t, len(listagem.entradas), 3)
		nomes := [?]string{"A.txt", "b.txt", "src"}
		pastas := [?]bool{false, false, true}
		for nome, i in nomes {
			testing.expect_value(t, listagem.entradas[i].nome, nome)
			testing.expect_value(t, listagem.entradas[i].eh_pasta, pastas[i])
		}
		testing.expect_value(t, listagem.entradas[1].tamanho, 1)
	} else {
		testing.expect_value(t, len(listagem.entradas), 4)
		nomes := [?]string{"A.txt", "atalho", "b.txt", "src"}
		pastas := [?]bool{false, true, false, true}
		for nome, i in nomes {
			testing.expect_value(t, listagem.entradas[i].nome, nome)
			testing.expect_value(t, listagem.entradas[i].eh_pasta, pastas[i])
		}
		testing.expect_value(t, listagem.entradas[1].alvo_link, juntar(pasta, "src"))
		testing.expect_value(t, listagem.entradas[2].tamanho, 1)
	}
	testing.expect_value(t, listagem.entradas[0].alvo_link, "")
}

@(test)
testar_listar_pasta_inexistente :: proc(t: ^testing.T) {
	pasta := criar_pasta_teste(t)
	defer os.remove_all(pasta)
	_, erro := listar_pasta(juntar(pasta, "nao-existe"))
	testing.expect_value(t, erro, os.Error(.Not_Exist))
}

@(test)
testar_filtrar_prefixo_antes_de_trecho :: proc(t: ^testing.T) {
	entradas := [?]Entrada_Pasta{{nome = ".git"}, {nome = "Main.odin"}, {nome = "domain.odin"}, {nome = "util.odin"}}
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

when ODIN_OS != .Windows {
	@(test)
	testar_apagar_link_preserva_pasta_alvo :: proc(t: ^testing.T) {
		pasta := criar_pasta_teste(t)
		defer os.remove_all(pasta)
		alvo := juntar(pasta, "alvo")
		testing.expect_value(t, os.make_directory(alvo), nil)
		testing.expect_value(t, os.write_entire_file(juntar(alvo, "dentro.txt"), "x"), nil)
		link := juntar(pasta, "link")
		testing.expect_value(t, os.symlink(alvo, link), nil)

		testing.expect_value(t, apagar_caminho(link), nil)
		testing.expect(t, !existe(link))
		testing.expect(t, existe(juntar(alvo, "dentro.txt")))

		testing.expect_value(t, apagar_caminho(alvo), nil)
		testing.expect(t, !existe(alvo))
	}
}

@(test)
testar_destino_dentro_da_pasta :: proc(t: ^testing.T) {
	pasta := criar_pasta_teste(t)
	defer os.remove_all(pasta)
	testing.expect_value(t, destino_dentro_da_pasta("/x/a.txt", pasta, context.temp_allocator), juntar(pasta, "a.txt"))
	testing.expect_value(t, destino_dentro_da_pasta("/x/a.txt", juntar(pasta, "b.txt"), context.temp_allocator), juntar(pasta, "b.txt"))
}

@(test)
testar_filtrar_por_nome :: proc(t: ^testing.T) {
	entradas := [?]Entrada_Pasta{{nome = ".gitignore"}, {nome = "Main.odin"}, {nome = "domain.odin"}, {nome = "util.c"}}
	visiveis := make([dynamic]int, context.temp_allocator)

	filtrar_por_nome(entradas[:], "", &visiveis)
	testing.expect_value(t, len(visiveis), 4) // sem termo, todas, ocultas inclusive

	filtrar_por_nome(entradas[:], "ODIN", &visiveis)
	testing.expect_value(t, len(visiveis), 2)
	testing.expect_value(t, visiveis[0], 1)
	testing.expect_value(t, visiveis[1], 2)

	filtrar_por_nome(entradas[:], "git", &visiveis)
	testing.expect_value(t, len(visiveis), 1)
	testing.expect_value(t, visiveis[0], 0)
}

when ODIN_OS == .Windows {
	@(test)
	testar_caminho_windows :: proc(t: ^testing.T) {
		testing.expect_value(t, barras_de_caminho(`C:\Users\eu`), "C:/Users/eu")
		pasta, termo := separar_caminho(`C:\Users\eu\arq`)
		testing.expect_value(t, pasta, `C:\Users\eu\`)
		testing.expect_value(t, termo, "arq")
		testing.expect_value(t, subir_pasta("C:/"), "C:/")
		novo, ok := aplicar_atalho_de_pasta("C:/Users//", "C:/Users/eu", context.temp_allocator)
		testing.expect(t, ok)
		testing.expect_value(t, novo, "C:/")
	}
}
