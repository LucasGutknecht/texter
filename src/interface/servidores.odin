package interface

import "core:os"
import "core:strconv"
import "core:strings"
import "core:time"
when ODIN_OS == .Windows {
	import win32 "core:sys/windows"
	import rl "vendor:raylib"
}

import "../arquivos"
import "../editor"
import "../lsp"

// Servidor de linguagem por linguagem do realce (Linguagem.nome).
Servidor_Linguagem :: struct {
	linguagem:    string,
	comando:      []string,
	id_linguagem: string, // languageId do LSP
}

SERVIDORES := [?]Servidor_Linguagem{
	{"Odin", {"ols"}, "odin"},
}

// Arquivos que marcam a raiz de um projeto; sem nenhum, a pasta do arquivo.
MARCADORES_RAIZ := [?]string{"ols.json", ".git"}

MAXIMO_REINICIOS :: 3
ESPERA_BASE_REINICIO :: time.Second // dobra a cada reinício

Diagnostico_Aba :: struct {
	intervalo:  lsp.Intervalo,
	severidade: int,
	mensagem:   string, // da aba
}

// O GLFW dentro da biblioteca estática do raylib tem glfwPostEmptyEvent, que
// o raylib não expõe. A declaração só precisa de uma biblioteca já ligada
// para existir; quem fornece o símbolo é o libraylib.a.
when ODIN_OS == .Windows {
	// A fila de mensagens do HWND acorda o glfwWaitEvents da janela.
	acordar_interface :: proc "c" () {
		win32.PostMessageW(win32.HWND(rl.GetWindowHandle()), 0, 0, 0)
	}
} else {
	foreign import glfw_do_raylib "system:Cocoa.framework"

	@(default_calling_convention = "c")
	foreign glfw_do_raylib {
		glfwPostEmptyEvent :: proc() ---
	}

	// Chamado pela thread de leitura do LSP: tira a interface da espera por eventos.
	acordar_interface :: proc "c" () {
		glfwPostEmptyEvent()
	}
}

// Liga a aba ao servidor da linguagem dela (iniciando-o, se preciso). Sem
// servidor configurado ou se ele não sobe, a aba segue sem LSP.
conectar_servidor :: proc(app: ^Aplicacao, aba: ^Aba) {
	desconectar_servidor(aba)
	linguagem := aba.documento.realce.linguagem
	if linguagem == nil || aba.caminho == "" {
		return
	}
	for &servidor in SERVIDORES {
		if servidor.linguagem != linguagem.nome {
			continue
		}
		cliente := cliente_para(app, servidor.comando, raiz_do_projeto(aba.caminho))
		if cliente == nil {
			return
		}
		aba.cliente = cliente
		aba.id_linguagem = servidor.id_linguagem
		aba.uri = strings.clone(lsp.uri_de_caminho(aba.caminho))
		aba.documento.colunas_utf16 = true // vale até o servidor dizer que aceita UTF-8
		return
	}
}

desconectar_servidor :: proc(aba: ^Aba) {
	if aba.cliente != nil && aba.aberta_no_servidor {
		lsp.fechar_documento(aba.cliente, aba.uri)
	}
	aba.cliente = nil
	aba.aberta_no_servidor = false
	delete(aba.uri)
	aba.uri = ""
	limpar_diagnosticos(aba)
}

@(private)
cliente_para :: proc(app: ^Aplicacao, comando: []string, raiz: string) -> ^lsp.Cliente {
	for cliente in app.clientes {
		if cliente.comando[0] == comando[0] && cliente.pasta_raiz == raiz {
			return cliente
		}
	}
	garantir_path_do_shell(app)
	cliente, erro := lsp.iniciar_cliente(comando, raiz, acordar_interface)
	if erro != nil {
		avisar(app, "servidor de linguagem ", comando[0], " não iniciou: ", os.error_string(erro))
		return nil
	}
	append(&app.clientes, cliente)
	return cliente
}

// Só na primeira vez que um servidor é preciso, para não atrasar a abertura do editor.
@(private)
garantir_path_do_shell :: proc(app: ^Aplicacao) {
	if app.path_do_shell_lido || !arquivos.aberto_fora_do_terminal() {
		return
	}
	app.path_do_shell_lido = true
	if erro := arquivos.adotar_path_do_shell(); erro != nil {
		avisar(app, "não foi possível ler o PATH do shell: ", os.error_string(erro))
	}
}

@(private)
raiz_do_projeto :: proc(caminho: string) -> string {
	pasta := os.dir(caminho)
	for atual := pasta; atual != "" && atual != "/"; atual = os.dir(atual) {
		for marcador in MARCADORES_RAIZ {
			candidato, _ := os.join_path({atual, marcador}, context.temp_allocator)
			if os.exists(candidato) {
				return atual
			}
		}
		if os.dir(atual) == atual {
			break
		}
	}
	return pasta
}

// Envia ao servidor o que mudou na aba desde o último envio. Aba ainda não
// aberta no servidor (início ou reinício dele) recebe o texto inteiro, que já
// inclui essas mudanças.
sincronizar_servidor :: proc(aba: ^Aba) {
	cliente := aba.cliente
	if cliente == nil || cliente.estado != .Pronto {
		return
	}
	aba.documento.colunas_utf16 = cliente.utf16
	if !aba.aberta_no_servidor {
		aba.versao = 1
		lsp.abrir_documento(cliente, aba.uri, aba.id_linguagem, aba.versao, texto_inteiro(&aba.documento))
		aba.aberta_no_servidor = true
		return
	}
	alteracoes := &aba.documento.alteracoes
	if len(alteracoes.lista) == 0 {
		return
	}
	aba.versao += 1
	if cliente.sincronizacao != .Incremental {
		lsp.substituir_documento(cliente, aba.uri, aba.versao, texto_inteiro(&aba.documento))
		return
	}
	mudancas := make([]lsp.Mudanca, len(alteracoes.lista), context.temp_allocator)
	for alteracao, i in alteracoes.lista {
		mudancas[i] = {
			intervalo = {posicao_do_editor(alteracao.inicio, cliente.utf16), posicao_do_editor(alteracao.fim, cliente.utf16)},
			texto     = string(editor.texto_da_alteracao(alteracoes, alteracao)),
		}
	}
	lsp.alterar_documento(cliente, aba.uri, aba.versao, mudancas)
}

// Trata as mensagens que chegaram e reinicia servidores que caíram.
processar_servidores :: proc(app: ^Aplicacao) {
	eventos := make([dynamic]lsp.Evento, context.temp_allocator)
	for cliente in app.clientes {
		clear(&eventos)
		lsp.processar(cliente, &eventos)
		for evento in eventos {
			tratar_evento(app, cliente, evento)
		}
		reiniciar_se_preciso(app, cliente)
	}
}

@(private)
tratar_evento :: proc(app: ^Aplicacao, cliente: ^lsp.Cliente, evento: lsp.Evento) {
	switch valor in evento {
	case lsp.Evento_Diagnosticos:
		for aba in app.abas {
			if aba.cliente == cliente && aba.uri == valor.uri {
				guardar_diagnosticos(aba, valor.itens)
			}
		}
	case lsp.Evento_Completar:
		receber_completar(app, valor)
	case lsp.Evento_Hover:
		receber_hover(app, valor)
	case lsp.Evento_Definicao:
		receber_definicao(app, cliente, valor)
	case lsp.Evento_Mensagem:
		avisar(app, cliente.comando[0], ": ", valor.texto)
	case lsp.Evento_Caiu:
		for aba in app.abas {
			if aba.cliente == cliente {
				aba.aberta_no_servidor = false
				limpar_diagnosticos(aba)
			}
		}
		if cliente.reinicios >= MAXIMO_REINICIOS {
			vezes: [4]u8
			avisar(app, cliente.comando[0], " caiu ", strconv.write_int(vezes[:], MAXIMO_REINICIOS + 1, 10), " vezes e foi desligado; o editor segue sem ele")
		} else {
			avisar(app, cliente.comando[0], " caiu; reiniciando")
		}
	}
}

@(private)
reiniciar_se_preciso :: proc(app: ^Aplicacao, cliente: ^lsp.Cliente) {
	if cliente.estado != .Morto || cliente.reinicios >= MAXIMO_REINICIOS {
		return
	}
	espera := ESPERA_BASE_REINICIO * time.Duration(1 << uint(cliente.reinicios))
	if time.tick_since(cliente.caiu_em) < espera {
		app.redesenhar_logo = true // continua rodando quadros até a hora de reiniciar
		return
	}
	if erro := lsp.reiniciar_cliente(cliente); erro != nil {
		avisar(app, cliente.comando[0], " não reiniciou: ", os.error_string(erro))
	}
}

encerrar_servidores :: proc(app: ^Aplicacao) {
	for cliente in app.clientes {
		lsp.encerrar_cliente(cliente)
	}
	delete(app.clientes)
}

guardar_diagnosticos :: proc(aba: ^Aba, itens: []lsp.Diagnostico) {
	limpar_diagnosticos(aba)
	for item in itens {
		append(&aba.diagnosticos, Diagnostico_Aba{item.intervalo, item.severidade, strings.clone(item.mensagem)})
	}
}

limpar_diagnosticos :: proc(aba: ^Aba) {
	for diagnostico in aba.diagnosticos {
		delete(diagnostico.mensagem)
	}
	clear(&aba.diagnosticos)
}

// Posição do servidor -> posição no texto, presa aos limites do documento.
posicao_do_servidor :: proc(documento: ^editor.Documento, posicao: lsp.Posicao, utf16: bool) -> int {
	linha := clamp(posicao.line, 0, editor.total_linhas(&documento.indice) - 1)
	rascunho := make([dynamic]u8, context.temp_allocator)
	texto := editor.texto_linha(documento, linha, &rascunho)
	coluna := utf16 ? editor.coluna_byte_de_utf16(texto, posicao.character) : min(posicao.character, len(texto))
	return editor.inicio_linha(&documento.indice, linha) + coluna
}

posicao_para_servidor :: proc(documento: ^editor.Documento, posicao: int, utf16: bool) -> lsp.Posicao {
	linha := editor.linha_de_posicao(&documento.indice, posicao)
	coluna := posicao - editor.inicio_linha(&documento.indice, linha)
	if utf16 {
		rascunho := make([dynamic]u8, context.temp_allocator)
		coluna = editor.coluna_utf16(editor.texto_linha(documento, linha, &rascunho), coluna)
	}
	return {linha, coluna}
}

@(private)
posicao_do_editor :: proc(posicao: editor.Posicao_Linha, utf16: bool) -> lsp.Posicao {
	return {posicao.linha, utf16 ? posicao.coluna_utf16 : posicao.coluna_byte}
}

texto_inteiro :: proc(documento: ^editor.Documento) -> string {
	texto, _ := editor.clonar_intervalo(&documento.buffer, 0, editor.tamanho_texto(documento), context.temp_allocator)
	return string(texto)
}

// O ols só republica diagnósticos ao salvar; até lá, as marcas acompanham as
// linhas inseridas ou removidas acima delas. As da própria linha editada ficam.
ajustar_diagnosticos :: proc(aba: ^Aba) {
	if len(aba.diagnosticos) == 0 {
		return
	}
	alteracoes := &aba.documento.alteracoes
	for alteracao in alteracoes.lista {
		inseridas := strings.count(string(editor.texto_da_alteracao(alteracoes, alteracao)), "\n")
		deslocamento := inseridas - (alteracao.fim.linha - alteracao.inicio.linha)
		if deslocamento == 0 {
			continue
		}
		for &diagnostico in aba.diagnosticos {
			if diagnostico.intervalo.start.line > alteracao.fim.linha {
				diagnostico.intervalo.start.line += deslocamento
				diagnostico.intervalo.end.line += deslocamento
			}
		}
	}
}

// O mais grave entre os que começam na linha.
diagnostico_na_linha :: proc(aba: ^Aba, linha: int) -> (achado: Diagnostico_Aba, achou: bool) {
	for diagnostico in aba.diagnosticos {
		if diagnostico.intervalo.start.line != linha {
			continue
		}
		if !achou || diagnostico.severidade < achado.severidade {
			achado = diagnostico
			achou = true
		}
	}
	return
}
