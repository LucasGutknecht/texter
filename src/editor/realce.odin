package editor

import "base:runtime"

// Cache do estado do tokenizador no início de cada linha.
//
// estados[:valido_ate + 1] estão corretos. Depois de uma edição, o recálculo
// para assim que, numa linha além do trecho editado, o estado recalculado bate
// com o guardado: dali em diante nada mudou. Sem isso, digitar no topo de um
// arquivo enorme obrigaria a retokenizar tudo abaixo.
Realce :: struct {
	linguagem:  ^Linguagem, // nil: sem realce
	estados:    [dynamic]u32,
	valido_ate: int,
	fim_edicao: int, // última linha editada desde a última convergência; -1 se nenhuma
}

criar_realce :: proc(linguagem: ^Linguagem, total_linhas: int, alocador := context.allocator) -> (realce: Realce, erro: runtime.Allocator_Error) {
	realce.linguagem = linguagem
	realce.estados = make([dynamic]u32, total_linhas, alocador) or_return
	// Nada foi calculado ainda: nenhuma linha pode servir de ponto de convergência.
	realce.fim_edicao = total_linhas - 1
	return
}

destruir_realce :: proc(realce: ^Realce) {
	delete(realce.estados)
}

// Ajusta o cache depois que, a partir da linha `linha`, `removidas` linhas
// sumiram e `inseridas` apareceram.
realce_apos_troca :: proc(realce: ^Realce, linha, removidas, inseridas: int) -> runtime.Allocator_Error {
	if realce.linguagem == nil {
		return nil
	}
	remove_range(&realce.estados, linha + 1, linha + 1 + removidas)
	if inseridas > 0 {
		novas := make([]u32, inseridas, context.temp_allocator) or_return
		inject_at(&realce.estados, linha + 1, ..novas) or_return
	}

	fim_anterior := realce.fim_edicao
	switch {
	case fim_anterior > linha + removidas: fim_anterior += inseridas - removidas
	case fim_anterior >= linha:            fim_anterior = linha + inseridas
	}
	realce.fim_edicao = max(fim_anterior, linha + inseridas)
	realce.valido_ate = min(realce.valido_ate, linha)
	return nil
}

// Calcula estados até `linha_alvo`, processando no máximo `orcamento_linhas`.
// Devolve true quando chegou lá; false pede outra rodada no próximo quadro.
calcular_estados :: proc(documento: ^Documento, linha_alvo, orcamento_linhas: int) -> (completo: bool) {
	realce := &documento.realce
	if realce.linguagem == nil || realce.valido_ate >= linha_alvo {
		return true
	}
	tokens := make([dynamic]Token, context.temp_allocator)
	rascunho := make([dynamic]u8, context.temp_allocator)
	processadas := 0
	for realce.valido_ate < linha_alvo {
		if processadas == orcamento_linhas {
			interromper_calculo(realce)
			return false
		}
		linha := realce.valido_ate
		clear(&tokens)
		proximo := tokenizar_linha(realce.linguagem, texto_linha(documento, linha, &rascunho), realce.estados[linha], &tokens)
		processadas += 1

		if linha + 1 > realce.fim_edicao && proximo == realce.estados[linha + 1] {
			realce.valido_ate = len(realce.estados) - 1
			realce.fim_edicao = -1
			return true
		}
		realce.estados[linha + 1] = proximo
		realce.valido_ate = linha + 1
	}
	interromper_calculo(realce)
	return true
}

// Ao parar no meio, o estado da linha seguinte a valido_ate pode não bater com
// o recém-calculado: a cadeia está quebrada ali. Tratar esse ponto como
// editado impede que uma convergência antes dele valide o resto.
@(private)
interromper_calculo :: proc(realce: ^Realce) {
	if realce.valido_ate == len(realce.estados) - 1 {
		realce.fim_edicao = -1
		return
	}
	realce.fim_edicao = max(realce.fim_edicao, realce.valido_ate)
}

// Tokens de uma linha já com estado calculado (ou o melhor palpite, se ainda não).
tokens_da_linha :: proc(documento: ^Documento, linha: int, texto: []u8, tokens: ^[dynamic]Token) {
	clear(tokens)
	if documento.realce.linguagem == nil {
		return
	}
	tokenizar_linha(documento.realce.linguagem, texto, documento.realce.estados[linha], tokens)
}
