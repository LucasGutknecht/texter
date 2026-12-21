package editor

import "core:math/rand"
import "core:strings"
import "core:testing"
import "core:unicode/utf8"

@(test)
testar_desfazer_tudo_restaura_original :: proc(t: ^testing.T) {
	original := "início\r\ndo texto\n\xff fim"
	gerador := rand.create(42)
	context.random_generator = rand.default_random_generator(&gerador)

	documento, _ := criar_documento(transmute([]u8)original)
	defer destruir_documento(&documento)
	for _ in 0 ..< 3_000 {
		editar_aleatoriamente(&documento)
		if rand.int_max(4) == 0 {
			fechar_grupo(&documento.historico)
		}
	}
	final := texto_completo(&documento)

	for pode_desfazer(&documento.historico) {
		desfazer(&documento)
	}
	testing.expect(t, texto_igual(&documento, original), "desfazer tudo não voltou ao original")
	testing.expect(t, !modificado(&documento))
	conferir_indice(t, &documento)

	for pode_refazer(&documento.historico) {
		refazer(&documento)
	}
	testing.expect(t, texto_igual(&documento, final), "refazer tudo não voltou ao final")
	conferir_indice(t, &documento)
}

// Edições, desfazer e refazer misturados, comparados com a lista de estados
// esperada. Cada edição fecha o grupo antes, para que um passo = uma edição.
@(test)
testar_fuzz_historico :: proc(t: ^testing.T) {
	gerador := rand.create(7)
	context.random_generator = rand.default_random_generator(&gerador)

	documento, _ := criar_documento(transmute([]u8)string("abc\ndef"))
	defer destruir_documento(&documento)
	estados := make([dynamic]string)
	defer {
		for estado in estados do delete(estado)
		delete(estados)
	}
	append(&estados, strings.clone("abc\ndef"))
	atual := 0

	for _ in 0 ..< 5_000 {
		switch rand.int_max(5) {
		case 0:
			desfez, _ := desfazer(&documento)
			testing.expect_value(t, desfez, atual > 0)
			atual = max(atual - 1, 0)
		case 1:
			refez, _ := refazer(&documento)
			testing.expect_value(t, refez, atual < len(estados) - 1)
			atual = min(atual + 1, len(estados) - 1)
		case:
			fechar_grupo(&documento.historico)
			if !editar_aleatoriamente(&documento) {
				continue
			}
			for len(estados) > atual + 1 {
				delete(pop(&estados))
			}
			append(&estados, texto_completo(&documento, context.allocator))
			atual += 1
		}
		if !texto_igual(&documento, estados[atual]) {
			testing.fail_now(t, "texto divergiu do estado esperado")
		}
		free_all(context.temp_allocator)
	}
	conferir_indice(t, &documento)
}

@(test)
testar_agrupamento_digitacao :: proc(t: ^testing.T) {
	documento, _ := criar_documento(nil)
	defer destruir_documento(&documento)

	for caractere in "olá" {
		digitar_no_cursor(&documento, caractere)
	}
	fechar_grupo(&documento.historico)
	digitar_no_cursor(&documento, '!')
	testing.expect(t, texto_igual(&documento, "olá!"))

	desfazer(&documento)
	testing.expect(t, texto_igual(&documento, "olá"))
	desfazer(&documento)
	testing.expect(t, texto_igual(&documento, ""))
	testing.expect(t, !pode_desfazer(&documento.historico))
}

@(test)
testar_limite_memoria_historico :: proc(t: ^testing.T) {
	documento, _ := criar_documento(nil)
	defer destruir_documento(&documento)
	documento.historico.limite_bytes = 64

	for i in 0 ..< 200 {
		fechar_grupo(&documento.historico)
		digitar_no_cursor(&documento, rune('a' + i % 26))
	}
	testing.expect(t, len(documento.historico.textos) <= 64, "histórico passou do limite")
	testing.expect(t, modificado(&documento))

	for pode_desfazer(&documento.historico) {
		desfazer(&documento)
	}
	// O que sobrou para desfazer é só o fim; o texto continua consistente.
	testing.expect(t, tamanho_texto(&documento) > 0)
	testing.expect(t, modificado(&documento), "estado sem desfazer completo não pode parecer salvo")
	conferir_indice(t, &documento)
}

@(test)
testar_marca_salva :: proc(t: ^testing.T) {
	documento, _ := criar_documento(nil)
	defer destruir_documento(&documento)

	digitar_no_cursor(&documento, 'a')
	marcar_salvo(&documento.historico)
	testing.expect(t, !modificado(&documento))
	digitar_no_cursor(&documento, 'b')
	testing.expect(t, modificado(&documento))
	desfazer(&documento)
	testing.expect(t, !modificado(&documento))

	// Desfazer até antes do salvo e editar de novo: o salvo não é mais alcançável.
	desfazer(&documento)
	fechar_grupo(&documento.historico)
	digitar_no_cursor(&documento, 'c')
	testing.expect(t, modificado(&documento))
}

@(test)
testar_normalizar_quebras :: proc(t: ^testing.T) {
	crlf, _ := normalizar_quebras(transmute([]u8)string("a\nb\r\nc"), .CRLF, context.temp_allocator)
	testing.expect_value(t, string(crlf), "a\r\nb\r\nc")
	lf, _ := normalizar_quebras(transmute([]u8)string("a\nb\r\nc"), .LF, context.temp_allocator)
	testing.expect_value(t, string(lf), "a\nb\nc")
}

// Devolve false quando sorteou uma edição vazia, que não muda nada.
editar_aleatoriamente :: proc(documento: ^Documento) -> bool {
	pedacos := [?]string{"x", "\n", "\r\n", "ção", "palavra ", ""}
	tamanho := tamanho_texto(documento)
	inicio := rand.int_max(tamanho + 1)
	fim := inicio + rand.int_max(min(tamanho - inicio, 6) + 1)
	texto := transmute([]u8)rand.choice(pedacos[:])
	documento.cursor = {posicao = fim, ancora = inicio, coluna_desejada = SEM_COLUNA_DESEJADA}
	if inicio == fim && len(texto) == 0 {
		return false
	}
	substituir_intervalo(documento, inicio, fim, texto)
	return true
}

digitar_no_cursor :: proc(documento: ^Documento, caractere: rune) {
	bytes, tamanho := utf8.encode_rune(caractere)
	posicao := documento.cursor.posicao
	substituir_intervalo(documento, posicao, posicao, bytes[:tamanho])
	colocar_cursor(documento, posicao + tamanho)
}

texto_completo :: proc(documento: ^Documento, alocador := context.temp_allocator) -> string {
	texto, _ := clonar_intervalo(&documento.buffer, 0, tamanho_texto(documento), alocador)
	return string(texto)
}
