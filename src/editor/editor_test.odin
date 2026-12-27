package editor

import "core:math/rand"
import "core:slice"
import "core:testing"

@(test)
testar_insercao_e_remocao :: proc(t: ^testing.T) {
	documento, _ := criar_documento(transmute([]u8)string("abc\ndef"))
	defer destruir_documento(&documento)

	substituir_intervalo(&documento, 3, 3, transmute([]u8)string("X\nY"))
	testing.expect(t, texto_igual(&documento, "abcX\nY\ndef"))
	testing.expect_value(t, total_linhas(&documento.indice), 3)

	substituir_intervalo(&documento, 2, 7, nil)
	testing.expect(t, texto_igual(&documento, "abdef"))
	testing.expect_value(t, total_linhas(&documento.indice), 1)
}

// Operações aleatórias comparadas com um modelo simples ([dynamic]u8 + índice
// reconstruído do zero a cada passo).
@(test)
testar_fuzz_buffer_e_indice :: proc(t: ^testing.T) {
	PASSOS :: 20_000
	pedacos := [?]string{"a", "\n", "\r\n", "ção", "\t", "xyz\nw", "\xff", "🙂", ""}

	gerador := rand.create(0xC0FFEE)
	context.random_generator = rand.default_random_generator(&gerador)

	documento, _ := criar_documento(nil)
	defer destruir_documento(&documento)
	modelo := make([dynamic]u8)
	defer delete(modelo)

	for passo in 0 ..< PASSOS {
		tamanho := len(modelo)
		inicio := rand.int_max(tamanho + 1)
		fim := inicio + rand.int_max(min(tamanho - inicio, 8) + 1)
		texto := transmute([]u8)rand.choice(pedacos[:])
		if rand.int_max(3) == 0 {
			texto = nil
		}

		substituir_intervalo(&documento, inicio, fim, texto)
		remove_range(&modelo, inicio, fim)
		inject_at(&modelo, inicio, ..texto)

		if !texto_igual(&documento, string(modelo[:])) {
			testing.fail_now(t, "texto divergiu do modelo")
		}
		if passo % 97 == 0 || passo == PASSOS - 1 {
			conferir_indice(t, &documento)
		}
		free_all(context.temp_allocator)
	}
}

@(test)
testar_movimento_crlf_e_utf8 :: proc(t: ^testing.T) {
	documento, _ := criar_documento(transmute([]u8)string("aç\r\n\xffb"))
	defer destruir_documento(&documento)

	testing.expect_value(t, posicao_seguinte(&documento, 1), 3) // "ç" tem 2 bytes
	testing.expect_value(t, posicao_seguinte(&documento, 3), 5) // "\r\n" é um caractere só
	testing.expect_value(t, posicao_seguinte(&documento, 5), 6) // byte inválido anda 1
	testing.expect_value(t, posicao_anterior(&documento, 5), 3)
	testing.expect_value(t, posicao_anterior(&documento, 3), 1)
	testing.expect_value(t, posicao_anterior(&documento, 6), 5)
	testing.expect_value(t, fim_visivel_linha(&documento, 0), 3)
	testing.expect_value(t, documento.final_de_linha, Final_De_Linha.CRLF)
}

@(test)
testar_colunas_com_tab :: proc(t: ^testing.T) {
	documento, _ := criar_documento(transmute([]u8)string("\tab\n"))
	defer destruir_documento(&documento)
	vista := Vista{documento = &documento, colunas = 80, fileiras = 10}

	testing.expect_value(t, coluna_visual(&documento, 1), TAMANHO_TAB)
	testing.expect_value(t, posicao_na_tela(vista, {linha = 0}, TAMANHO_TAB + 1), 2)
	testing.expect_value(t, posicao_na_tela(vista, {linha = 0}, 2), 0)
	testing.expect_value(t, posicao_na_tela(vista, {linha = 1}, 50), 4)
}

@(test)
testar_movimento_vertical_mantem_coluna :: proc(t: ^testing.T) {
	documento, _ := criar_documento(transmute([]u8)string("abcdef\nab\nabcdef"))
	defer destruir_documento(&documento)
	vista := Vista{documento = &documento, colunas = 80, fileiras = 10}

	colocar_cursor(&documento, 5)
	mover_cursor(vista, .Baixo)
	testing.expect_value(t, documento.cursor.posicao, 9)
	mover_cursor(vista, .Baixo)
	testing.expect_value(t, documento.cursor.posicao, 15)
}

texto_igual :: proc(documento: ^Documento, esperado: string) -> bool {
	antes, depois := metades(&documento.buffer)
	if len(antes) + len(depois) != len(esperado) {
		return false
	}
	return string(antes) == esperado[:len(antes)] && string(depois) == esperado[len(antes):]
}

conferir_indice :: proc(t: ^testing.T, documento: ^Documento) {
	esperado, _ := criar_indice(&documento.buffer, context.temp_allocator)
	if !slice.equal(esperado.inicios[:], documento.indice.inicios[:]) {
		testing.fail_now(t, "índice de linhas divergiu da reconstrução")
	}
}
