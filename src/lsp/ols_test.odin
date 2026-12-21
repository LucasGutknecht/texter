package lsp

import "core:os"
import "core:testing"
import "core:time"

// Conversa de verdade com o ols. Só roda com -define:TESTE_OLS=true, porque
// depende do ols instalado no PATH.
TESTE_OLS :: #config(TESTE_OLS, false)

@(test)
testar_conversa_com_ols :: proc(t: ^testing.T) {
	when !TESTE_OLS {
		return
	}
	testing.set_fail_timeout(t, 30 * time.Second)
	pasta, _ := os.make_directory_temp("", "texter-ols-*", context.allocator)
	defer {
		os.remove_all(pasta)
		delete(pasta)
	}
	caminho, _ := os.join_path({pasta, "main.odin"}, context.temp_allocator)
	texto := "package main\n\nimport \"core:fmt\"\n\nmain :: proc() {\n\tx: int = \"erro\"\n\tfmt.println(x)\n}\n"
	testing.expect_value(t, os.write_entire_file(caminho, texto), nil)

	cliente, erro := iniciar_cliente({"ols"}, pasta, proc "c" () {})
	testing.expect_value(t, erro, nil)
	if cliente == nil {
		return
	}
	defer encerrar_cliente(cliente)
	uri := uri_de_caminho(caminho)
	abrir_documento(cliente, uri, "odin", 1, texto)
	salvar_documento(cliente, uri, texto)

	eventos := make([dynamic]Evento)
	defer delete(eventos)
	diagnosticos := esperar_evento(cliente, &eventos, Evento_Diagnosticos)
	testing.expect(t, len(diagnosticos.itens) > 0, "o ols deveria apontar o erro de tipo")
	if len(diagnosticos.itens) > 0 {
		testing.expect_value(t, diagnosticos.itens[0].intervalo.start.line, 5)
	}
	testing.expect(t, cliente.utf16, "o ols conta colunas em UTF-16")
	testing.expect_value(t, cliente.sincronizacao, Sincronizacao.Incremental)

	// "fmt." na linha 6: completar depois do ponto.
	pedir_completar(cliente, uri, {6, 5}, 42)
	completar := esperar_evento(cliente, &eventos, Evento_Completar)
	testing.expect_value(t, completar.contexto, 42)
	achou_println := false
	for item in completar.itens {
		achou_println ||= item.rotulo == "println"
	}
	testing.expect(t, achou_println, "completar em fmt. deveria trazer println")
}

esperar_evento :: proc(cliente: ^Cliente, eventos: ^[dynamic]Evento, $T: typeid) -> T {
	limite := time.tick_now()
	for time.tick_since(limite) < 20 * time.Second {
		processar(cliente, eventos)
		for evento, i in eventos {
			if valor, ok := evento.(T); ok {
				ordered_remove(eventos, i)
				return valor
			}
		}
		time.sleep(20 * time.Millisecond)
	}
	return {}
}

@(test)
testar_reinicio_apos_queda :: proc(t: ^testing.T) {
	when !TESTE_OLS {
		return
	}
	testing.set_fail_timeout(t, 30 * time.Second)
	pasta, _ := os.make_directory_temp("", "texter-ols-*", context.allocator)
	defer {
		os.remove_all(pasta)
		delete(pasta)
	}
	caminho, _ := os.join_path({pasta, "main.odin"}, context.temp_allocator)
	texto := "package main\n\nimport \"core:fmt\"\n\nmain :: proc() {\n\tfmt.println(1)\n}\n"
	testing.expect_value(t, os.write_entire_file(caminho, texto), nil)

	cliente, _ := iniciar_cliente({"ols"}, pasta, proc "c" () {})
	if cliente == nil {
		testing.fail_now(t, "ols não iniciou")
	}
	defer encerrar_cliente(cliente)
	eventos := make([dynamic]Evento)
	defer delete(eventos)

	_ = os.process_kill(cliente.servidor.processo)
	queda := esperar_evento(cliente, &eventos, Evento_Caiu)
	testing.expect_value(t, cliente.estado, Estado_Cliente.Morto)
	testing.expect(t, !queda.protocolo_ruim)

	testing.expect_value(t, reiniciar_cliente(cliente), nil)
	uri := uri_de_caminho(caminho)
	abrir_documento(cliente, uri, "odin", 1, texto)
	pedir_completar(cliente, uri, {5, 5}, 7)
	completar := esperar_evento(cliente, &eventos, Evento_Completar)
	testing.expect_value(t, completar.contexto, 7)
	testing.expect(t, len(completar.itens) > 0, "depois de reiniciar, o completar deveria funcionar")
}
