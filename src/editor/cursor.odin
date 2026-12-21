package editor

import "core:unicode/utf8"

// `ancora` é a outra ponta da seleção; sem seleção, ancora == posicao.
// `coluna_desejada` guarda a coluna visual ao subir/descer por linhas mais
// curtas; SEM_COLUNA_DESEJADA manda recalcular.
Cursor :: struct {
	posicao:         int,
	ancora:          int,
	coluna_desejada: int,
}

SEM_COLUNA_DESEJADA :: -1
TAMANHO_TAB :: 4

Movimento :: enum u8 {
	Esquerda,
	Direita,
	Cima,
	Baixo,
	Palavra_Esquerda,
	Palavra_Direita,
	Inicio_Linha,
	Fim_Linha,
	Inicio_Texto,
	Fim_Texto,
	Pagina_Cima,
	Pagina_Baixo,
}

tem_selecao :: proc(cursor: Cursor) -> bool {
	return cursor.posicao != cursor.ancora
}

selecao :: proc(cursor: Cursor) -> (inicio, fim: int) {
	return min(cursor.posicao, cursor.ancora), max(cursor.posicao, cursor.ancora)
}

// Para onde o cursor vai com o movimento; não altera o documento.
destino_movimento :: proc(documento: ^Documento, movimento: Movimento, linhas_por_pagina: int) -> int {
	posicao := documento.cursor.posicao
	switch movimento {
	case .Esquerda:         return posicao_anterior(documento, posicao)
	case .Direita:          return posicao_seguinte(documento, posicao)
	case .Cima:             return posicao_linhas_acima(documento, -1)
	case .Baixo:            return posicao_linhas_acima(documento, 1)
	case .Pagina_Cima:      return posicao_linhas_acima(documento, -linhas_por_pagina)
	case .Pagina_Baixo:     return posicao_linhas_acima(documento, linhas_por_pagina)
	case .Palavra_Esquerda: return palavra_anterior(documento, posicao)
	case .Palavra_Direita:  return palavra_seguinte(documento, posicao)
	case .Inicio_Linha:     return inicio_inteligente(documento, posicao)
	case .Fim_Linha:        return fim_visivel_linha(documento, linha_de_posicao(&documento.indice, posicao))
	case .Inicio_Texto:     return 0
	case .Fim_Texto:        return tamanho_texto(documento)
	}
	return posicao
}

// Move o cursor e desfaz a seleção.
mover_cursor :: proc(documento: ^Documento, movimento: Movimento, linhas_por_pagina: int) {
	destino := destino_movimento(documento, movimento, linhas_por_pagina)
	manter_coluna(documento, movimento)
	documento.cursor.posicao = destino
	documento.cursor.ancora = destino
}

// Move só a ponta do cursor, estendendo a seleção.
estender_selecao :: proc(documento: ^Documento, movimento: Movimento, linhas_por_pagina: int) {
	destino := destino_movimento(documento, movimento, linhas_por_pagina)
	manter_coluna(documento, movimento)
	documento.cursor.posicao = destino
}

colocar_cursor :: proc(documento: ^Documento, posicao: int) {
	documento.cursor = {posicao = posicao, ancora = posicao, coluna_desejada = SEM_COLUNA_DESEJADA}
}

coluna_visual :: proc(documento: ^Documento, posicao: int) -> int {
	linha := linha_de_posicao(&documento.indice, posicao)
	rascunho := make([dynamic]u8, context.temp_allocator)
	texto := texto_linha(documento, linha, &rascunho)
	limite := min(posicao - inicio_linha(&documento.indice, linha), len(texto))
	coluna := 0
	for i := 0; i < limite; {
		caractere, largura := utf8.decode_rune_in_bytes(texto[i:])
		coluna = avancar_coluna(coluna, caractere)
		i += largura
	}
	return coluna
}

// A posição da linha mais próxima da coluna visual pedida, sem passar dela.
posicao_na_coluna :: proc(documento: ^Documento, linha, coluna_alvo: int) -> int {
	rascunho := make([dynamic]u8, context.temp_allocator)
	texto := texto_linha(documento, linha, &rascunho)
	coluna := 0
	i := 0
	for i < len(texto) {
		caractere, largura := utf8.decode_rune_in_bytes(texto[i:])
		proxima := avancar_coluna(coluna, caractere)
		if proxima > coluna_alvo {
			break
		}
		coluna = proxima
		i += largura
	}
	return inicio_linha(&documento.indice, linha) + i
}

avancar_coluna :: proc(coluna: int, caractere: rune) -> int {
	if caractere == '\t' {
		return coluna + TAMANHO_TAB - coluna % TAMANHO_TAB
	}
	return coluna + 1
}

// Posição do caractere anterior: respeita UTF-8 e trata "\r\n" como um só.
posicao_anterior :: proc(documento: ^Documento, posicao: int) -> int {
	if posicao <= 0 {
		return 0
	}
	buffer := &documento.buffer
	if byte_em(buffer, posicao - 1) == '\n' && posicao >= 2 && byte_em(buffer, posicao - 2) == '\r' {
		return posicao - 2
	}
	candidato := posicao - 1
	for candidato > 0 && posicao - candidato < utf8.UTF_MAX && eh_continuacao(byte_em(buffer, candidato)) {
		candidato -= 1
	}
	// Só aceita o salto se a sequência for válida e terminar exatamente em `posicao`;
	// senão, anda um byte, como o desenho faz com bytes inválidos.
	if largura_caractere_em(documento, candidato) == posicao - candidato {
		return candidato
	}
	return posicao - 1
}

posicao_seguinte :: proc(documento: ^Documento, posicao: int) -> int {
	if posicao >= tamanho_texto(documento) {
		return tamanho_texto(documento)
	}
	buffer := &documento.buffer
	if byte_em(buffer, posicao) == '\r' && posicao + 1 < tamanho_texto(documento) && byte_em(buffer, posicao + 1) == '\n' {
		return posicao + 2
	}
	return posicao + largura_caractere_em(documento, posicao)
}

@(private)
largura_caractere_em :: proc(documento: ^Documento, posicao: int) -> int {
	bytes_lidos: [utf8.UTF_MAX]u8
	quantidade := min(len(bytes_lidos), tamanho_texto(documento) - posicao)
	copiar_intervalo(&documento.buffer, posicao, posicao + quantidade, bytes_lidos[:])
	_, largura := utf8.decode_rune_in_bytes(bytes_lidos[:quantidade])
	return max(largura, 1)
}

@(private)
eh_continuacao :: proc(valor: u8) -> bool {
	return valor & 0xC0 == 0x80
}

@(private)
manter_coluna :: proc(documento: ^Documento, movimento: Movimento) {
	#partial switch movimento {
	case .Cima, .Baixo, .Pagina_Cima, .Pagina_Baixo:
		if documento.cursor.coluna_desejada == SEM_COLUNA_DESEJADA {
			documento.cursor.coluna_desejada = coluna_visual(documento, documento.cursor.posicao)
		}
	case:
		documento.cursor.coluna_desejada = SEM_COLUNA_DESEJADA
	}
}

@(private)
posicao_linhas_acima :: proc(documento: ^Documento, deslocamento: int) -> int {
	linha_atual := linha_de_posicao(&documento.indice, documento.cursor.posicao)
	coluna := documento.cursor.coluna_desejada
	if coluna == SEM_COLUNA_DESEJADA {
		coluna = coluna_visual(documento, documento.cursor.posicao)
	}
	destino := clamp(linha_atual + deslocamento, 0, total_linhas(&documento.indice) - 1)
	if destino == linha_atual {
		return deslocamento < 0 ? 0 : tamanho_texto(documento)
	}
	return posicao_na_coluna(documento, destino, coluna)
}

// Primeiro caractere não branco da linha; se o cursor já está nele, o início da linha.
@(private)
inicio_inteligente :: proc(documento: ^Documento, posicao: int) -> int {
	linha := linha_de_posicao(&documento.indice, posicao)
	inicio := inicio_linha(&documento.indice, linha)
	fim := fim_visivel_linha(documento, linha)
	primeiro := inicio
	for primeiro < fim && eh_espaco(byte_em(&documento.buffer, primeiro)) {
		primeiro += 1
	}
	return posicao == primeiro ? inicio : primeiro
}

Classe_Caractere :: enum u8 {
	Palavra,
	Espaco,
	Quebra,
	Pontuacao,
}

classe_de :: proc(valor: u8) -> Classe_Caractere {
	switch valor {
	case ' ', '\t':                                     return .Espaco
	case '\n', '\r':                                    return .Quebra
	case 'a' ..= 'z', 'A' ..= 'Z', '0' ..= '9', '_', 0x80 ..= 0xFF: return .Palavra
	}
	return .Pontuacao
}

eh_espaco :: proc(valor: u8) -> bool {
	return classe_de(valor) == .Espaco
}

@(private)
palavra_seguinte :: proc(documento: ^Documento, posicao: int) -> int {
	total := tamanho_texto(documento)
	atual := posicao
	for atual < total && eh_espaco(byte_em(&documento.buffer, atual)) {
		atual += 1
	}
	if atual >= total || classe_de(byte_em(&documento.buffer, atual)) == .Quebra {
		return atual == posicao ? posicao_seguinte(documento, atual) : atual
	}
	classe := classe_de(byte_em(&documento.buffer, atual))
	for atual < total && classe_de(byte_em(&documento.buffer, atual)) == classe {
		atual += 1
	}
	return atual
}

@(private)
palavra_anterior :: proc(documento: ^Documento, posicao: int) -> int {
	atual := posicao
	for atual > 0 && eh_espaco(byte_em(&documento.buffer, atual - 1)) {
		atual -= 1
	}
	if atual == 0 || classe_de(byte_em(&documento.buffer, atual - 1)) == .Quebra {
		return atual == posicao ? posicao_anterior(documento, atual) : atual
	}
	classe := classe_de(byte_em(&documento.buffer, atual - 1))
	for atual > 0 && classe_de(byte_em(&documento.buffer, atual - 1)) == classe {
		atual -= 1
	}
	return atual
}

// A palavra (ou sequência de mesma classe) que contém a posição.
limites_palavra :: proc(documento: ^Documento, posicao: int) -> (inicio, fim: int) {
	total := tamanho_texto(documento)
	if total == 0 {
		return 0, 0
	}
	referencia := min(posicao, total - 1)
	classe := classe_de(byte_em(&documento.buffer, referencia))
	if classe == .Quebra {
		return posicao, posicao
	}
	inicio, fim = referencia, referencia
	for inicio > 0 && classe_de(byte_em(&documento.buffer, inicio - 1)) == classe {
		inicio -= 1
	}
	for fim < total && classe_de(byte_em(&documento.buffer, fim)) == classe {
		fim += 1
	}
	return
}

// A linha inteira da posição, incluindo a quebra de linha (se houver).
limites_linha :: proc(documento: ^Documento, posicao: int) -> (inicio, fim: int) {
	linha := linha_de_posicao(&documento.indice, posicao)
	inicio = inicio_linha(&documento.indice, linha)
	if linha + 1 < total_linhas(&documento.indice) {
		return inicio, inicio_linha(&documento.indice, linha + 1)
	}
	return inicio, tamanho_texto(documento)
}
