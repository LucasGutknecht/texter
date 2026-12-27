package editor

import "base:runtime"
import "core:bytes"

Final_De_Linha :: enum u8 {
	LF,
	CRLF,
}

Documento :: struct {
	buffer:          Buffer_Lacuna,
	indice:          Indice_Linhas,
	cursor:          Cursor,
	historico:       Historico,
	realce:          Realce,
	alteracoes:      Alteracoes,
	contagem:        Contagem_Palavras,
	final_de_linha:  Final_De_Linha,
	somente_leitura: bool,
	colunas_utf16:   bool, // registrar colunas UTF-16 nas alterações (para o LSP)
}

// `conteudo` é copiado para o buffer.
criar_documento :: proc(conteudo: []u8, alocador := context.allocator) -> (documento: Documento, erro: runtime.Allocator_Error) {
	buffer := criar_buffer(conteudo, alocador) or_return
	return documento_do_buffer(buffer, alocador)
}

// Assume a posse de `dados`; ver adotar_buffer. Em caso de erro, `dados` é liberado.
adotar_documento :: proc(dados: []u8, tamanho: int, alocador := context.allocator) -> (documento: Documento, erro: runtime.Allocator_Error) {
	return documento_do_buffer(adotar_buffer(dados, tamanho, alocador), alocador)
}

@(private)
documento_do_buffer :: proc(buffer: Buffer_Lacuna, alocador: runtime.Allocator) -> (documento: Documento, erro: runtime.Allocator_Error) {
	documento.buffer = buffer
	documento.historico = criar_historico(alocador)
	documento.alteracoes = {make([dynamic]Alteracao, alocador), make([dynamic]u8, alocador)}
	indice, erro_indice := criar_indice(&documento.buffer, alocador)
	if erro_indice != nil {
		destruir_alteracoes(&documento.alteracoes)
		destruir_historico(&documento.historico)
		destruir_buffer(&documento.buffer)
		return {}, erro_indice
	}
	documento.indice = indice
	documento.realce.fim_edicao = -1
	antes, _ := metades(&documento.buffer)
	documento.final_de_linha = detectar_final_de_linha(antes)
	return
}

destruir_documento :: proc(documento: ^Documento) {
	destruir_alteracoes(&documento.alteracoes)
	destruir_realce(&documento.realce)
	destruir_historico(&documento.historico)
	destruir_indice(&documento.indice)
	destruir_buffer(&documento.buffer)
	documento^ = {}
}

tamanho_texto :: proc(documento: ^Documento) -> int {
	return tamanho_buffer(&documento.buffer)
}

// O primeiro final de linha do arquivo decide o que o Enter insere.
detectar_final_de_linha :: proc(conteudo: []u8) -> Final_De_Linha {
	i := bytes.index_byte(conteudo, '\n')
	if i > 0 && conteudo[i - 1] == '\r' {
		return .CRLF
	}
	return .LF
}

texto_final_de_linha :: proc(documento: ^Documento) -> string {
	return documento.final_de_linha == .CRLF ? "\r\n" : "\n"
}

modificado :: proc(documento: ^Documento) -> bool {
	return !esta_salvo(&documento.historico)
}

// Toda alteração do texto passa por aqui: registra no histórico e mantém
// buffer e índice em sincronia.
substituir_intervalo :: proc(documento: ^Documento, inicio, fim: int, texto: []u8) -> runtime.Allocator_Error {
	assert(!documento.somente_leitura, "edição num documento somente leitura")
	if inicio == fim && len(texto) == 0 {
		return nil
	}
	registrar_operacao(&documento.historico, &documento.buffer, inicio, fim, texto, documento.cursor) or_return
	return aplicar_troca(documento, inicio, fim, texto)
}

// Desfaz o último passo e devolve o cursor para onde estava antes dele.
desfazer :: proc(documento: ^Documento) -> (desfez: bool, erro: runtime.Allocator_Error) {
	historico := &documento.historico
	inicio, fim := grupo_para_desfazer(historico)
	if inicio == fim {
		return false, nil
	}
	for i := fim - 1; i >= inicio; i -= 1 {
		operacao := historico.operacoes[i]
		aplicar_troca(documento, operacao.posicao, operacao.posicao + operacao.tamanho_inserido, texto_removido(historico, operacao)) or_return
		historico.aplicadas = i
	}
	documento.cursor = historico.operacoes[inicio].cursor_antes
	fechar_grupo(historico)
	return true, nil
}

refazer :: proc(documento: ^Documento) -> (refez: bool, erro: runtime.Allocator_Error) {
	historico := &documento.historico
	inicio, fim := grupo_para_refazer(historico)
	if inicio == fim {
		return false, nil
	}
	for i in inicio ..< fim {
		operacao := historico.operacoes[i]
		aplicar_troca(documento, operacao.posicao, operacao.posicao + operacao.tamanho_removido, texto_inserido(historico, operacao)) or_return
		historico.aplicadas = i + 1
	}
	ultima := historico.operacoes[fim - 1]
	colocar_cursor(documento, ultima.posicao + ultima.tamanho_inserido)
	fechar_grupo(historico)
	return true, nil
}

// Liga o realce de sintaxe (ou desliga, com nil) e descarta o cache anterior.
definir_linguagem :: proc(documento: ^Documento, linguagem: ^Linguagem) -> runtime.Allocator_Error {
	destruir_realce(&documento.realce)
	documento.realce = {fim_edicao = -1}
	if linguagem == nil {
		return nil
	}
	documento.realce = criar_realce(linguagem, total_linhas(&documento.indice)) or_return
	return nil
}

@(private)
aplicar_troca :: proc(documento: ^Documento, inicio, fim: int, texto: []u8) -> runtime.Allocator_Error {
	registrar_alteracao(documento, inicio, fim, texto) or_return
	recomecar_contagem(&documento.contagem)
	linha := linha_de_posicao(&documento.indice, inicio)
	linhas_antes := total_linhas(&documento.indice)
	if fim > inicio {
		apagar(&documento.buffer, inicio, fim - inicio)
		indice_apos_remocao(&documento.indice, inicio, fim - inicio)
	}
	removidas := linhas_antes - total_linhas(&documento.indice)
	if len(texto) > 0 {
		inserir(&documento.buffer, inicio, texto) or_return
		indice_apos_insercao(&documento.indice, inicio, texto) or_return
	}
	inseridas := total_linhas(&documento.indice) - linhas_antes + removidas
	return realce_apos_troca(&documento.realce, linha, removidas, inseridas)
}

// Os bytes da linha, sem o final de linha. Só copia (para `rascunho`) quando a
// linha atravessa a lacuna.
texto_linha :: proc(documento: ^Documento, linha: int, rascunho: ^[dynamic]u8) -> []u8 {
	inicio := inicio_linha(&documento.indice, linha)
	fim := fim_visivel_linha(documento, linha)
	antes, depois := metades(&documento.buffer)
	if fim <= len(antes) {
		return antes[inicio:fim]
	}
	if inicio >= len(antes) {
		return depois[inicio - len(antes):fim - len(antes)]
	}
	resize(rascunho, fim - inicio)
	copiar_intervalo(&documento.buffer, inicio, fim, rascunho[:])
	return rascunho[:]
}

// Fim da linha sem o '\r' de um CRLF.
fim_visivel_linha :: proc(documento: ^Documento, linha: int) -> int {
	inicio := inicio_linha(&documento.indice, linha)
	fim := fim_linha(&documento.indice, linha, tamanho_texto(documento))
	if fim > inicio && fim < tamanho_texto(documento) && byte_em(&documento.buffer, fim - 1) == '\r' {
		return fim - 1
	}
	return fim
}

// Converte as quebras de linha de um texto colado para as do documento.
normalizar_quebras :: proc(texto: []u8, final: Final_De_Linha, alocador := context.allocator) -> (resultado: []u8, erro: runtime.Allocator_Error) {
	saida := make([dynamic]u8, 0, len(texto), alocador) or_return
	for i := 0; i < len(texto); i += 1 {
		valor := texto[i]
		if valor == '\r' && i + 1 < len(texto) && texto[i + 1] == '\n' {
			continue // o '\n' seguinte escreve a quebra
		}
		if valor == '\n' {
			if final == .CRLF {
				append(&saida, '\r') or_return
			}
		}
		append(&saida, valor) or_return
	}
	return saida[:], nil
}
