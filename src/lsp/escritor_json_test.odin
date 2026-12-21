package lsp

import "core:encoding/json"
import "core:log"
import "core:strings"
import "core:testing"
import "core:time"

@(test)
testar_escritor_json :: proc(t: ^testing.T) {
	escritor := criar_escritor()
	abrir_objeto(&escritor)
	campo_texto(&escritor, "a", "aspas \" barra \\ quebra \n tab \t ctrl \x01 ç 🙂 inválido \xff fim")
	campo_inteiro(&escritor, "n", -42)
	chave(&escritor, "lista")
	abrir_lista(&escritor)
	escrever_nulo(&escritor)
	abrir_objeto(&escritor)
	fechar_objeto(&escritor)
	escrever_inteiro(&escritor, 7)
	fechar_lista(&escritor)
	fechar_objeto(&escritor)
	texto := texto_json(&escritor)

	testing.expect_value(t, texto, `{"a":"aspas \" barra \\ quebra \n tab \t ctrl \u0001 ç 🙂 inválido \ufffd fim","n":-42,"lista":[null,{},7]}`)
	// O que sai precisa ser JSON válido para um leitor independente.
	valor, erro := json.parse_string(texto, allocator = context.temp_allocator)
	testing.expect_value(t, erro, nil)
	objeto := valor.(json.Object)
	testing.expect_value(t, objeto["a"].(json.String), "aspas \" barra \\ quebra \n tab \t ctrl \x01 ç 🙂 inválido \uFFFD fim")
}

@(test)
testar_mensagem_montada :: proc(t: ^testing.T) {
	corpo := montar_mensagem(3, "textDocument/hover", "params", parametros_posicao("file:///x.odin", {1, 2}))
	testing.expect_value(t, string(corpo), `{"jsonrpc":"2.0","id":3,"method":"textDocument/hover","params":{"textDocument":{"uri":"file:///x.odin"},"position":{"line":1,"character":2}}}`)
	resposta := montar_mensagem(9, "", "result", "null")
	testing.expect_value(t, string(resposta), `{"jsonrpc":"2.0","id":9,"result":null}`)
}

DESEMPENHO :: #config(DESEMPENHO, false)

// Abrir um arquivo grande manda o texto inteiro no didOpen: escapar 64 MB
// precisa caber no orçamento de abertura.
@(test)
testar_desempenho_escrita :: proc(t: ^testing.T) {
	when !DESEMPENHO {
		return
	}
	linha := "\tfmt.println(\"olá, mundo\") // comentário com ç e \\ barra\n"
	texto := make([]u8, 64 << 20)
	defer delete(texto)
	for i := 0; i < len(texto); i += 1 {
		texto[i] = linha[i % len(linha)]
	}
	inicio := time.tick_now()
	escritor := criar_escritor(len(texto) + 64, context.allocator)
	defer strings.builder_destroy(&escritor.saida)
	escrever_texto(&escritor, string(texto))
	gasto := time.tick_since(inicio)
	log.infof("escapar 64 MB: %v", gasto)
	testing.expect(t, gasto < 300 * time.Millisecond)
}
