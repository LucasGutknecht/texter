package lsp

import "core:testing"

@(test)
testar_mensagens_em_pedacos :: proc(t: ^testing.T) {
	fluxo := make([dynamic]u8, context.temp_allocator)
	codificar_mensagem(transmute([]u8)string(`{"a":1}`), &fluxo)
	codificar_mensagem(transmute([]u8)string(`{"ção":"ü"}`), &fluxo)

	leitor: Leitor_Mensagens
	defer destruir_leitor(&leitor)
	corpos: [dynamic]string
	defer delete(corpos)
	// Entrega byte a byte, como um pipe poderia entregar.
	for i in 0 ..< len(fluxo) {
		receber_bytes(&leitor, fluxo[i:i + 1])
		for {
			corpo, resultado := extrair_mensagem(&leitor, context.temp_allocator)
			if resultado != .Completa {
				testing.expect(t, resultado == .Incompleta)
				break
			}
			append(&corpos, string(corpo))
		}
	}
	testing.expect_value(t, len(corpos), 2)
	if len(corpos) == 2 {
		testing.expect_value(t, corpos[0], `{"a":1}`)
		testing.expect_value(t, corpos[1], `{"ção":"ü"}`)
	}
}

@(test)
testar_cabecalhos_extras_e_caixa :: proc(t: ^testing.T) {
	leitor: Leitor_Mensagens
	defer destruir_leitor(&leitor)
	receber_bytes(&leitor, transmute([]u8)string("content-type: x\r\nCONTENT-LENGTH: 2\r\n\r\n{}"))
	corpo, resultado := extrair_mensagem(&leitor, context.temp_allocator)
	testing.expect_value(t, resultado, Resultado_Leitura.Completa)
	testing.expect_value(t, string(corpo), "{}")
}

@(test)
testar_cabecalho_invalido :: proc(t: ^testing.T) {
	casos := [?]string{
		"Content-Length: abc\r\n\r\n",
		"Content-Length: 99999999999\r\n\r\n",
		"X-Outro: 1\r\n\r\n",
	}
	for caso in casos {
		leitor: Leitor_Mensagens
		receber_bytes(&leitor, transmute([]u8)caso)
		_, resultado := extrair_mensagem(&leitor, context.temp_allocator)
		testing.expectf(t, resultado == .Invalida, "%q deveria ser inválido", caso)
		destruir_leitor(&leitor)
	}
}
