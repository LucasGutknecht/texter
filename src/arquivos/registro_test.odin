package arquivos

import "core:os"
import "core:strings"
import "core:testing"

// "[WARN ] --- " mais "[AAAA-MM-DD HH:MM:SS] ".
TAMANHO_CABECALHO_REGISTRO :: 12 + 22

@(test)
testar_registro_grava_no_formato_do_core_log :: proc(t: ^testing.T) {
	pasta := criar_pasta_teste(t)
	defer os.remove_all(pasta)
	caminho := juntar(pasta, NOME_REGISTRO)
	arquivo, erro := os.open(caminho, {.Write, .Create}, {.Read_User, .Write_User})
	testing.expect_value(t, erro, nil)

	longo := strings.repeat("x", 2 * TAMANHO_MAXIMO_LINHA_REGISTRO, context.temp_allocator)
	gravar_no_registro(arquivo, .Warning, "curto", {})
	gravar_no_registro(arquivo, .Info, longo, {})
	os.close(arquivo)

	conteudo, _ := os.read_entire_file(caminho, context.temp_allocator)
	linhas := strings.split_after(string(conteudo), "\n", context.temp_allocator)
	testing.expect_value(t, len(linhas), 3) // a última é o vazio depois do "\n" final
	curta := linhas[0]
	testing.expect(t, strings.has_prefix(curta, "[WARN ] --- ["), curta)
	testing.expect_value(t, curta[TAMANHO_CABECALHO_REGISTRO - 2:], "] curto\n")
	testing.expect_value(t, len(curta), TAMANHO_CABECALHO_REGISTRO + len("curto\n"))

	cortada := linhas[1]
	testing.expect(t, strings.has_prefix(cortada, "[INFO ] --- ["), cortada[:TAMANHO_CABECALHO_REGISTRO])
	testing.expect_value(t, len(cortada), TAMANHO_MAXIMO_LINHA_REGISTRO)
	testing.expect_value(t, cortada[len(cortada) - 1], '\n')
}
