package editor

import "core:testing"

@(test)
testar_diario_reproduz_edicoes :: proc(t: ^testing.T) {
	base := "base\r\ncom ção\n"
	documento, _ := criar_documento(transmute([]u8)base)
	defer destruir_documento(&documento)

	diario := make([dynamic]u8)
	defer delete(diario)
	for passo in 0 ..< 2_000 {
		switch passo % 7 {
		case 5: desfazer(&documento)
		case 6: refazer(&documento)
		case:   editar_aleatoriamente(&documento)
		}
		// Como na interface: consome as alterações a cada "quadro".
		if passo % 3 == 0 {
			codificar_alteracoes(&documento.alteracoes, &diario)
			limpar_alteracoes(&documento.alteracoes)
		}
	}
	codificar_alteracoes(&documento.alteracoes, &diario)

	recuperado, _ := criar_documento(transmute([]u8)base)
	defer destruir_documento(&recuperado)
	validos, _ := reproduzir_diario(&recuperado, diario[:])
	testing.expect_value(t, validos, len(diario))
	testing.expect(t, texto_igual(&recuperado, texto_completo(&documento)), "diário não reproduziu o texto")
}

@(test)
testar_diario_cortado_aplica_so_registros_completos :: proc(t: ^testing.T) {
	documento, _ := criar_documento(nil)
	defer destruir_documento(&documento)
	substituir_intervalo(&documento, 0, 0, transmute([]u8)string("um"))
	substituir_intervalo(&documento, 2, 2, transmute([]u8)string(" dois"))

	diario := make([dynamic]u8)
	defer delete(diario)
	codificar_alteracoes(&documento.alteracoes, &diario)

	recuperado, _ := criar_documento(nil)
	defer destruir_documento(&recuperado)
	validos, _ := reproduzir_diario(&recuperado, diario[:len(diario) - 2])
	testing.expect_value(t, validos, TAMANHO_CABECALHO_REGISTRO + 2)
	testing.expect(t, texto_igual(&recuperado, "um"))
}

@(test)
testar_alteracao_guarda_posicoes_antes_da_troca :: proc(t: ^testing.T) {
	documento, _ := criar_documento(transmute([]u8)string("ab\ncd\nef"))
	defer destruir_documento(&documento)
	substituir_intervalo(&documento, 1, 7, transmute([]u8)string("X"))

	alteracao := documento.alteracoes.lista[0]
	testing.expect_value(t, alteracao.inicio, Posicao_Linha{linha = 0, coluna_byte = 1})
	testing.expect_value(t, alteracao.fim, Posicao_Linha{linha = 2, coluna_byte = 1})
}

@(test)
testar_colunas_utf16 :: proc(t: ^testing.T) {
	linha := transmute([]u8)string("a🙂ção\xffz")
	testing.expect_value(t, coluna_utf16(linha, 5), 3) // "a" + emoji (2 unidades)
	testing.expect_value(t, coluna_utf16(linha, len(linha)), 8)
	testing.expect_value(t, coluna_byte_de_utf16(linha, 3), 5)
	testing.expect_value(t, coluna_byte_de_utf16(linha, 7), len(linha) - 1) // depois do byte inválido
	testing.expect_value(t, coluna_byte_de_utf16(linha, 99), len(linha))

	documento, _ := criar_documento(transmute([]u8)string("🙂x\n"))
	defer destruir_documento(&documento)
	documento.colunas_utf16 = true
	substituir_intervalo(&documento, 4, 5, nil)
	testing.expect_value(t, documento.alteracoes.lista[0].inicio.coluna_utf16, 2)
}
