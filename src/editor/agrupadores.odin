package editor

import "core:bytes"
import "core:slice"

// Agrupadores são os parênteses, colchetes e chaves. Os que estão em texto
// literal ou comentário não contam: um "(" numa string não tem par no código.
AGRUPADORES := [?][2]u8{{'(', ')'}, {'[', ']'}, {'{', '}'}}

@(private)
Varredura_Agrupadores :: struct {
	caracteres: [2]u8, // o que abre e o que fecha
	rascunho:   [dynamic]u8,
	tokens:     [dynamic]Token,
	posicoes:   [dynamic]int, // os achados na última linha lida
}

// O agrupador encostado no cursor (o da direita ou, se ele não tem par, o da
// esquerda) e o seu correspondente, até `alcance_linhas` de distância.
par_no_cursor :: proc(documento: ^Documento, alcance_linhas: int) -> (par: [2]int, achou: bool) {
	cursor := documento.cursor.posicao
	for posicao in ([2]int{cursor, cursor - 1}) {
		if correspondente, tem_par := agrupador_correspondente(documento, posicao, alcance_linhas); tem_par {
			return {posicao, correspondente}, true
		}
	}
	return
}

// Só enxerga linhas com o estado do realce já calculado: sem ele não dá para
// saber o que é texto literal ou comentário.
@(private)
agrupador_correspondente :: proc(documento: ^Documento, posicao, alcance_linhas: int) -> (correspondente: int, achou: bool) {
	if posicao < 0 || posicao >= tamanho_texto(documento) {
		return
	}
	origem := byte_em(&documento.buffer, posicao)
	caracteres := caracteres_do_agrupador(origem) or_return
	passo := origem == caracteres[0] ? 1 : -1
	linha_origem := linha_de_posicao(&documento.indice, posicao)
	ultima_linha := documento.realce.linguagem == nil ? total_linhas(&documento.indice) - 1 : documento.realce.valido_ate

	varredura := criar_varredura(caracteres)
	profundidade := 0
	for distancia in 0 ..= alcance_linhas {
		linha := linha_origem + distancia * passo
		if linha < 0 || linha > ultima_linha {
			return
		}
		ler_agrupadores_da_linha(documento, linha, &varredura)
		if linha == linha_origem && !slice.contains(varredura.posicoes[:], posicao) {
			return // está em texto literal ou comentário
		}
		for i in 0 ..< len(varredura.posicoes) {
			candidato := varredura.posicoes[passo > 0 ? i : len(varredura.posicoes) - 1 - i]
			if (candidato - posicao) * passo < 0 {
				continue // na linha de origem, do lado oposto ao da busca
			}
			profundidade += byte_em(&documento.buffer, candidato) == origem ? 1 : -1
			if profundidade == 0 {
				return candidato, true
			}
		}
	}
	return
}

@(private)
caracteres_do_agrupador :: proc(valor: u8) -> (caracteres: [2]u8, ok: bool) {
	for candidatos in AGRUPADORES {
		if valor == candidatos[0] || valor == candidatos[1] {
			return candidatos, true
		}
	}
	return
}

@(private)
criar_varredura :: proc(caracteres: [2]u8) -> Varredura_Agrupadores {
	return {
		caracteres = caracteres,
		rascunho   = make([dynamic]u8, context.temp_allocator),
		tokens     = make([dynamic]Token, context.temp_allocator),
		posicoes   = make([dynamic]int, context.temp_allocator),
	}
}

@(private)
ler_agrupadores_da_linha :: proc(documento: ^Documento, linha: int, varredura: ^Varredura_Agrupadores) {
	clear(&varredura.posicoes)
	abre, fecha := varredura.caracteres[0], varredura.caracteres[1]
	texto := texto_linha(documento, linha, &varredura.rascunho)
	if bytes.index_byte(texto, abre) < 0 && bytes.index_byte(texto, fecha) < 0 {
		return // a maioria das linhas sai aqui, sem o custo de tokenizar
	}
	tokens_da_linha(documento, linha, texto, &varredura.tokens)

	inicio := inicio_linha(&documento.indice, linha)
	proximo_token := 0
	for valor, i in texto {
		if valor != abre && valor != fecha {
			continue
		}
		for proximo_token < len(varredura.tokens) && varredura.tokens[proximo_token].fim <= i {
			proximo_token += 1
		}
		if proximo_token < len(varredura.tokens) && fora_do_codigo(varredura.tokens[proximo_token], i) {
			continue
		}
		append(&varredura.posicoes, inicio + i)
	}
}

@(private)
fora_do_codigo :: proc(token: Token, posicao_na_linha: int) -> bool {
	return token.inicio <= posicao_na_linha && (token.tipo == .Texto_Literal || token.tipo == .Comentario)
}
