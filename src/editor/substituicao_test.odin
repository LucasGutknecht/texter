package editor

import "core:math/rand"
import "core:strings"
import "core:testing"

// Compara com strings.replace_all, com a lacuna em posições aleatórias, e
// confere que um só desfazer devolve o texto e o cursor.
@(test)
testar_substituir_igual_a_ingenua :: proc(t: ^testing.T) {
	alfabeto := "abA\n"
	padroes := [?]string{"a", "aa", "ab", "a\nb", "\n"}
	novos := [?]string{"", "b", "aba", "x\ny", "\n\n"}
	for rodada in 0 ..< 1_000 {
		construtor := strings.builder_make(context.temp_allocator)
		for _ in 0 ..< rand.int_max(60) {
			strings.write_byte(&construtor, alfabeto[rand.int_max(len(alfabeto))])
		}
		texto := strings.to_string(construtor)
		documento, _ := criar_documento(transmute([]u8)texto)
		defer destruir_documento(&documento)
		mover_lacuna(&documento.buffer, rand.int_max(len(texto) + 1))
		documento.cursor = {posicao = rand.int_max(len(texto) + 1), ancora = rand.int_max(len(texto) + 1)}
		cursor_antes := documento.cursor

		padrao := rand.choice(padroes[:])
		novo := rand.choice(novos[:])
		busca := Busca{padrao = transmute([]u8)padrao}
		esperado, _ := strings.replace_all(texto, padrao, novo, context.temp_allocator)
		quantidade := strings.count(texto, padrao)

		contadas := contar_ocorrencias(&documento, busca)
		trocadas, _ := substituir_ocorrencias(&documento, busca, transmute([]u8)novo)
		testing.expectf(t, contadas == quantidade && trocadas == quantidade, "rodada %d: %q em %q: contou %d e trocou %d, esperado %d", rodada, padrao, texto, contadas, trocadas, quantidade)
		testing.expectf(t, texto_igual(&documento, esperado), "rodada %d: %q por %q em %q", rodada, padrao, novo, texto)
		conferir_indice(t, &documento)

		desfez, _ := desfazer(&documento)
		testing.expectf(t, desfez == (quantidade > 0) && !pode_desfazer(&documento.historico), "rodada %d: não foi um passo só", rodada)
		testing.expectf(t, texto_igual(&documento, texto) && documento.cursor == cursor_antes, "rodada %d: desfazer não voltou ao começo", rodada)
		refazer(&documento)
		testing.expectf(t, texto_igual(&documento, esperado), "rodada %d: refazer divergiu", rodada)
		free_all(context.temp_allocator)
	}
}

// Nos textos, "|" marca o cursor e não faz parte do documento.
@(test)
testar_cursor_apos_substituir :: proc(t: ^testing.T) {
	conferir_troca(t, "x| nome nome", "x| n n")
	conferir_troca(t, "nome |nome nome", "n n| n")
	conferir_troca(t, "nome no|me nome", "n n| n")
	conferir_troca(t, "nome nome| nome", "n n| n")
	conferir_troca(t, "nome nome x|y", "n n x|y")
	conferir_troca(t, "Nome nome_|a", "Nome n_|a") // a grafia tem de ser a mesma
	conferir_troca(t, "outro|", "outro|")
}

conferir_troca :: proc(t: ^testing.T, antes, depois: string, local := #caller_location) {
	documento := documento_com_cursor(antes, nil)
	defer destruir_documento(&documento)
	substituir_ocorrencias(&documento, {padrao = transmute([]u8)string("nome")}, {'n'})
	esperado := documento_com_cursor(depois, nil)
	defer destruir_documento(&esperado)
	testing.expect_value(t, texto_do_documento(&documento), texto_do_documento(&esperado), loc = local)
	testing.expect_value(t, documento.cursor.posicao, esperado.cursor.posicao, loc = local)
	testing.expect(t, !tem_selecao(documento.cursor), loc = local)
}

texto_do_documento :: proc(documento: ^Documento) -> string {
	texto, _ := clonar_intervalo(&documento.buffer, 0, tamanho_texto(documento), context.temp_allocator)
	return string(texto)
}
