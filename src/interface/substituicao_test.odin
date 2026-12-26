package interface

import "core:testing"

import "../editor"

// Sem janela: a barra é preenchida e confirmada direto, sem passar pelo teclado.

@(test)
testar_substituir_uma_a_uma :: proc(t: ^testing.T) {
	app: Aplicacao
	defer destruir_app_de_teste(&app)
	abrir_texto_selecionado(&app, "nome Nome nome\nnome", 0, 4)
	abrir_substituicao(&app)
	testing.expect_value(t, app.entrada.modo, Modo_Entrada.Substituir)
	testing.expect_value(t, app.entrada.ocorrencias, 3)
	append(&app.entrada.texto, "nome_completo")

	confirmar_barra(&app, {})
	conferir_texto(t, &app, "nome_completo Nome nome\nnome")
	inicio, fim := editor.selecao(documento_atual(&app).cursor)
	testing.expect_value(t, [2]int{inicio, fim}, [2]int{19, 23})

	// Enter a mais, depois da última, não troca de novo o que já foi trocado.
	for _ in 0 ..< 5 {
		confirmar_barra(&app, {})
	}
	conferir_texto(t, &app, "nome_completo Nome nome_completo\nnome_completo")
	testing.expect(t, app.entrada.sem_ocorrencia)

	// Cada troca é um passo de desfazer.
	editor.desfazer(documento_atual(&app))
	conferir_texto(t, &app, "nome_completo Nome nome_completo\nnome")
}

@(test)
testar_pular_ocorrencia :: proc(t: ^testing.T) {
	app: Aplicacao
	defer destruir_app_de_teste(&app)
	abrir_texto_selecionado(&app, "a Nome nome nome", 7, 11)
	abrir_substituicao(&app)
	append(&app.entrada.texto, "x")

	repetir_busca(&app, .Proxima)
	confirmar_barra(&app, {})
	conferir_texto(t, &app, "a Nome nome x")
	testing.expect(t, app.entrada.sem_ocorrencia)

	// Com o cursor num clique qualquer, o Enter só vai até a próxima.
	editor.colocar_cursor(documento_atual(&app), 0)
	confirmar_barra(&app, {})
	conferir_texto(t, &app, "a Nome nome x")
	confirmar_barra(&app, {})
	conferir_texto(t, &app, "a Nome x x")
	testing.expect_value(t, app.entrada.ocorrencias, 0)
}

@(test)
testar_substituir_todas :: proc(t: ^testing.T) {
	app: Aplicacao
	defer destruir_app_de_teste(&app)
	abrir_texto_selecionado(&app, "nome Nome nome\nnome", 10, 14)
	abrir_substituicao(&app)
	append(&app.entrada.texto, "nome_completo")

	confirmar_barra(&app, {comando = true})
	conferir_texto(t, &app, "nome_completo Nome nome_completo\nnome_completo")
	testing.expect_value(t, app.entrada.modo, Modo_Entrada.Nenhum)
	testing.expect_value(t, mensagem_atual(&app), "3 ocorrências substituídas")

	editor.desfazer(documento_atual(&app))
	conferir_texto(t, &app, "nome Nome nome\nnome")
}

@(test)
testar_alvo_sem_selecao :: proc(t: ^testing.T) {
	app: Aplicacao
	defer destruir_app_de_teste(&app)
	abrir_texto_selecionado(&app, "um nome  = 1", 5, 5)
	abrir_substituicao(&app)
	testing.expect_value(t, string(app.entrada.alvo[:]), "nome")

	fechar_barra(&app)
	editor.colocar_cursor(documento_atual(&app), 8)
	abrir_substituicao(&app)
	testing.expect_value(t, app.entrada.modo, Modo_Entrada.Nenhum)
}

// O resultado das referências, por exemplo, abre sozinho numa aba somente
// leitura, onde editar derrubaria o editor.
@(test)
testar_aba_trocada_com_a_barra_aberta :: proc(t: ^testing.T) {
	for modificadores in ([?]Modificadores{{}, {comando = true}}) {
		app: Aplicacao
		defer destruir_app_de_teste(&app)
		abrir_texto_selecionado(&app, "nome", 0, 4)
		abrir_substituicao(&app)
		append(&app.entrada.texto, "x")
		abrir_texto_selecionado(&app, "nome nome", 0, 4)
		documento_atual(&app).somente_leitura = true

		confirmar_barra(&app, modificadores)
		conferir_texto(t, &app, "nome nome")
		testing.expect_value(t, app.entrada.modo, Modo_Entrada.Nenhum)
	}
}

@(private = "file")
abrir_texto_selecionado :: proc(app: ^Aplicacao, texto: string, inicio, fim: int) {
	app.fonte.altura_linha = 20
	app.fonte.largura = 10
	documento := &nova_aba(app).documento
	editor.substituir_intervalo(documento, 0, 0, transmute([]u8)texto)
	documento.cursor = {posicao = fim, ancora = inicio}
}

@(private = "file")
destruir_app_de_teste :: proc(app: ^Aplicacao) {
	for aba in app.abas {
		destruir_aba(aba)
	}
	delete(app.abas)
	delete(app.ultima_busca)
	destruir_barra_entrada(&app.entrada)
}

@(private = "file")
conferir_texto :: proc(t: ^testing.T, app: ^Aplicacao, esperado: string, local := #caller_location) {
	documento := documento_atual(app)
	texto, _ := editor.clonar_intervalo(&documento.buffer, 0, editor.tamanho_texto(documento), context.temp_allocator)
	testing.expect_value(t, string(texto), esperado, loc = local)
}
