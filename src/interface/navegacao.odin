package interface

import "base:runtime"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:sync"
import "core:thread"

import "../arquivos"
import "../editor"

// Ir para a definição pelo arquivo tags do ctags, quando não há servidor de
// linguagem (ou ele não acha), e buscar as referências com o ag. Os
// resultados vão para uma aba de locais, como a *xref* do Emacs: uma linha
// "caminho:linha:coluna: texto" por resultado, e Enter abre a do cursor.

NOME_LISTA_LOCAIS :: "*locais*"

// Uma busca do ag rodando numa thread, para a interface não travar num
// projeto grande. Só `terminou` é lido pelas duas threads.
Busca_Externa :: struct {
	comando:  []string,
	pasta:    string,
	palavra:  string,
	thread:   ^thread.Thread,
	terminou: bool,
	estado:   os.Process_State,
	saida:    []u8,
	erro:     os.Error,
}

// F12 sem servidor de linguagem, ou quando ele não achou a definição.
ir_para_definicao_por_tags :: proc(app: ^Aplicacao) {
	palavra, tem_palavra := palavra_sob_cursor(app)
	if !tem_palavra {
		avisar(app, "ponha o cursor sobre um nome")
		return
	}
	tags, achou_tags := arquivos.achar_arquivo_tags(pasta_da_aba(aba_atual(app)))
	if !achou_tags {
		avisar(app, "definição não encontrada: sem servidor de linguagem nem arquivo tags (rode ctags -R na raiz do projeto)")
		return
	}
	conteudo, erro := os.read_entire_file(tags, context.temp_allocator)
	if erro != nil {
		avisar(app, "não foi possível ler ", tags, ": ", os.error_string(erro))
		return
	}
	achadas := make([dynamic]arquivos.Tag, context.temp_allocator)
	arquivos.procurar_tags(conteudo, palavra, &achadas)
	switch len(achadas) {
	case 0:
		avisar(app, "definição de ", palavra, " não está em ", tags)
	case 1:
		local := local_da_tag(os.dir(tags), achadas[0])
		abrir_local(app, local.caminho, local.linha, 0)
	case:
		mostrar_tags(app, tags, palavra, achadas[:])
	}
}

// Shift+F12: o ag procura a palavra inteira, com essa grafia, no projeto.
buscar_referencias :: proc(app: ^Aplicacao) {
	if app.busca != nil {
		avisar(app, "uma busca de referências já está em andamento")
		return
	}
	palavra, tem_palavra := palavra_sob_cursor(app)
	if !tem_palavra {
		avisar(app, "ponha o cursor sobre um nome")
		return
	}
	ag, achou_ag := arquivos.achar_programa("ag")
	if !achou_ag {
		avisar(app, "ag não encontrado (brew install the_silver_searcher)")
		return
	}
	busca := new(Busca_Externa)
	busca.palavra = strings.clone(palavra)
	busca.pasta = strings.clone(raiz_da_aba(aba_atual(app)))
	// A pasta vai explícita: sem ela, o ag lê o stdin quando ele não é um terminal.
	busca.comando = make([]string, 8)
	busca.comando[0] = strings.clone(ag)
	busca.comando[1] = "--vimgrep"
	busca.comando[2] = "--literal"
	busca.comando[3] = "--word-regexp"
	busca.comando[4] = "--case-sensitive"
	busca.comando[5] = "--"
	busca.comando[6] = busca.palavra
	busca.comando[7] = "."
	busca.thread = thread.create_and_start_with_poly_data(busca, rodar_busca)
	app.busca = busca
	avisar(app, "buscando referências a ", palavra, "...")
}

// A cada quadro: se a busca terminou, mostra o resultado.
processar_busca :: proc(app: ^Aplicacao) {
	busca := app.busca
	if busca == nil || !sync.atomic_load(&busca.terminou) {
		return
	}
	app.busca = nil
	defer destruir_busca(busca)
	switch {
	case busca.erro != nil:
		avisar(app, "não foi possível rodar o ag: ", os.error_string(busca.erro))
	case len(busca.saida) == 0:
		// O ag sai com 1 quando não acha nada, e com mais que isso num erro.
		avisar(app, busca.estado.exit_code > 1 ? "o ag falhou ao buscar " : "nenhuma referência a ", busca.palavra)
	case:
		titulo := strings.concatenate({"referências a ", busca.palavra, " em ", busca.pasta}, context.temp_allocator)
		mostrar_locais(app, titulo, busca.pasta, busca.saida)
	}
}

// No encerramento: espera a busca acabar, para não deixar a thread solta.
encerrar_busca :: proc(app: ^Aplicacao) {
	if app.busca == nil {
		return
	}
	thread.join(app.busca.thread)
	destruir_busca(app.busca)
	app.busca = nil
}

eh_lista_locais :: proc(aba: ^Aba) -> bool {
	return aba.raiz_locais != ""
}

// Enter abre o local da linha do cursor. Devolve true se a aba atual é uma
// lista de locais: aí nada mais trata a digitação.
processar_teclas_locais :: proc(app: ^Aplicacao, modificadores: Modificadores) -> bool {
	aba := aba_atual(app)
	if !eh_lista_locais(aba) {
		return false
	}
	descartar_caracteres_digitados()
	if !modificadores.comando && (acionada(.ENTER) || acionada(.KP_ENTER)) {
		abrir_local_sob_cursor(app, aba)
	}
	return true
}

// Cabeçalho apagado, caminho e números coloridos, no lugar do realce de sintaxe.
tokens_dos_locais :: proc(linha: int, texto: []u8, tokens: ^[dynamic]editor.Token) {
	clear(tokens)
	if linha == 0 {
		append(tokens, editor.Token{0, len(texto), .Comentario})
		return
	}
	local, ok := arquivos.ler_local(string(texto))
	if !ok {
		return
	}
	fim_caminho := len(local.caminho)
	append(tokens, editor.Token{0, fim_caminho, .Tipo})
	// "linha" ou "linha:coluna", entre o caminho e o ":" antes do texto.
	fim_numeros := fim_caminho + 1 + strings.index_byte(string(texto[fim_caminho + 1:]), ':')
	if local.coluna > 0 {
		fim_numeros += 1 + strings.index_byte(string(texto[fim_numeros + 1:]), ':')
	}
	append(tokens, editor.Token{fim_caminho + 1, fim_numeros, .Numero})
}

@(private)
rodar_busca :: proc(busca: ^Busca_Externa) {
	saida, erros: []u8
	busca.estado, saida, erros, busca.erro = os.process_exec({command = busca.comando, working_dir = busca.pasta}, runtime.heap_allocator())
	delete(erros, runtime.heap_allocator())
	busca.saida = saida
	sync.atomic_store(&busca.terminou, true)
	acordar_interface()
}

@(private)
destruir_busca :: proc(busca: ^Busca_Externa) {
	thread.destroy(busca.thread)
	delete(busca.saida, runtime.heap_allocator())
	delete(busca.comando[0])
	delete(busca.comando)
	delete(busca.palavra)
	delete(busca.pasta)
	free(busca)
}

// A pasta onde buscar: a raiz do projeto do arquivo ou da pasta mostrada.
@(private)
raiz_da_aba :: proc(aba: ^Aba) -> string {
	if aba.caminho != "" {
		return raiz_do_projeto(aba.caminho)
	}
	dentro, _ := os.join_path({pasta_da_aba(aba), "."}, context.temp_allocator)
	return raiz_do_projeto(dentro)
}

@(private)
palavra_sob_cursor :: proc(app: ^Aplicacao) -> (string, bool) {
	documento := documento_atual(app)
	inicio, fim := editor.limites_palavra(documento, documento.cursor.posicao)
	if inicio == fim {
		return "", false
	}
	texto, erro := editor.clonar_intervalo(&documento.buffer, inicio, fim, context.temp_allocator)
	if erro != nil || editor.classe_de(texto[0]) != .Palavra {
		return "", false
	}
	return string(texto), true
}

@(private)
local_da_tag :: proc(pasta_tags: string, tag: arquivos.Tag) -> (local: arquivos.Local) {
	local.caminho = tag.arquivo
	if !strings.has_prefix(tag.arquivo, "/") {
		local.caminho, _ = os.join_path({pasta_tags, tag.arquivo}, context.temp_allocator)
	}
	conteudo, erro := os.read_entire_file(local.caminho, context.temp_allocator)
	if erro == nil {
		local.linha, _ = arquivos.linha_do_endereco(conteudo, tag.endereco)
	}
	return
}

// Várias definições com o nome: a lista, com o texto de cada linha.
@(private)
mostrar_tags :: proc(app: ^Aplicacao, tags, palavra: string, achadas: []arquivos.Tag) {
	pasta_tags := os.dir(tags)
	corpo := strings.builder_make(context.temp_allocator)
	for tag in achadas {
		texto := ""
		numero := 0
		caminho, _ := os.join_path({pasta_tags, tag.arquivo}, context.temp_allocator)
		if conteudo, erro := os.read_entire_file(caminho, context.temp_allocator); erro == nil {
			numero, texto = arquivos.linha_do_endereco(conteudo, tag.endereco)
		}
		strings.write_string(&corpo, tag.arquivo)
		strings.write_byte(&corpo, ':')
		strings.write_int(&corpo, max(numero, 1))
		strings.write_string(&corpo, ":1:")
		strings.write_string(&corpo, texto)
		strings.write_byte(&corpo, '\n')
	}
	titulo := strings.concatenate({"definições de ", palavra, " em ", tags}, context.temp_allocator)
	mostrar_locais(app, titulo, pasta_tags, corpo.buf[:])
}

// Uma só aba de locais, reaproveitada a cada busca.
@(private)
mostrar_locais :: proc(app: ^Aplicacao, titulo, raiz: string, corpo: []u8) {
	texto := strings.builder_make(context.temp_allocator)
	strings.write_string(&texto, titulo)
	strings.write_byte(&texto, '\n')
	strings.write_bytes(&texto, corpo)
	documento, erro := editor.criar_documento(texto.buf[:])
	if erro != nil {
		avisar(app, "memória insuficiente para mostrar os resultados")
		return
	}
	documento.somente_leitura = true
	aba := aba_de_locais(app)
	editor.destruir_documento(&aba.documento)
	aba.documento = documento
	delete(aba.raiz_locais)
	aba.raiz_locais = strings.clone(raiz)
	aba.rolagem = {}
	editor.colocar_cursor(&aba.documento, editor.inicio_linha(&aba.documento.indice, min(1, editor.total_linhas(&aba.documento.indice) - 1)))
	contagem: [24]u8
	avisar(app, strconv.write_int(contagem[:], i64(editor.total_linhas(&aba.documento.indice) - 1), 10), " resultados")
}

@(private)
aba_de_locais :: proc(app: ^Aplicacao) -> ^Aba {
	for aba, i in app.abas {
		if eh_lista_locais(aba) {
			app.atual = i
			return aba
		}
	}
	return nova_aba(app)
}

@(private)
abrir_local_sob_cursor :: proc(app: ^Aplicacao, aba: ^Aba) {
	documento := &aba.documento
	linha := editor.linha_de_posicao(&documento.indice, documento.cursor.posicao)
	rascunho := make([dynamic]u8, context.temp_allocator)
	local, ok := arquivos.ler_local(string(editor.texto_linha(documento, linha, &rascunho)))
	if linha == 0 || !ok {
		return
	}
	caminho := local.caminho
	if !strings.has_prefix(caminho, "/") {
		caminho, _ = os.join_path({aba.raiz_locais, caminho}, context.temp_allocator)
	}
	abrir_local(app, caminho, local.linha, local.coluna)
}

// Linha e coluna contam de 1; coluna 0 é o começo da linha.
@(private)
abrir_local :: proc(app: ^Aplicacao, caminho: string, linha, coluna: int) {
	aba := abrir_aba(app, caminho)
	if aba == nil {
		return // abrir_aba já avisou
	}
	documento := &aba.documento
	indice_linha := clamp(linha - 1, 0, editor.total_linhas(&documento.indice) - 1)
	inicio := editor.inicio_linha(&documento.indice, indice_linha)
	editor.colocar_cursor(documento, min(inicio + max(coluna - 1, 0), editor.fim_visivel_linha(documento, indice_linha)))
	revelar_cursor(app)
}
