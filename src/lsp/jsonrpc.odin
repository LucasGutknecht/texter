// Cliente do Language Server Protocol: enquadramento JSON-RPC, processo do
// servidor e as mensagens que o editor usa.
package lsp

import "base:runtime"
import "core:bytes"
import "core:strconv"
import "core:strings"

// Um corpo maior que isso indica protocolo corrompido ou servidor com defeito.
LIMITE_CORPO :: 64 << 20
CABECALHO_TAMANHO :: "content-length:"
FIM_CABECALHOS :: "\r\n\r\n"

codificar_mensagem :: proc(corpo: []u8, saida: ^[dynamic]u8) -> runtime.Allocator_Error {
	numero: [32]u8
	append(saida, "Content-Length: ") or_return
	append(saida, strconv.write_int(numero[:], i64(len(corpo)), 10)) or_return
	append(saida, FIM_CABECALHOS) or_return
	append(saida, ..corpo) or_return
	return nil
}

// Junta os bytes que chegam do servidor e separa as mensagens completas.
Leitor_Mensagens :: struct {
	pendente: [dynamic]u8,
	lidos:    int, // bytes de `pendente` já consumidos
}

Resultado_Leitura :: enum u8 {
	Incompleta, // faltam bytes
	Completa,
	Invalida, // cabeçalho ilegível: o fluxo não tem como ser ressincronizado
}

destruir_leitor :: proc(leitor: ^Leitor_Mensagens) {
	delete(leitor.pendente)
}

receber_bytes :: proc(leitor: ^Leitor_Mensagens, dados: []u8) -> runtime.Allocator_Error {
	// Descarta o que já foi consumido antes de crescer o buffer.
	if leitor.lidos > 0 && leitor.lidos >= len(leitor.pendente) / 2 {
		remove_range(&leitor.pendente, 0, leitor.lidos)
		leitor.lidos = 0
	}
	_, erro := append(&leitor.pendente, ..dados)
	return erro
}

// Copia o próximo corpo completo (alocado com `alocador`), se já chegou inteiro.
extrair_mensagem :: proc(leitor: ^Leitor_Mensagens, alocador := context.allocator) -> (corpo: []u8, resultado: Resultado_Leitura) {
	disponivel := leitor.pendente[leitor.lidos:]
	fim_cabecalhos := bytes.index(disponivel, transmute([]u8)string(FIM_CABECALHOS))
	if fim_cabecalhos < 0 {
		// Cabeçalhos não passam de algumas dezenas de bytes.
		return nil, len(disponivel) > 4096 ? .Invalida : .Incompleta
	}
	tamanho, ok := tamanho_do_corpo(string(disponivel[:fim_cabecalhos]))
	if !ok {
		return nil, .Invalida
	}
	inicio := fim_cabecalhos + len(FIM_CABECALHOS)
	if len(disponivel) - inicio < tamanho {
		return nil, .Incompleta
	}
	copia, erro := make([]u8, tamanho, alocador)
	if erro != nil {
		return nil, .Invalida
	}
	copy(copia, disponivel[inicio:][:tamanho])
	leitor.lidos += inicio + tamanho
	return copia, .Completa
}

@(private)
tamanho_do_corpo :: proc(cabecalhos: string) -> (tamanho: int, ok: bool) {
	resto := cabecalhos
	for linha in strings.split_lines_iterator(&resto) {
		if len(linha) < len(CABECALHO_TAMANHO) || strings.to_lower(linha[:len(CABECALHO_TAMANHO)], context.temp_allocator) != CABECALHO_TAMANHO {
			continue
		}
		valor := strings.trim_space(linha[len(CABECALHO_TAMANHO):])
		tamanho, ok = strconv.parse_int(valor, 10)
		return tamanho, ok && 0 <= tamanho && tamanho <= LIMITE_CORPO
	}
	return 0, false
}
