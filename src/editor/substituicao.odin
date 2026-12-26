package editor

import "base:runtime"

// Quantas ocorrências há no texto, sem contar as que se sobrepõem.
contar_ocorrencias :: proc(documento: ^Documento, busca: Busca) -> int {
	total := tamanho_texto(documento)
	quantidade := 0
	posicao, achou := buscar_no_intervalo(documento, busca, 0, total)
	for achou {
		quantidade += 1
		posicao, achou = buscar_no_intervalo(documento, busca, posicao + len(busca.padrao), total)
	}
	return quantidade
}

// Troca todas as ocorrências por `texto` numa operação só, da primeira à
// última: um passo de desfazer, e o índice de linhas é ajustado uma vez em vez
// de uma por ocorrência. O cursor fica junto do trecho em que estava.
substituir_ocorrencias :: proc(documento: ^Documento, busca: Busca, texto: []u8) -> (trocadas: int, erro: runtime.Allocator_Error) {
	total := tamanho_texto(documento)
	primeira, achou := buscar_no_intervalo(documento, busca, 0, total)
	if !achou {
		return 0, nil
	}
	cursor, _ := selecao(documento.cursor)
	novo_cursor := cursor
	novo: [dynamic]u8
	defer delete(novo)

	copiado := primeira // o texto original antes daqui já está em `novo`
	for posicao := primeira; achou; posicao, achou = buscar_no_intervalo(documento, busca, copiado, total) {
		tamanho := len(novo)
		resize(&novo, tamanho + posicao - copiado) or_return
		copiar_intervalo(&documento.buffer, copiado, posicao, novo[tamanho:])
		append(&novo, ..texto) or_return
		copiado = posicao + len(busca.padrao)
		if posicao <= cursor {
			novo_cursor = primeira + len(novo) + max(cursor - copiado, 0)
		}
		trocadas += 1
	}

	fechar_grupo(&documento.historico)
	substituir_intervalo(documento, primeira, copiado, novo[:]) or_return
	colocar_cursor(documento, novo_cursor)
	return trocadas, nil
}
