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
