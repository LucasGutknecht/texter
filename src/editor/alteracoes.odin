package editor

import "base:runtime"
import "core:encoding/endian"

// Lista das trocas aplicadas ao texto desde a última vez que foi consumida.
// Alimenta o diário de recuperação (e, depois, a sincronização com o LSP).
// As posições de linha são as de antes da troca, como o LSP espera.
Alteracao :: struct {
	posicao:       int,
	removidos:     int,
	inicio_texto:  int, // em Alteracoes.textos
	tamanho_texto: int,
	inicio, fim:   Posicao_Linha,
}

// `coluna_utf16` só é calculada quando o documento pede (Documento.colunas_utf16),
// porque exige percorrer a linha desde o início.
Posicao_Linha :: struct {
	linha, coluna_byte, coluna_utf16: int,
}

Alteracoes :: struct {
	lista:  [dynamic]Alteracao,
	textos: [dynamic]u8,
}

destruir_alteracoes :: proc(alteracoes: ^Alteracoes) {
	delete(alteracoes.lista)
	delete(alteracoes.textos)
}

limpar_alteracoes :: proc(alteracoes: ^Alteracoes) {
	clear(&alteracoes.lista)
	clear(&alteracoes.textos)
}

texto_da_alteracao :: proc(alteracoes: ^Alteracoes, alteracao: Alteracao) -> []u8 {
	return alteracoes.textos[alteracao.inicio_texto:][:alteracao.tamanho_texto]
}

@(private)
registrar_alteracao :: proc(documento: ^Documento, inicio, fim: int, texto: []u8) -> runtime.Allocator_Error {
	alteracoes := &documento.alteracoes
	alteracao := Alteracao{
		posicao       = inicio,
		removidos     = fim - inicio,
		inicio_texto  = len(alteracoes.textos),
		tamanho_texto = len(texto),
		inicio        = posicao_linha(documento, inicio),
		fim           = posicao_linha(documento, fim),
	}
	append(&alteracoes.textos, ..texto) or_return
	append(&alteracoes.lista, alteracao) or_return
	return nil
}

posicao_linha :: proc(documento: ^Documento, posicao: int) -> Posicao_Linha {
	linha := linha_de_posicao(&documento.indice, posicao)
	resultado := Posicao_Linha{linha = linha, coluna_byte = posicao - inicio_linha(&documento.indice, linha)}
	if documento.colunas_utf16 {
		rascunho := make([dynamic]u8, context.temp_allocator)
		resultado.coluna_utf16 = coluna_utf16(texto_linha(documento, linha, &rascunho), resultado.coluna_byte)
	}
	return resultado
}

// Registro no diário: posição, removidos e tamanho (u64, little-endian),
// seguidos dos bytes inseridos.
TAMANHO_CABECALHO_REGISTRO :: 3 * size_of(u64)

// Codifica as alterações a partir da de índice `desde`.
codificar_alteracoes :: proc(alteracoes: ^Alteracoes, saida: ^[dynamic]u8, desde := 0) -> runtime.Allocator_Error {
	for alteracao in alteracoes.lista[desde:] {
		cabecalho: [TAMANHO_CABECALHO_REGISTRO]u8
		endian.unchecked_put_u64le(cabecalho[0:], u64(alteracao.posicao))
		endian.unchecked_put_u64le(cabecalho[8:], u64(alteracao.removidos))
		endian.unchecked_put_u64le(cabecalho[16:], u64(alteracao.tamanho_texto))
		append(saida, ..cabecalho[:]) or_return
		append(saida, ..texto_da_alteracao(alteracoes, alteracao)) or_return
	}
	return nil
}

// Reaplica os registros de um diário sobre o documento. Para no primeiro
// registro incompleto ou incoerente (um diário cortado por uma queda) e diz
// quantos bytes do diário eram válidos.
reproduzir_diario :: proc(documento: ^Documento, dados: []u8) -> (bytes_validos: int, erro: runtime.Allocator_Error) {
	restante := dados
	for len(restante) >= TAMANHO_CABECALHO_REGISTRO {
		posicao := endian.unchecked_get_u64le(restante[0:])
		removidos := endian.unchecked_get_u64le(restante[8:])
		tamanho := endian.unchecked_get_u64le(restante[16:])
		total := u64(tamanho_texto(documento))
		disponivel := u64(len(restante) - TAMANHO_CABECALHO_REGISTRO)
		if posicao > total || removidos > total - posicao || tamanho > disponivel {
			break
		}
		texto := restante[TAMANHO_CABECALHO_REGISTRO:][:tamanho]
		substituir_intervalo(documento, int(posicao), int(posicao + removidos), texto) or_return
		restante = restante[TAMANHO_CABECALHO_REGISTRO + int(tamanho):]
	}
	return len(dados) - len(restante), nil
}
