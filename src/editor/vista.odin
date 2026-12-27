package editor

// Um documento como aparece na janela, com as linhas dobradas em fileiras.
Vista :: struct {
	documento: ^Documento,
	colunas:   int, // que cabem na largura da janela
	fileiras:  int, // que cabem na altura da janela
}

// Uma altura no texto dobrado: a linha e quantas fileiras dela ficam acima,
// com a fração de uma fileira cortada pela borda da janela.
//
// Contar a partir da linha, e não do começo do texto, dispensa saber em
// quantas fileiras se dobra cada linha de um arquivo com milhões delas.
Posicao_Vertical :: struct {
	linha:    int,
	fileiras: f32,
}

esta_acima :: proc(posicao, outra: Posicao_Vertical) -> bool {
	if posicao.linha != outra.linha {
		return posicao.linha < outra.linha
	}
	return posicao.fileiras < outra.fileiras
}

// A altura `fileiras` abaixo da origem (acima, se negativo), entre a primeira
// fileira do texto e a última. Se a linha da origem encolheu ou sumiu desde que
// ela foi guardada, parte do que sobrou.
deslocar_vertical :: proc(vista: Vista, origem: Posicao_Vertical, fileiras: f32) -> Posicao_Vertical {
	ultima_linha := total_linhas(&vista.documento.indice) - 1
	linha := min(origem.linha, ultima_linha)
	quantidade := fileiras_da_linha(vista, linha)
	alvo := (origem.fileiras < quantidade ? origem.fileiras : quantidade - 1) + fileiras
	for alvo < 0 && linha > 0 {
		linha -= 1
		quantidade = fileiras_da_linha(vista, linha)
		alvo += quantidade
	}
	for alvo >= quantidade && linha < ultima_linha {
		alvo -= quantidade
		linha += 1
		quantidade = fileiras_da_linha(vista, linha)
	}
	if linha == ultima_linha {
		alvo = min(alvo, quantidade - 1)
	}
	return {linha, max(alvo, 0)}
}

vertical_da_posicao :: proc(vista: Vista, posicao: int) -> Posicao_Vertical {
	linha, fileira, _ := localizar(vista, posicao)
	return {linha, f32(fileira.numero)}
}

coluna_na_tela :: proc(vista: Vista, posicao: int) -> int {
	_, _, coluna := localizar(vista, posicao)
	return coluna
}

// A posição do texto na fileira dessa altura, o mais perto possível da coluna da tela.
posicao_na_tela :: proc(vista: Vista, altura: Posicao_Vertical, coluna_tela: int) -> int {
	rascunho := make([dynamic]u8, context.temp_allocator)
	texto := texto_linha(vista.documento, altura.linha, &rascunho)
	fileira := fileira_de_numero(texto, int(altura.fileiras), vista.colunas)
	return inicio_linha(&vista.documento.indice, altura.linha) + posicao_na_fileira(texto, fileira, coluna_tela)
}

@(private)
localizar :: proc(vista: Vista, posicao: int) -> (linha: int, fileira: Fileira, coluna_tela: int) {
	indice := &vista.documento.indice
	linha = linha_de_posicao(indice, posicao)
	rascunho := make([dynamic]u8, context.temp_allocator)
	texto := texto_linha(vista.documento, linha, &rascunho)
	posicao_na_linha := posicao - inicio_linha(indice, linha)
	fileira = fileira_da_posicao(texto, posicao_na_linha, vista.colunas)
	return linha, fileira, coluna_na_fileira(texto, fileira, posicao_na_linha)
}

@(private)
fileiras_da_linha :: proc(vista: Vista, linha: int) -> f32 {
	rascunho := make([dynamic]u8, context.temp_allocator)
	return f32(contar_fileiras(texto_linha(vista.documento, linha, &rascunho), vista.colunas))
}
