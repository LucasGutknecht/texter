package editor

import "core:math/rand"
import "core:strings"
import "core:testing"

// Compara com a busca direta no texto inteiro, com a lacuna em posições aleatórias
// (para cobrir ocorrências que a atravessam).
@(test)
testar_busca_igual_a_ingenua :: proc(t: ^testing.T) {
	alfabeto := "abAB\n"
	padroes := [?]string{"a", "ab", "aB", "ba", "a\nb", "bab"}
	for rodada in 0 ..< 300 {
		construtor := strings.builder_make(context.temp_allocator)
		for _ in 0 ..< rand.int_max(60) {
			strings.write_byte(&construtor, alfabeto[rand.int_max(len(alfabeto))])
		}
		texto := strings.to_string(construtor)
		documento, _ := criar_documento(transmute([]u8)texto)
		defer destruir_documento(&documento)
		// Move a lacuna com uma edição que não muda o texto.
		meio := rand.int_max(len(texto) + 1)
		inserir(&documento.buffer, meio, {'x'})
		apagar(&documento.buffer, meio, 1)

		padrao := rand.choice(padroes[:])
		busca := preparar_busca(transmute([]u8)padrao)
		inicio := rand.int_max(len(texto) + 1)

		posicao, achou := buscar_proxima(&documento, busca, inicio)
		esperada, esperado := busca_ingenua(texto, busca, inicio)
		testing.expectf(t, achou == esperado && (!achou || posicao == esperada), "rodada %d: próxima de %q em %q a partir de %d: %d/%v, esperado %d/%v", rodada, padrao, texto, inicio, posicao, achou, esperada, esperado)

		posicao, achou = buscar_anterior(&documento, busca, inicio)
		esperada, esperado = busca_ingenua_anterior(texto, busca, inicio)
		testing.expectf(t, achou == esperado && (!achou || posicao == esperada), "rodada %d: anterior de %q em %q antes de %d: %d/%v, esperado %d/%v", rodada, padrao, texto, inicio, posicao, achou, esperada, esperado)
		free_all(context.temp_allocator)
	}
}

@(test)
testar_smart_case :: proc(t: ^testing.T) {
	testing.expect(t, preparar_busca(transmute([]u8)string("abc")).ignorar_caixa)
	testing.expect(t, !preparar_busca(transmute([]u8)string("aBc")).ignorar_caixa)
}

busca_ingenua :: proc(texto: string, busca: Busca, inicio: int) -> (int, bool) {
	for i in inicio ..< len(texto) {
		if casa_em(texto, busca, i) do return i, true
	}
	for i in 0 ..< inicio {
		if casa_em(texto, busca, i) do return i, true
	}
	return 0, false
}

busca_ingenua_anterior :: proc(texto: string, busca: Busca, fim: int) -> (int, bool) {
	for i := fim - 1; i >= 0; i -= 1 {
		if casa_em(texto, busca, i) do return i, true
	}
	for i := len(texto) - 1; i >= fim; i -= 1 {
		if casa_em(texto, busca, i) do return i, true
	}
	return 0, false
}

casa_em :: proc(texto: string, busca: Busca, i: int) -> bool {
	if i + len(busca.padrao) > len(texto) do return false
	trecho := texto[i:][:len(busca.padrao)]
	if busca.ignorar_caixa {
		return strings.to_lower(trecho, context.temp_allocator) == string(busca.padrao)
	}
	return trecho == string(busca.padrao)
}

// A posição pode ter vindo de um texto maior: outra aba, ou o arquivo antes de recarregar.
@(test)
testar_busca_a_partir_de_depois_do_fim :: proc(t: ^testing.T) {
	documento, _ := criar_documento(transmute([]u8)string("abc abc"))
	defer destruir_documento(&documento)
	// Só falha com texto depois da lacuna, como após uma edição no meio.
	mover_lacuna(&documento.buffer, 2)
	busca := preparar_busca(transmute([]u8)string("abc"))

	posicao, achou := buscar_proxima(&documento, busca, 100)
	testing.expect(t, achou)
	testing.expect_value(t, posicao, 0)
	posicao, achou = buscar_anterior(&documento, busca, 100)
	testing.expect(t, achou)
	testing.expect_value(t, posicao, 4)
	_, achou = buscar_anterior(&documento, preparar_busca(transmute([]u8)string("xyz")), 100)
	testing.expect(t, !achou)
}
