package interface

import "core:os"
import "core:strings"
import "core:testing"
import "core:time"

import "../editor"

// Salvar, ou desfazer até o texto salvo, apaga o diário; o sync periódico que
// vem logo depois não pode acusar uma falha.
@(test)
testar_sync_depois_de_apagar_o_diario :: proc(t: ^testing.T) {
	app: Aplicacao
	defer destruir_app_de_teste(&app)
	pasta, _ := os.make_directory_temp("", "texter-abas-*", context.temp_allocator)
	defer os.remove_all(pasta)
	app.pasta_recuperacao = pasta
	abrir_texto_selecionado(&app, "um", 2, 2)
	aba := aba_atual(&app)
	caminho, _ := os.join_path({pasta, "a.txt"}, context.temp_allocator)
	aba.caminho = strings.clone(caminho)

	rodar_sem_sync(&app)
	testing.expect(t, aba.diario.arquivo != nil, "sem salvar, há um diário")
	testing.expect(t, gravar(&app, aba))
	rodar_com_sync(&app)
	testing.expect_value(t, mensagem_atual(&app), strings.concatenate({"salvo: ", caminho}, context.temp_allocator))

	digitar(&app, transmute([]u8)string(" dois"))
	rodar_sem_sync(&app)
	testing.expect(t, aba.diario.arquivo != nil, "a edição abre outro diário")
	editor.desfazer(&aba.documento)
	rodar_com_sync(&app)
	testing.expect(t, aba.diario.arquivo == nil, "de volta ao texto salvo, o diário some")
	testing.expect_value(t, mensagem_atual(&app), strings.concatenate({"salvo: ", caminho}, context.temp_allocator))
}

// Um arquivo solto na janela ou uma resposta em segundo plano pode abrir outra
// aba enquanto a barra está aberta: vale a aba em que ela foi aberta.
@(test)
testar_salvar_como_com_outra_aba_no_meio :: proc(t: ^testing.T) {
	app: Aplicacao
	defer destruir_app_de_teste(&app)
	pasta, _ := os.make_directory_temp("", "texter-abas-*", context.temp_allocator)
	defer os.remove_all(pasta)
	abrir_texto_selecionado(&app, "primeira", 0, 0)
	primeira := aba_atual(&app)
	abrir_barra(&app, .Salvar_Como)
	abrir_texto_selecionado(&app, "segunda", 0, 0)

	conferir_salvar_como(t, &app, pasta, "primeira")
	testing.expect(t, aba_atual(&app) == primeira, "a aba salva fica à mostra")
}

@(test)
testar_salvar_tudo_com_aba_sem_nome :: proc(t: ^testing.T) {
	app: Aplicacao
	defer destruir_app_de_teste(&app)
	pasta, _ := os.make_directory_temp("", "texter-abas-*", context.temp_allocator)
	defer os.remove_all(pasta)
	abrir_texto_selecionado(&app, "primeira", 0, 0)
	primeira := aba_atual(&app)
	nova_aba(&app)

	executar_confirmacao(&app, .Salvar_Tudo_E_Sair)
	testing.expect(t, !app.deve_sair)
	testing.expect(t, aba_atual(&app) == primeira, "mostra a aba que precisa de um nome")
	conferir_salvar_como(t, &app, pasta, "primeira")
}

@(test)
testar_salvar_e_fechar_com_outra_aba_no_meio :: proc(t: ^testing.T) {
	app: Aplicacao
	defer destruir_app_de_teste(&app)
	pasta, _ := os.make_directory_temp("", "texter-abas-*", context.temp_allocator)
	defer os.remove_all(pasta)
	abrir_texto_selecionado(&app, "primeira", 0, 0)
	pedir_para_fechar_aba(&app, aba_atual(&app))
	abrir_texto_selecionado(&app, "segunda", 0, 0)

	executar_confirmacao(&app, .Salvar_E_Fechar_Aba)
	conferir_salvar_como(t, &app, pasta, "primeira")
}

@(test)
testar_filtro_com_outra_aba_no_meio :: proc(t: ^testing.T) {
	app: Aplicacao
	defer destruir_app_de_teste(&app)
	pasta, _ := os.make_directory_temp("", "texter-abas-*", context.temp_allocator)
	defer os.remove_all(pasta)
	abrir_diretorio(&app, pasta, "")
	abrir_barra(&app, .Filtrar_Pasta)
	// O cursor na terceira linha, que numa pasta é a do "..".
	abrir_texto_selecionado(&app, "um\ndois\ntres", 8, 8)
	aba_de_texto := aba_atual(&app)

	confirmar_barra(&app, {})
	testing.expect_value(t, texto_inteiro(&aba_de_texto.documento), "um\ndois\ntres")
	testing.expect(t, !eh_diretorio(aba_de_texto), "o texto não vira a listagem de uma pasta")
}

@(private = "file")
conferir_salvar_como :: proc(t: ^testing.T, app: ^Aplicacao, pasta, esperado: string, local := #caller_location) {
	testing.expect_value(t, app.entrada.modo, Modo_Entrada.Salvar_Como, loc = local)
	caminho, _ := os.join_path({pasta, "novo.txt"}, context.temp_allocator)
	substituir_texto(&app.entrada, caminho)
	atualizar_candidatos(app)
	confirmar_barra(app, {})
	salvo, _ := os.read_entire_file(caminho, context.temp_allocator)
	testing.expect_value(t, string(salvo), esperado, loc = local)
}

// Um quadro antes de passar o INTERVALO_SINCRONIZACAO_DIARIO, e um depois.
@(private = "file")
rodar_sem_sync :: proc(app: ^Aplicacao) {
	app.ultima_sincronizacao = time.tick_now()
	processar_alteracoes(app)
}

@(private = "file")
rodar_com_sync :: proc(app: ^Aplicacao) {
	app.ultima_sincronizacao = {}
	processar_alteracoes(app)
}
