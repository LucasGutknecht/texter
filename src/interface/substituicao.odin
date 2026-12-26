package interface

import "core:strconv"

import "../editor"

// Cmd+Alt+F: o que será substituído é a seleção ou, sem ela, a palavra sob o cursor.
abrir_substituicao :: proc(app: ^Aplicacao) {
	documento := documento_atual(app)
	if documento.somente_leitura {
		avisar(app, "documento somente leitura")
		return
	}
	if !editor.tem_selecao(documento.cursor) {
		if _, tem_palavra := palavra_sob_cursor(app); !tem_palavra {
			avisar(app, "selecione o trecho a substituir")
			return
		}
		documento.cursor.ancora, documento.cursor.posicao = editor.limites_palavra(documento, documento.cursor.posicao)
	}
	inicio, fim := editor.selecao(documento.cursor)
	barra := &app.entrada
	if resize(&barra.alvo, fim - inicio) != nil {
		avisar(app, "memória insuficiente para substituir")
		return
	}
	editor.copiar_intervalo(&documento.buffer, inicio, fim, barra.alvo[:])
	abrir_barra(app, .Substituir)
	barra.ocorrencias = editor.contar_ocorrencias(documento, busca_atual(app))
	revelar_cursor(app)
}

// Enter troca só a ocorrência selecionada; com Cmd, todas.
confirmar_substituicao :: proc(app: ^Aplicacao, modificadores: Modificadores) {
	// Um arquivo solto na janela ou uma resposta em segundo plano (definição,
	// referências) pode ter trocado a aba com a barra aberta.
	if app.entrada.aba != aba_atual(app) || documento_atual(app).somente_leitura {
		fechar_barra(app)
		avisar(app, "a aba mudou com a barra aberta: nada foi substituído")
		return
	}
	if modificadores.comando {
		substituir_todas(app)
	} else {
		substituir_selecionada(app)
	}
}

// Troca a ocorrência selecionada e seleciona a próxima. Para no fim do texto,
// sem voltar ao começo: assim, repetir o Enter nunca troca de novo o que já foi
// trocado (nome -> nome_completo ainda contém "nome").
@(private)
substituir_selecionada :: proc(app: ^Aplicacao) {
	barra := &app.entrada
	documento := documento_atual(app)
	busca := busca_atual(app)
	inicio, fim := editor.selecao(documento.cursor)
	// Um clique no texto pode ter desfeito a seleção: aí só procura a próxima.
	_, contem := editor.buscar_no_intervalo(documento, busca, inicio, fim)
	if contem && fim - inicio == len(busca.padrao) {
		editor.fechar_grupo(&documento.historico)
		digitar(app, barra.texto[:])
		barra.ocorrencias = editor.contar_ocorrencias(documento, busca)
		fim = documento.cursor.posicao
	}
	posicao, achou := editor.buscar_no_intervalo(documento, busca, fim, editor.tamanho_texto(documento))
	barra.sem_ocorrencia = !achou
	if achou {
		selecionar_ocorrencia(app, posicao, len(busca.padrao))
	}
}

@(private)
substituir_todas :: proc(app: ^Aplicacao) {
	trocadas, erro := editor.substituir_ocorrencias(documento_atual(app), busca_atual(app), app.entrada.texto[:])
	fechar_barra(app)
	if erro != nil {
		avisar(app, "memória insuficiente para substituir")
		return
	}
	revelar_cursor(app)
	contagem: [24]u8
	avisar(app, strconv.write_int(contagem[:], i64(trocadas), 10), trocadas == 1 ? " ocorrência substituída" : " ocorrências substituídas")
}
