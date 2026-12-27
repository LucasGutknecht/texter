package editor

import "core:unicode/utf8"

// Uma linha mais larga que a janela aparece dobrada em fileiras. A dobra só
// existe na tela: o texto e a numeração das linhas não mudam.
Fileira :: struct {
	numero:        int, // na linha, a partir de 0
	inicio, fim:   int, // em bytes, a partir do início da linha
	coluna_inicio: int, // coluna visual da linha, contada como se não houvesse dobras
	recuo:         int, // colunas em branco antes do texto
	ultima:        bool, // da linha
}

// Percorre as fileiras de uma linha: for fileira in proxima_fileira(&divisao).
Divisao_Fileiras :: struct {
	texto:   []u8,
	colunas: int,
	recuo:   int, // das fileiras depois da primeira
	proxima: Fileira,
	acabou:  bool,
}

// A linha é dobrada depois do último espaço que cabe em `colunas`; uma palavra
// mais larga que isso é cortada na borda. As fileiras de baixo repetem a
// indentação da linha, até a metade da largura.
dividir_em_fileiras :: proc(texto: []u8, colunas: int) -> Divisao_Fileiras {
	largura := max(colunas, 1)
	return {texto = texto, colunas = largura, recuo = min(largura_indentacao(texto), largura / 2)}
}

proxima_fileira :: proc(divisao: ^Divisao_Fileiras) -> (fileira: Fileira, ok: bool) {
	if divisao.acabou {
		return
	}
	fileira = divisao.proxima
	dobra, coluna_dobra, dobrou := procurar_dobra(divisao.texto, fileira, divisao.colunas)
	if !dobrou {
		fileira.fim = len(divisao.texto)
		fileira.ultima = true
		divisao.acabou = true
		return fileira, true
	}
	fileira.fim = dobra
	divisao.proxima = {numero = fileira.numero + 1, inicio = dobra, coluna_inicio = coluna_dobra, recuo = divisao.recuo}
	return fileira, true
}

// Onde termina a fileira que começa em `fileira.inicio`; dobrou = false se o
// resto da linha cabe nela.
@(private)
procurar_dobra :: proc(texto: []u8, fileira: Fileira, colunas: int) -> (dobra, coluna_dobra: int, dobrou: bool) {
	borda, coluna_borda := procurar_borda(texto, fileira, colunas)
	if borda == len(texto) {
		return 0, 0, false
	}
	// O espaço que passa da borda fica nesta fileira, para a de baixo começar
	// por uma palavra.
	if eh_espaco(texto[borda]) {
		return borda + 1, avancar_coluna(coluna_borda, rune(texto[borda])), true
	}
	palavra := borda
	for palavra > fileira.inicio && !eh_espaco(texto[palavra - 1]) {
		palavra -= 1
	}
	primeira_palavra := fileira.inicio
	for eh_espaco(texto[primeira_palavra]) {
		primeira_palavra += 1
	}
	if palavra == primeira_palavra {
		return borda, coluna_borda, true // levada para baixo, ela deixaria esta fileira vazia
	}
	return palavra, coluna_borda - utf8.rune_count_in_bytes(texto[palavra:borda]), true
}

// O primeiro caractere que não cabe na fileira; len(texto) se todos cabem.
@(private)
procurar_borda :: proc(texto: []u8, fileira: Fileira, colunas: int) -> (posicao, coluna: int) {
	limite := fileira.coluna_inicio + colunas - fileira.recuo
	posicao, coluna = fileira.inicio, fileira.coluna_inicio
	for {
		// Decodificar só o que precisa: uma linha pode ter megabytes, e a tela
		// a percorre várias vezes por quadro.
		simples := contar_ascii_sem_tab(texto[posicao:min(posicao + limite - coluna, len(texto))])
		posicao += simples
		coluna += simples
		if posicao == len(texto) {
			return
		}
		caractere, tamanho := utf8.decode_rune_in_bytes(texto[posicao:])
		seguinte := avancar_coluna(coluna, caractere)
		if seguinte > limite {
			return
		}
		posicao += tamanho
		coluna = seguinte
	}
}

// Quantos dos primeiros bytes são caracteres de uma coluna só.
@(private)
contar_ascii_sem_tab :: proc(texto: []u8) -> int {
	for valor, i in texto {
		if valor >= utf8.RUNE_SELF || valor == '\t' {
			return i
		}
	}
	return len(texto)
}

@(private)
largura_indentacao :: proc(texto: []u8) -> (colunas: int) {
	for valor in texto {
		if !eh_espaco(valor) {
			break
		}
		colunas = avancar_coluna(colunas, rune(valor))
	}
	return
}

contar_fileiras :: proc(texto: []u8, colunas: int) -> (quantidade: int) {
	divisao := dividir_em_fileiras(texto, colunas)
	for _ in proxima_fileira(&divisao) {
		quantidade += 1
	}
	return
}

// Onde a linha dobra, a posição aparece no início da fileira de baixo.
contem_posicao :: proc(fileira: Fileira, posicao: int) -> bool {
	fim := fileira.ultima ? fileira.fim : fileira.fim - 1
	return fileira.inicio <= posicao && posicao <= fim
}

fileira_da_posicao :: proc(texto: []u8, posicao, colunas: int) -> (achada: Fileira) {
	divisao := dividir_em_fileiras(texto, colunas)
	for fileira in proxima_fileira(&divisao) {
		achada = fileira
		if contem_posicao(fileira, posicao) {
			break
		}
	}
	return
}

// Se a linha tem menos fileiras, a última.
fileira_de_numero :: proc(texto: []u8, numero, colunas: int) -> (achada: Fileira) {
	divisao := dividir_em_fileiras(texto, colunas)
	for fileira in proxima_fileira(&divisao) {
		achada = fileira
		if fileira.numero >= numero {
			break
		}
	}
	return
}

// A coluna da tela, já com o recuo, em que a posição aparece na fileira.
coluna_na_fileira :: proc(texto: []u8, fileira: Fileira, posicao: int) -> int {
	coluna := fileira.coluna_inicio
	fim := min(posicao, fileira.fim)
	for i := fileira.inicio; i < fim; {
		caractere, tamanho := utf8.decode_rune_in_bytes(texto[i:])
		coluna = avancar_coluna(coluna, caractere)
		i += tamanho
	}
	return fileira.recuo + coluna - fileira.coluna_inicio
}

// A posição da fileira mais próxima da coluna da tela, sem passar dela.
posicao_na_fileira :: proc(texto: []u8, fileira: Fileira, coluna_tela: int) -> int {
	coluna_alvo := fileira.coluna_inicio + coluna_tela - fileira.recuo
	coluna := fileira.coluna_inicio
	i := fileira.inicio
	for i < fileira.fim {
		caractere, tamanho := utf8.decode_rune_in_bytes(texto[i:])
		coluna = avancar_coluna(coluna, caractere)
		// O fim de uma fileira que continua já aparece na de baixo.
		if coluna > coluna_alvo || !contem_posicao(fileira, i + tamanho) {
			break
		}
		i += tamanho
	}
	return i
}
