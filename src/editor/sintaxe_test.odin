package editor

import "core:fmt"
import "core:math/rand"
import "core:testing"

@(test)
testar_tokens_odin :: proc(t: ^testing.T) {
	odin := linguagem_da_extensao("odin")
	tokens := make([dynamic]Token, context.temp_allocator)

	texto := `x := proc() -> int { return 0x1F } // fim`
	estado := tokenizar_linha(odin, transmute([]u8)texto, ESTADO_INICIAL, &tokens)
	testing.expect_value(t, estado, ESTADO_INICIAL)
	testing.expect(t, tem_token(tokens[:], texto, "proc", .Palavra_Chave))
	testing.expect(t, tem_token(tokens[:], texto, "int", .Tipo))
	testing.expect(t, tem_token(tokens[:], texto, "0x1F", .Numero))
	testing.expect(t, tem_token(tokens[:], texto, "// fim", .Comentario))
}

@(test)
testar_comentario_aninhado_atravessa_linhas :: proc(t: ^testing.T) {
	odin := linguagem_da_extensao("odin")
	tokens := make([dynamic]Token, context.temp_allocator)

	estado := tokenizar_linha(odin, transmute([]u8)string("a /* um /* dois */"), ESTADO_INICIAL, &tokens)
	testing.expect_value(t, estado & MASCARA_PROFUNDIDADE, 1)
	clear(&tokens)
	estado = tokenizar_linha(odin, transmute([]u8)string("ainda */ b"), estado, &tokens)
	testing.expect_value(t, estado, ESTADO_INICIAL)
	testing.expect(t, tem_token(tokens[:], "ainda */ b", "ainda */", .Comentario))
}

@(test)
testar_string_crua_atravessa_linhas :: proc(t: ^testing.T) {
	odin := linguagem_da_extensao("odin")
	tokens := make([dynamic]Token, context.temp_allocator)

	estado := tokenizar_linha(odin, transmute([]u8)string("s := `abc // não é comentário"), ESTADO_INICIAL, &tokens)
	testing.expect(t, estado & ESTADO_MULTILINHA != 0)
	clear(&tokens)
	estado = tokenizar_linha(odin, transmute([]u8)string("fim` + \"x\\\"y\""), estado, &tokens)
	testing.expect_value(t, estado, ESTADO_INICIAL)
	testing.expect(t, tem_token(tokens[:], "fim` + \"x\\\"y\"", "\"x\\\"y\"", .Texto_Literal))
}

// O cache com convergência antecipada tem de dar sempre o mesmo resultado que
// recalcular tudo do zero.
@(test)
testar_cache_realce_igual_recalculo :: proc(t: ^testing.T) {
	// Usa a semente do executor de testes, que a mostra se algo falhar.
	pedacos := [?]string{"/*", "*/", "`", "\n", "x", "// c\n", "\"s\"", "\n\n"}

	documento, _ := criar_documento(transmute([]u8)string("a\n/* b */\nc `d`\n"))
	defer destruir_documento(&documento)
	definir_linguagem(&documento, linguagem_da_extensao("odin"))

	for passo in 0 ..< 2_000 {
		tamanho := tamanho_texto(&documento)
		inicio := rand.int_max(tamanho + 1)
		fim := inicio + rand.int_max(min(tamanho - inicio, 4) + 1)
		substituir_intervalo(&documento, inicio, fim, transmute([]u8)rand.choice(pedacos[:]))

		// Às vezes calcula só um pedaço, como a tela faria.
		alvo := rand.int_max(total_linhas(&documento.indice))
		for !calcular_estados(&documento, alvo, 3) {}

		if passo % 10 == 0 {
			ultima := total_linhas(&documento.indice) - 1
			for !calcular_estados(&documento, ultima, 1 << 30) {}
			conferir_estados(t, &documento)
		}
		free_all(context.temp_allocator)
	}
}

conferir_estados :: proc(t: ^testing.T, documento: ^Documento) {
	tokens := make([dynamic]Token, context.temp_allocator)
	rascunho := make([dynamic]u8, context.temp_allocator)
	testing.expect_value(t, len(documento.realce.estados), total_linhas(&documento.indice))
	estado := ESTADO_INICIAL
	for linha in 0 ..< total_linhas(&documento.indice) {
		if documento.realce.estados[linha] != estado {
			testing.fail_now(t, fmt.tprintf("linha %d: cache %x, recalculado %x (valido_ate %d, fim_edicao %d, total %d)", linha, documento.realce.estados[linha], estado, documento.realce.valido_ate, documento.realce.fim_edicao, total_linhas(&documento.indice)))
		}
		clear(&tokens)
		estado = tokenizar_linha(documento.realce.linguagem, texto_linha(documento, linha, &rascunho), estado, &tokens)
	}
}

tem_token :: proc(tokens: []Token, texto: string, trecho: string, tipo: Tipo_Token) -> bool {
	for token in tokens {
		if texto[token.inicio:token.fim] == trecho && token.tipo == tipo {
			return true
		}
	}
	return false
}
