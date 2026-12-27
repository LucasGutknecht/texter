package editor

import "core:math/rand"
import "core:strings"
import "core:testing"
import "core:unicode/utf8"

@(test)
testar_onde_a_linha_dobra :: proc(t: ^testing.T) {
	conferir_dobras(t, "", 10, "")
	conferir_dobras(t, "curta", 10, "curta")
	conferir_dobras(t, "exatamente", 10, "exatamente")
	conferir_dobras(t, "um dois tres", 10, "um dois |tres")
	conferir_dobras(t, "ação ação ação", 10, "ação ação |ação")

	// O espaço que não coube não empurra a palavra antes dele para baixo.
	conferir_dobras(t, "abc defghi klm", 10, "abc defghi |klm")
	conferir_dobras(t, "abcdefghij ", 10, "abcdefghij |")

	// Só uma palavra maior que a fileira é cortada.
	conferir_dobras(t, "abcdefghijklmno", 10, "abcdefghij|klmno")
	conferir_dobras(t, "ab cdefghijklmnop", 10, "ab |cdefghijkl|mnop")

	conferir_dobras(t, "abc", 1, "a|b|c")
	conferir_dobras(t, "ab", 0, "a|b")
}

@(test)
testar_continuacao_repete_a_indentacao :: proc(t: ^testing.T) {
	conferir_dobras(t, "  abc defghij", 10, "  abc |··defghij")
	conferir_dobras(t, "\tabc defgh", 10, "\tabc |····defgh")
	conferir_dobras(t, "  abcdefghijkl", 10, "  abcdefgh|··ijkl")
	// No máximo a metade da largura, para sobrar lugar para o texto.
	conferir_dobras(t, "        ab cd ef", 10, "        ab |·····cd ef")
}

@(test)
testar_posicao_na_dobra :: proc(t: ^testing.T) {
	texto := transmute([]u8)string("  um dois tres")
	primeira := fileira_da_posicao(texto, 9, 10)
	testing.expect_value(t, primeira.numero, 0)
	testing.expect_value(t, coluna_na_fileira(texto, primeira, 9), 9)

	// A posição da dobra aparece na fileira de baixo, depois do recuo.
	segunda := fileira_da_posicao(texto, 10, 10)
	testing.expect_value(t, segunda.numero, 1)
	testing.expect_value(t, coluna_na_fileira(texto, segunda, 10), 2)

	// Um clique depois do fim da fileira fica nela.
	testing.expect_value(t, posicao_na_fileira(texto, primeira, 50), 9)
	testing.expect_value(t, posicao_na_fileira(texto, segunda, 50), 14)
	testing.expect_value(t, posicao_na_fileira(texto, segunda, 0), 10)
}

@(test)
testar_fuzz_fileiras :: proc(t: ^testing.T) {
	RODADAS :: 5_000
	pedacos := [?]string{"a", " ", "  ", "\t", "ção", "palavra", "umapalavramuitolonga", "\xff", "\xe2\x82", "🙂", "(x, y)"}
	gerador := rand.create(0xF11E1A)
	context.random_generator = rand.default_random_generator(&gerador)

	for _ in 0 ..< RODADAS {
		construtor := strings.builder_make(context.temp_allocator)
		for _ in 0 ..< rand.int_max(30) {
			strings.write_string(&construtor, rand.choice(pedacos[:]))
		}
		conferir_divisao(t, construtor.buf[:], 1 + rand.int_max(40))
		free_all(context.temp_allocator)
	}
}

// As fileiras cobrem a linha sem buracos, cabem na largura, só dobram quando
// precisam e só cortam uma palavra que não caberia inteira.
@(private = "file")
conferir_divisao :: proc(t: ^testing.T, texto: []u8, colunas: int) {
	fim_anterior := 0
	terminou := false
	divisao := dividir_em_fileiras(texto, colunas)
	for fileira in proxima_fileira(&divisao) {
		testing.expect(t, !terminou, "há uma fileira depois da última")
		testing.expect_value(t, fileira.inicio, fim_anterior)
		testing.expect(t, fileira.ultima || fileira.fim > fileira.inicio, "fileira vazia no meio da linha")
		conteudo := texto[fileira.inicio:fileira.fim]
		sem_espacos := strings.trim_right(string(conteudo), " \t")
		testing.expect(t, coluna_na_fileira(texto, fileira, fileira.inicio + len(sem_espacos)) <= colunas, "texto além da borda")
		testing.expect(t, fileira.coluna_inicio == coluna_da_linha(texto, fileira.inicio), "coluna de início errada")
		cortou_palavra := !fileira.ultima && !eh_espaco(texto[fileira.fim - 1])
		testing.expect(t, !cortou_palavra || !strings.contains_any(strings.trim_left(sem_espacos, " \t"), " \t"), "palavra cortada sem precisar")
		if !fileira.ultima {
			seguinte := cortou_palavra ? fim_do_caractere(texto, fileira.fim) : fim_da_palavra(texto, fileira.fim)
			largura := fileira.recuo + coluna_da_linha(texto, seguinte) - fileira.coluna_inicio
			testing.expect(t, seguinte == fileira.fim || largura > colunas, "dobrou antes de precisar")
		}
		conferir_ida_e_volta(t, texto, fileira, colunas)
		fim_anterior = fileira.fim
		terminou = fileira.ultima
	}
	testing.expect(t, terminou && fim_anterior == len(texto), "a linha não foi coberta até o fim")
}

// Cada caractere da fileira volta para a mesma posição a partir da sua coluna na tela.
@(private = "file")
conferir_ida_e_volta :: proc(t: ^testing.T, texto: []u8, fileira: Fileira, colunas: int) {
	for i := fileira.inicio; contem_posicao(fileira, i); {
		coluna := coluna_na_fileira(texto, fileira, i)
		testing.expect_value(t, posicao_na_fileira(texto, fileira, coluna), i)
		testing.expect_value(t, fileira_da_posicao(texto, i, colunas), fileira)
		i = max(fim_do_caractere(texto, i), i + 1)
	}
}

@(private = "file")
fim_do_caractere :: proc(texto: []u8, posicao: int) -> int {
	_, tamanho := utf8.decode_rune_in_bytes(texto[posicao:])
	return posicao + tamanho
}

@(private = "file")
fim_da_palavra :: proc(texto: []u8, posicao: int) -> int {
	tamanho := strings.index_any(string(texto[posicao:]), " \t")
	return tamanho < 0 ? len(texto) : posicao + tamanho
}

@(private = "file")
coluna_da_linha :: proc(texto: []u8, posicao: int) -> (coluna: int) {
	for i := 0; i < posicao; {
		caractere, tamanho := utf8.decode_rune_in_bytes(texto[i:])
		coluna = avancar_coluna(coluna, caractere)
		i += tamanho
	}
	return
}

// `esperado` separa as fileiras com "|" e mostra o recuo em pontos.
@(private = "file")
conferir_dobras :: proc(t: ^testing.T, texto: string, colunas: int, esperado: string, local := #caller_location) {
	construtor := strings.builder_make(context.temp_allocator)
	divisao := dividir_em_fileiras(transmute([]u8)texto, colunas)
	for fileira in proxima_fileira(&divisao) {
		if fileira.numero > 0 {
			strings.write_byte(&construtor, '|')
		}
		for _ in 0 ..< fileira.recuo {
			strings.write_rune(&construtor, '·')
		}
		strings.write_string(&construtor, texto[fileira.inicio:fileira.fim])
	}
	testing.expect_value(t, strings.to_string(construtor), esperado, loc = local)
}
