package arquivos

import "core:os"
import "core:testing"

@(test)
testar_ida_e_volta_preserva_bytes :: proc(t: ^testing.T) {
	pasta := criar_pasta_teste(t)
	defer os.remove_all(pasta)
	caminho := juntar(pasta, "a.txt")

	original := "\xEF\xBB\xBFlinha\r\nsem final\xff\x00"
	testing.expect_value(t, os.write_entire_file(caminho, original), nil)
	when ODIN_OS != .Windows {
		os.change_mode(caminho, {.Read_User, .Write_User, .Execute_User})
	}

	lido, erro := ler_arquivo(caminho, 1 << 20, folga_teste)
	defer delete(lido.dados)
	testing.expect_value(t, erro, nil)
	testing.expect(t, lido.binario, "byte nulo marca o arquivo como binário")

	conteudo := lido.dados[:lido.tamanho]
	metade := len(conteudo) / 2
	_, erro = salvar_atomico(caminho, conteudo[:metade], conteudo[metade:])
	testing.expect_value(t, erro, nil)

	gravado, _ := os.read_entire_file(caminho, context.temp_allocator)
	testing.expect_value(t, string(gravado), original)
	info, _ := info_disco(caminho)
	when ODIN_OS != .Windows {
		testing.expect_value(t, info.permissoes, os.Permissions{.Read_User, .Write_User, .Execute_User})
	} else {
		testing.expect_value(t, info.tamanho, i64(len(original)))
	}
	testing.expect_value(t, contar_entradas(pasta), 1) // nenhum temporário sobrou
}

when ODIN_OS != .Windows {
	@(test)
	testar_salvar_segue_link :: proc(t: ^testing.T) {
		pasta := criar_pasta_teste(t)
		defer os.remove_all(pasta)
		alvo := juntar(pasta, "alvo.txt")
		link := juntar(pasta, "link.txt")
		testing.expect_value(t, os.write_entire_file(alvo, "velho"), nil)
		testing.expect_value(t, os.symlink(alvo, link), nil)

		_, erro := salvar_atomico(link, transmute([]u8)string("novo"))
		testing.expect_value(t, erro, nil)

		conteudo, _ := os.read_entire_file(alvo, context.temp_allocator)
		testing.expect_value(t, string(conteudo), "novo")
		estado, _ := os.lstat(link, context.temp_allocator)
		testing.expect_value(t, estado.type, os.File_Type.Symlink)
	}
}

@(test)
testar_arquivo_grande_demais :: proc(t: ^testing.T) {
	pasta := criar_pasta_teste(t)
	defer os.remove_all(pasta)
	caminho := juntar(pasta, "grande.txt")
	testing.expect_value(t, os.write_entire_file(caminho, "0123456789"), nil)

	_, erro := ler_arquivo(caminho, 5, folga_teste)
	testing.expect_value(t, erro, Erro(Erro_Arquivo.Grande_Demais))
}

criar_pasta_teste :: proc(t: ^testing.T) -> string {
	pasta, erro := os.make_directory_temp("", "texter-teste-*", context.temp_allocator)
	if erro != nil {
		testing.fail_now(t, "não foi possível criar a pasta de teste")
	}
	return pasta
}

juntar :: proc(pasta, nome: string) -> string {
	caminho, _ := os.join_path({pasta, nome}, context.temp_allocator)
	return caminho
}

contar_entradas :: proc(pasta: string) -> int {
	entradas, _ := os.read_all_directory_by_path(pasta, context.temp_allocator)
	return len(entradas)
}

folga_teste :: proc(tamanho: int) -> int {
	return 16
}

@(test)
testar_caminho_absoluto_aceita_arquivo_novo :: proc(t: ^testing.T) {
	pasta := criar_pasta_teste(t)
	defer os.remove_all(pasta)
	// A pasta temporária do macOS passa por um link (/var -> /private/var).
	pasta_real, _ := os.get_absolute_path(pasta, context.temp_allocator)
	existente := juntar(pasta, "existe.txt")
	testing.expect_value(t, os.write_entire_file(existente, "x"), nil)

	absoluto, erro := caminho_absoluto(existente, context.temp_allocator)
	testing.expect_value(t, erro, nil)
	testing.expect_value(t, absoluto, juntar(pasta_real, "existe.txt"))

	absoluto, erro = caminho_absoluto(juntar(pasta, "novo.txt"), context.temp_allocator)
	testing.expect_value(t, erro, nil)
	testing.expect_value(t, absoluto, juntar(pasta_real, "novo.txt"))

	_, erro = caminho_absoluto(juntar(pasta, "sem_pasta/novo.txt"), context.temp_allocator)
	testing.expect_value(t, erro, os.Error(.Not_Exist))
}
