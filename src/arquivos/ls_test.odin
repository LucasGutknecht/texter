package arquivos

import "core:strings"
import "core:testing"

@(test)
testar_formatar_modo :: proc(t: ^testing.T) {
	espaco: [16]u8
	testing.expect_value(t, formatar_modo(0o040755, espaco[:]), "drwxr-xr-x")
	testing.expect_value(t, formatar_modo(0o100644, espaco[:]), "-rw-r--r--")
	testing.expect_value(t, formatar_modo(0o120777, espaco[:]), "lrwxrwxrwx")
	testing.expect_value(t, formatar_modo(0o104755, espaco[:]), "-rwsr-xr-x")
	testing.expect_value(t, formatar_modo(0o041777, espaco[:]), "drwxrwxrwt")
	testing.expect_value(t, formatar_modo(0o101644, espaco[:]), "-rw-r--r-T")
}

@(test)
testar_formatar_tamanho :: proc(t: ^testing.T) {
	espaco: [16]u8
	testing.expect_value(t, formatar_tamanho(0, espaco[:]), "0B")
	testing.expect_value(t, formatar_tamanho(352, espaco[:]), "352B")
	testing.expect_value(t, formatar_tamanho(1434, espaco[:]), "1.4K")
	testing.expect_value(t, formatar_tamanho(8090, espaco[:]), "7.9K")
	testing.expect_value(t, formatar_tamanho(20_480, espaco[:]), "20K")
	testing.expect_value(t, formatar_tamanho(12 * 1024 * 1024, espaco[:]), "12M")
	testing.expect_value(t, formatar_tamanho(1 << 30, espaco[:]), "1.0G")
}

@(test)
testar_escrever_linha_ls :: proc(t: ^testing.T) {
	pasta := Linha_Ls{
		entrada = {nome = "src", modo = 0o040755, links = 7, tamanho = 224},
		dono = "lucas", grupo = "staff",
		data = {2026, 12, 21, 16, 21}, recente = true,
	}
	link := Linha_Ls{
		entrada = {nome = "atalho", alvo_link = "src", modo = 0o120755, links = 1, tamanho = 3},
		dono = "lucas", grupo = "staff",
		data = {2025, 3, 5, 9, 7}, recente = false,
	}
	larguras: Larguras_Ls
	medir_linha_ls(&larguras, pasta)
	medir_linha_ls(&larguras, link)

	construtor := strings.builder_make(context.temp_allocator)
	inicio_nome := escrever_linha_ls(&construtor, pasta, larguras)
	testing.expect_value(t, strings.to_string(construtor), "drwxr-xr-x  7 lucas  staff   224B Dec 21 16:21 src")
	testing.expect_value(t, strings.to_string(construtor)[inicio_nome:], "src")

	strings.builder_reset(&construtor)
	escrever_linha_ls(&construtor, link, larguras)
	testing.expect_value(t, strings.to_string(construtor), "lrwxr-xr-x  1 lucas  staff     3B Mar  5  2025 atalho -> src")
}

@(test)
testar_eh_recente :: proc(t: ^testing.T) {
	agora: i64 = 1_800_000_000
	testing.expect(t, eh_recente(agora - 3600, agora))
	testing.expect(t, !eh_recente(agora - SEIS_MESES_EM_SEGUNDOS, agora))
	testing.expect(t, !eh_recente(agora + 3600, agora)) // no futuro: mostra o ano
}
