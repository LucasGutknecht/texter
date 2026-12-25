package editor

import "core:bytes"

// Busca literal. Sem letras maiúsculas no padrão, ignora maiúsculas/minúsculas
// (ASCII); com alguma, diferencia ("smart case").
Busca :: struct {
	padrao:        []u8,
	ignorar_caixa: bool,
}

preparar_busca :: proc(padrao: []u8) -> Busca {
	for valor in padrao {
		if 'A' <= valor && valor <= 'Z' {
			return {padrao, false}
		}
	}
	return {padrao, true}
}

// Primeira ocorrência a partir de `inicio`; se não houver, volta ao começo do texto.
buscar_proxima :: proc(documento: ^Documento, busca: Busca, inicio: int) -> (posicao: int, achou: bool) {
	if len(busca.padrao) == 0 {
		return 0, false
	}
	total := tamanho_texto(documento)
	partida := min(inicio, total) // pode ter vindo de um texto maior
	if posicao, achou = buscar_no_intervalo(documento, busca, partida, total); achou {
		return
	}
	return buscar_no_intervalo(documento, busca, 0, min(partida + len(busca.padrao) - 1, total))
}

// Última ocorrência que começa antes de `fim`; se não houver, volta do fim do texto.
buscar_anterior :: proc(documento: ^Documento, busca: Busca, fim: int) -> (posicao: int, achou: bool) {
	if len(busca.padrao) == 0 {
		return 0, false
	}
	total := tamanho_texto(documento)
	partida := min(fim, total)
	if posicao, achou = buscar_ultima_no_intervalo(documento, busca, 0, min(partida + len(busca.padrao) - 1, total)); achou {
		return
	}
	return buscar_ultima_no_intervalo(documento, busca, partida, total)
}

// Primeira ocorrência inteiramente dentro de [inicio, fim). Procura na parte
// antes da lacuna, depois numa janela pequena em volta dela (ocorrências que a
// atravessam) e por fim na parte depois dela.
buscar_no_intervalo :: proc(documento: ^Documento, busca: Busca, inicio, fim: int) -> (posicao: int, achou: bool) {
	antes, depois := metades(&documento.buffer)
	corte := len(antes)
	m := len(busca.padrao)

	if inicio < corte {
		if i := indice_em(antes[inicio:min(fim, corte)], busca); i >= 0 {
			return inicio + i, true
		}
	}
	janela_inicio := max(inicio, corte - m + 1)
	janela_fim := min(fim, corte + m - 1)
	if janela_inicio < corte && corte < janela_fim {
		janela := janela_da_lacuna(documento, janela_inicio, janela_fim)
		if i := indice_em(janela, busca); i >= 0 {
			return janela_inicio + i, true
		}
	}
	if fim > corte {
		desde := max(inicio, corte)
		if i := indice_em(depois[desde - corte:fim - corte], busca); i >= 0 {
			return desde + i, true
		}
	}
	return 0, false
}

buscar_ultima_no_intervalo :: proc(documento: ^Documento, busca: Busca, inicio, fim: int) -> (posicao: int, achou: bool) {
	antes, depois := metades(&documento.buffer)
	corte := len(antes)
	m := len(busca.padrao)

	if fim > corte {
		desde := max(inicio, corte)
		if i := ultimo_indice_em(depois[desde - corte:fim - corte], busca); i >= 0 {
			return desde + i, true
		}
	}
	janela_inicio := max(inicio, corte - m + 1)
	janela_fim := min(fim, corte + m - 1)
	if janela_inicio < corte && corte < janela_fim {
		janela := janela_da_lacuna(documento, janela_inicio, janela_fim)
		if i := ultimo_indice_em(janela, busca); i >= 0 {
			return janela_inicio + i, true
		}
	}
	if inicio < corte {
		if i := ultimo_indice_em(antes[inicio:min(fim, corte)], busca); i >= 0 {
			return inicio + i, true
		}
	}
	return 0, false
}

// Ocorrências dentro de um trecho contíguo (uma linha da tela, por exemplo).
indice_em :: proc(texto: []u8, busca: Busca) -> int {
	if !busca.ignorar_caixa {
		return bytes.index(texto, busca.padrao)
	}
	m := len(busca.padrao)
	for i := 0; i + m <= len(texto); i += 1 {
		if igual_sem_caixa(texto[i:][:m], busca.padrao) {
			return i
		}
	}
	return -1
}

ultimo_indice_em :: proc(texto: []u8, busca: Busca) -> int {
	if !busca.ignorar_caixa {
		return bytes.last_index(texto, busca.padrao)
	}
	m := len(busca.padrao)
	for i := len(texto) - m; i >= 0; i -= 1 {
		if igual_sem_caixa(texto[i:][:m], busca.padrao) {
			return i
		}
	}
	return -1
}

@(private)
janela_da_lacuna :: proc(documento: ^Documento, inicio, fim: int) -> []u8 {
	janela := make([]u8, fim - inicio, context.temp_allocator)
	copiar_intervalo(&documento.buffer, inicio, fim, janela)
	return janela
}

@(private)
igual_sem_caixa :: proc(texto, padrao_minusculo: []u8) -> bool {
	for valor, i in texto {
		minuscula := valor
		if 'A' <= valor && valor <= 'Z' {
			minuscula += 'a' - 'A'
		}
		if minuscula != padrao_minusculo[i] {
			return false
		}
	}
	return true
}
