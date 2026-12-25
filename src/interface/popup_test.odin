package interface

import "core:os"
import "core:strings"
import "core:testing"
import "core:time"

import "../editor"

// Editor sem janela conversando com o ols de verdade. Só roda com
// -define:TESTE_OLS=true, porque depende do ols instalado no PATH.
TESTE_OLS :: #config(TESTE_OLS, false)

@(test)
testar_filtrar_itens :: proc(t: ^testing.T) {
	itens := [?]Item_Popup{{filtro = "GetScreenHeight"}, {filtro = "ALTURA"}, {filtro = "HeightMap"}}
	visiveis: [dynamic]int
	defer delete(visiveis)

	filtrar_itens(itens[:], "height", &visiveis)
	testing.expect(t, len(visiveis) == 2 && visiveis[0] == 2 && visiveis[1] == 0, "quem começa pelo termo vem antes")
	filtrar_itens(itens[:], "", &visiveis)
	testing.expect_value(t, len(visiveis), 3)
	filtrar_itens(itens[:], "HEI_", &visiveis)
	testing.expect_value(t, len(visiveis), 0)
}

// O "|" marca o cursor.
TEXTO_TESTE :: "package main\n\nALTURA :: 900\n\nPonto :: struct {largura: int}\nponto: Ponto\n\ndesenhar :: proc(a, b: [2]int) {}\n\nmain :: proc() {\n\tdesenhar({1, |})\n}\n"

@(test)
testar_completar_a_pedido :: proc(t: ^testing.T) {
	when !TESTE_OLS {
		return
	}
	testing.set_fail_timeout(t, 60 * time.Second)
	app: Aplicacao
	pasta := abrir_editor_de_teste(t, &app)
	defer fechar_editor_de_teste(&app, pasta)

	digitar_como_usuario(&app, "HEI")
	testing.expect(t, app.completar.aba == nil, "desligado, digitar não abre a lista")
	pedir_completar(&app, .A_Pedido)
	esperar_resposta(&app)
	testing.expect_value(t, app.hover.texto, `nenhuma sugestão para "HEI"`)

	apagar_letras(&app, 3)
	digitar_como_usuario(&app, "TURA")
	pedir_completar(&app, .A_Pedido)
	esperar_resposta(&app)
	testing.expect_value(t, rotulo_escolhido(&app), "ALTURA")
	aceitar_completar(&app)
	testing.expect(t, strings.contains(texto_inteiro(documento_atual(&app)), "desenhar({1, ALTURA})"))
}

@(test)
testar_completar_ao_digitar :: proc(t: ^testing.T) {
	when !TESTE_OLS {
		return
	}
	testing.set_fail_timeout(t, 60 * time.Second)
	app: Aplicacao
	pasta := abrir_editor_de_teste(t, &app)
	defer fechar_editor_de_teste(&app, pasta)
	app.preferencias.completar_automatico = true

	digitar_como_usuario(&app, "A")
	esperar_resposta(&app)
	testing.expect_value(t, rotulo_escolhido(&app), "ALTURA")
	testing.expect(t, enter_aceita(&app.completar))

	// Sem esperar a resposta entre as letras, como quem digita rápido.
	digitar_como_usuario(&app, "LTURA")
	esperar_resposta(&app)
	testing.expect_value(t, rotulo_escolhido(&app), "ALTURA")
	testing.expect(t, !enter_aceita(&app.completar), "palavra completa: Enter quebra a linha")

	apagar_letras(&app, 6)
	testing.expect(t, app.completar.aba == nil, "sem a palavra, a lista automática fecha")

	digitar_como_usuario(&app, "Z")
	digitar_como_usuario(&app, "QX")
	esperar_resposta(&app)
	testing.expect(t, !completar_aberto(&app))
	testing.expect_value(t, app.hover.texto, "")

	apagar_letras(&app, 3)
	digitar_como_usuario(&app, "ponto.")
	esperar_resposta(&app)
	testing.expect_value(t, rotulo_escolhido(&app), "largura")
	testing.expect(t, !enter_aceita(&app.completar), "nada digitado: Enter quebra a linha")
}

// "Salvar como" pode trocar a linguagem com a lista aberta e deixar a aba sem servidor.
@(test)
testar_completar_sem_servidor_no_meio :: proc(t: ^testing.T) {
	when !TESTE_OLS {
		return
	}
	testing.set_fail_timeout(t, 60 * time.Second)
	app: Aplicacao
	pasta := abrir_editor_de_teste(t, &app)
	defer fechar_editor_de_teste(&app, pasta)

	digitar_como_usuario(&app, "AL")
	pedir_completar(&app, .A_Pedido)
	esperar_resposta(&app)
	testing.expect(t, completar_aberto(&app))
	desconectar_servidor(aba_atual(&app))
	digitar_como_usuario(&app, "T")
	testing.expect(t, app.completar.aba == nil)
}

@(private = "file")
abrir_editor_de_teste :: proc(t: ^testing.T, app: ^Aplicacao) -> (pasta: string) {
	pasta, _ = os.make_directory_temp("", "texter-popup-*", context.allocator)
	caminho, _ := os.join_path({pasta, "main.odin"}, context.temp_allocator)
	cursor := strings.index_byte(TEXTO_TESTE, '|')
	texto, _ := strings.remove(TEXTO_TESTE, "|", 1, context.temp_allocator)
	testing.expect_value(t, os.write_entire_file(caminho, texto), nil)
	app.fonte.altura_linha = 20
	app.fonte.largura = 10
	abrir_aba(app, caminho)
	editor.colocar_cursor(documento_atual(app), cursor)

	inicio := time.tick_now()
	for aba_atual(app).cliente.estado != .Pronto && time.tick_since(inicio) < 20 * time.Second {
		rodar_quadro(app)
	}
	testing.expect(t, aba_atual(app).cliente.estado == .Pronto, "o ols não ficou pronto")
	return
}

@(private = "file")
fechar_editor_de_teste :: proc(app: ^Aplicacao, pasta: string) {
	encerrar_servidores(app)
	destruir_popups(app)
	for aba in app.abas {
		destruir_aba(aba)
	}
	delete(app.abas)
	os.remove_all(pasta)
	delete(pasta)
}

// As etapas do laço principal que não dependem da janela.
@(private = "file")
rodar_quadro :: proc(app: ^Aplicacao) {
	processar_servidores(app)
	atualizar_completar(app)
	atualizar_hover(app)
	processar_alteracoes(app)
	time.sleep(5 * time.Millisecond)
}

@(private = "file")
esperar_resposta :: proc(app: ^Aplicacao) {
	inicio := time.tick_now()
	for app.completar.aguardando && time.tick_since(inicio) < 20 * time.Second {
		rodar_quadro(app)
	}
}

@(private = "file")
digitar_como_usuario :: proc(app: ^Aplicacao, texto: string) {
	for caractere, i in texto {
		digitar(app, transmute([]u8)texto[i:i + 1])
		completar_ao_digitar(app, caractere)
		rodar_quadro(app)
	}
}

@(private = "file")
apagar_letras :: proc(app: ^Aplicacao, quantas: int) {
	for _ in 0 ..< quantas {
		apagar_para(app, .Esquerda)
		rodar_quadro(app)
	}
}

@(private = "file")
rotulo_escolhido :: proc(app: ^Aplicacao) -> string {
	popup := &app.completar
	return completar_aberto(app) ? popup.itens[popup.visiveis[popup.selecionado]].rotulo : ""
}
