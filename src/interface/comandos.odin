package interface

import "base:runtime"
import "core:os"
import "core:strings"
import "core:time"
import "core:unicode/utf8"
import rl "vendor:raylib"

import "../editor"

PAUSA_FECHA_GRUPO :: 500 * time.Millisecond
INTERVALO_CLIQUE_DUPLO :: 400 * time.Millisecond

Modificadores :: struct {
	comando:  bool, // Cmd no macOS, Ctrl nos demais
	controle: bool,
	shift:    bool,
	alt:      bool,
}

ler_modificadores :: proc() -> Modificadores {
	when ODIN_OS == .Darwin {
		comando := rl.IsKeyDown(.LEFT_SUPER) || rl.IsKeyDown(.RIGHT_SUPER)
	} else {
		comando := rl.IsKeyDown(.LEFT_CONTROL) || rl.IsKeyDown(.RIGHT_CONTROL)
	}
	return {
		comando = comando,
		controle = rl.IsKeyDown(.LEFT_CONTROL) || rl.IsKeyDown(.RIGHT_CONTROL),
		shift = rl.IsKeyDown(.LEFT_SHIFT) || rl.IsKeyDown(.RIGHT_SHIFT),
		alt = rl.IsKeyDown(.LEFT_ALT) || rl.IsKeyDown(.RIGHT_ALT),
	}
}

// Pressionada agora ou repetindo por estar segura.
acionada :: proc(tecla: rl.KeyboardKey) -> bool {
	return rl.IsKeyPressed(tecla) || rl.IsKeyPressedRepeat(tecla)
}

processar_entrada :: proc(app: ^Aplicacao) {
	if app.confirmacao.ativa {
		processar_confirmacao(app)
		return
	}
	modificadores := ler_modificadores()
	if app.entrada.modo != .Nenhum && pediu_guia_atalhos(modificadores) {
		fechar_barra(app)
	}
	if app.entrada.modo != .Nenhum {
		processar_barra(app, modificadores)
		if modificadores.comando && acionada(.G) {
			repetir_busca(app, modificadores.shift ? .Anterior : .Proxima)
		}
		if app.entrada.modo == .Buscar && pediu_substituir(modificadores) {
			fechar_barra(app) // um aviso só aparece com a barra fechada
			abrir_substituicao(app)
		}
		processar_mouse(app, modificadores)
		return
	}
	if processar_teclas_completar(app) {
		processar_mouse(app, modificadores)
		return
	}
	if rl.IsKeyPressed(.ESCAPE) {
		fechar_hover(app)
	}
	processar_atalhos(app, modificadores)
	processar_movimento(app, modificadores)
	if !processar_teclas_diretorio(app, modificadores) && !processar_teclas_locais(app, modificadores) {
		processar_edicao(app, modificadores)
	}
	processar_mouse(app, modificadores)
	atualizar_completar(app)
	atualizar_hover(app)
}

@(private)
processar_confirmacao :: proc(app: ^Aplicacao) {
	for opcao in app.confirmacao.opcoes {
		if rl.IsKeyPressed(opcao.tecla) {
			executar_confirmacao(app, opcao.acao)
			return
		}
	}
	descartar_caracteres_digitados()
}

@(private)
processar_atalhos :: proc(app: ^Aplicacao, modificadores: Modificadores) {
	if rl.IsKeyPressed(.F1) {
		app.mostrar_desempenho = !app.mostrar_desempenho
	}
	if rl.IsKeyPressed(.F12) && modificadores.shift {
		buscar_referencias(app)
		return
	}
	if rl.IsKeyPressed(.F12) {
		pedir_definicao(app)
		return
	}
	if modificadores.controle && rl.IsKeyPressed(.SPACE) {
		pedir_completar(app, .A_Pedido)
		return
	}
	// Ctrl+H como no Emacs. Vem antes do teste de Cmd porque, fora do macOS, Ctrl é o Cmd.
	if pediu_guia_atalhos(modificadores) {
		abrir_guia_atalhos(app)
		return
	}
	when ODIN_OS == .Darwin {
		// No macOS, Ctrl+Tab não colide com o Cmd usado nos demais atalhos.
		if (rl.IsKeyDown(.LEFT_CONTROL) || rl.IsKeyDown(.RIGHT_CONTROL)) && acionada(.TAB) {
			trocar_aba(app, modificadores.shift ? -1 : 1)
			return
		}
	}
	if !modificadores.comando {
		return
	}
	documento := documento_atual(app)
	if numero := tecla_numerica(); numero > 0 {
		app.atual = min(numero, len(app.abas)) - 1
		return
	}
	switch {
	case rl.IsKeyPressed(.S) && modificadores.shift:
		abrir_barra(app, .Salvar_Como)
	case rl.IsKeyPressed(.S):
		editor.fechar_grupo(&documento.historico)
		salvar(app, aba_atual(app))
	case rl.IsKeyPressed(.O):
		abrir_barra(app, .Abrir)
	case rl.IsKeyPressed(.D):
		aba := aba_atual(app)
		abrir_diretorio(app, pasta_da_aba(aba), aba.caminho != "" ? os.base(aba.caminho) : "")
	case rl.IsKeyPressed(.N):
		nova_aba(app)
	case rl.IsKeyPressed(.W):
		pedir_para_fechar_aba(app, aba_atual(app))
	case pediu_substituir(modificadores):
		abrir_substituicao(app)
	case rl.IsKeyPressed(.F):
		abrir_barra(app, .Buscar)
	case rl.IsKeyPressed(.I) && modificadores.shift:
		alternar_completar_automatico(app)
	// Alternativa ao Ctrl+Espaço, que no macOS costuma ser do Raycast ou da troca de teclado.
	case rl.IsKeyPressed(.I):
		pedir_completar(app, .A_Pedido)
	case rl.IsKeyPressed(.K):
		pedir_hover(app)
	case acionada(.G):
		repetir_busca(app, modificadores.shift ? .Anterior : .Proxima)
	case acionada(.RIGHT_BRACKET) && modificadores.shift:
		trocar_aba(app, 1)
	case acionada(.LEFT_BRACKET) && modificadores.shift:
		trocar_aba(app, -1)
	case rl.IsKeyPressed(.A):
		documento.cursor.ancora = 0
		documento.cursor.posicao = editor.tamanho_texto(documento)
	case acionada(.Z) && modificadores.shift, acionada(.Y):
		executar_historico(app, editor.refazer)
	case acionada(.Z):
		executar_historico(app, editor.desfazer)
	case rl.IsKeyPressed(.C):
		copiar(app)
	case rl.IsKeyPressed(.X):
		recortar(app)
	case acionada(.V):
		colar(app)
	}
}

@(private)
pediu_guia_atalhos :: proc(modificadores: Modificadores) -> bool {
	return modificadores.controle && rl.IsKeyPressed(.H)
}

@(private)
pediu_substituir :: proc(modificadores: Modificadores) -> bool {
	return modificadores.comando && modificadores.alt && rl.IsKeyPressed(.F)
}

@(private)
trocar_aba :: proc(app: ^Aplicacao, passo: int) {
	app.atual = (app.atual + passo + len(app.abas)) % len(app.abas)
}

// 1 a 9 com Cmd escolhem a aba; 0 se nenhuma dessas teclas foi pressionada.
@(private)
tecla_numerica :: proc() -> int {
	for numero in 1 ..= 9 {
		if rl.IsKeyPressed(rl.KeyboardKey(int(rl.KeyboardKey.ZERO) + numero)) {
			return numero
		}
	}
	return 0
}

@(private)
executar_historico :: proc(app: ^Aplicacao, acao: proc(documento: ^editor.Documento) -> (bool, runtime.Allocator_Error)) {
	if documento_atual(app).somente_leitura {
		return
	}
	if _, erro := acao(documento_atual(app)); erro != nil {
		avisar(app, "memória insuficiente para desfazer/refazer")
	}
	revelar_cursor(app)
}

// Sem seleção, copia a linha inteira.
@(private)
intervalo_da_area_de_transferencia :: proc(documento: ^editor.Documento) -> (inicio, fim: int) {
	if editor.tem_selecao(documento.cursor) {
		return editor.selecao(documento.cursor)
	}
	return editor.limites_linha(documento, documento.cursor.posicao)
}

@(private)
copiar :: proc(app: ^Aplicacao) {
	documento := documento_atual(app)
	inicio, fim := intervalo_da_area_de_transferencia(documento)
	texto, erro := editor.clonar_intervalo(&documento.buffer, inicio, fim, context.temp_allocator)
	if erro != nil {
		avisar(app, "memória insuficiente para copiar")
		return
	}
	// O raylib recebe uma string C: um byte nulo no meio corta o texto copiado.
	rl.SetClipboardText(strings.clone_to_cstring(string(texto), context.temp_allocator))
}

@(private)
recortar :: proc(app: ^Aplicacao) {
	documento := documento_atual(app)
	if documento.somente_leitura {
		copiar(app)
		return
	}
	inicio, fim := intervalo_da_area_de_transferencia(documento)
	copiar(app)
	documento.cursor.ancora = inicio
	documento.cursor.posicao = fim
	editor.fechar_grupo(&documento.historico)
	digitar(app, nil)
}

@(private)
colar :: proc(app: ^Aplicacao) {
	if documento_atual(app).somente_leitura {
		return
	}
	texto := string(rl.GetClipboardText())
	normalizado, erro := editor.normalizar_quebras(transmute([]u8)texto, documento_atual(app).final_de_linha, context.temp_allocator)
	if erro != nil {
		avisar(app, "memória insuficiente para colar")
		return
	}
	editor.fechar_grupo(&documento_atual(app).historico)
	digitar(app, normalizado)
}

@(private)
processar_movimento :: proc(app: ^Aplicacao, modificadores: Modificadores) {
	movimento, ok := movimento_da_tecla(modificadores)
	if !ok {
		return
	}
	documento := documento_atual(app)
	editor.fechar_grupo(&documento.historico)
	linhas_pagina := linhas_visiveis(app)
	if modificadores.shift {
		editor.estender_selecao(documento, movimento, linhas_pagina)
	} else if editor.tem_selecao(documento.cursor) && (movimento == .Esquerda || movimento == .Direita) {
		// Com seleção, ← e → só recolhem a seleção para a ponta correspondente.
		inicio, fim := editor.selecao(documento.cursor)
		editor.colocar_cursor(documento, movimento == .Esquerda ? inicio : fim)
	} else {
		editor.mover_cursor(documento, movimento, linhas_pagina)
	}
	revelar_cursor(app)
}

@(private)
movimento_da_tecla :: proc(modificadores: Modificadores) -> (editor.Movimento, bool) {
	switch {
	case acionada(.LEFT):
		if modificadores.comando do return .Inicio_Linha, true
		if modificadores.alt do return .Palavra_Esquerda, true
		return .Esquerda, true
	case acionada(.RIGHT):
		if modificadores.comando do return .Fim_Linha, true
		if modificadores.alt do return .Palavra_Direita, true
		return .Direita, true
	case acionada(.UP):
		return modificadores.comando ? .Inicio_Texto : .Cima, true
	case acionada(.DOWN):
		return modificadores.comando ? .Fim_Texto : .Baixo, true
	case acionada(.HOME):
		return modificadores.comando ? .Inicio_Texto : .Inicio_Linha, true
	case acionada(.END):
		return modificadores.comando ? .Fim_Texto : .Fim_Linha, true
	case acionada(.PAGE_UP):
		return .Pagina_Cima, true
	case acionada(.PAGE_DOWN):
		return .Pagina_Baixo, true
	}
	return {}, false
}

@(private)
processar_edicao :: proc(app: ^Aplicacao, modificadores: Modificadores) {
	documento := documento_atual(app)
	if documento.somente_leitura {
		if tentou_editar() {
			avisar(app, "documento somente leitura")
		}
		descartar_caracteres_digitados()
		return
	}

	// Ctrl também fica de fora: no macOS ele só faz atalhos (Ctrl+Espaço).
	if !modificadores.comando && !modificadores.controle {
		ultimo: rune
		for caractere := proximo_caractere(); caractere != 0; caractere = proximo_caractere() {
			codificado, tamanho := utf8.encode_rune(caractere)
			digitar(app, codificado[:tamanho])
			ultimo = caractere
		}
		if ultimo != 0 {
			completar_ao_digitar(app, ultimo)
		}
	} else {
		descartar_caracteres_digitados()
	}

	switch {
	// Cmd+Enter é da barra de substituir: apertado uma vez a mais, não quebra a linha.
	case !modificadores.comando && (acionada(.ENTER) || acionada(.KP_ENTER)):
		quebrar_linha(app)
	case acionada(.TAB):
		digitar(app, {'\t'})
	case acionada(.BACKSPACE):
		apagar_para(app, modificadores.alt ? .Palavra_Esquerda : (modificadores.comando ? .Inicio_Linha : .Esquerda))
	case acionada(.DELETE):
		apagar_para(app, modificadores.alt ? .Palavra_Direita : .Direita)
	}
}

@(private)
tentou_editar :: proc() -> bool {
	return rl.GetCharPressed() != 0 || rl.IsKeyPressed(.ENTER) || rl.IsKeyPressed(.BACKSPACE) || rl.IsKeyPressed(.DELETE) || rl.IsKeyPressed(.TAB)
}

@(private)
descartar_caracteres_digitados :: proc() {
	for rl.GetCharPressed() != 0 {}
}

// Substitui a seleção (se houver) pelo texto e põe o cursor depois dele.
// Uma pausa na digitação fecha o passo de desfazer.
digitar :: proc(app: ^Aplicacao, texto: []u8) {
	documento := documento_atual(app)
	if time.tick_since(app.ultima_edicao) > PAUSA_FECHA_GRUPO {
		editor.fechar_grupo(&documento.historico)
	}
	app.ultima_edicao = time.tick_now()
	inicio, fim := editor.selecao(documento.cursor)
	if erro := editor.substituir_intervalo(documento, inicio, fim, texto); erro != nil {
		avisar(app, "memória insuficiente para editar")
		return
	}
	editor.colocar_cursor(documento, inicio + len(texto))
	revelar_cursor(app)
}

// Enter repete a indentação da linha atual.
@(private)
quebrar_linha :: proc(app: ^Aplicacao) {
	documento := documento_atual(app)
	inicio_selecao, _ := editor.selecao(documento.cursor)
	linha := editor.linha_de_posicao(&documento.indice, inicio_selecao)
	inicio := editor.inicio_linha(&documento.indice, linha)
	fim_indentacao := inicio
	for fim_indentacao < inicio_selecao && editor.eh_espaco(editor.byte_em(&documento.buffer, fim_indentacao)) {
		fim_indentacao += 1
	}

	texto := make([dynamic]u8, context.temp_allocator)
	append(&texto, editor.texto_final_de_linha(documento))
	indentacao := make([]u8, fim_indentacao - inicio, context.temp_allocator)
	editor.copiar_intervalo(&documento.buffer, inicio, fim_indentacao, indentacao)
	append(&texto, ..indentacao)
	digitar(app, texto[:])
}

@(private)
apagar_para :: proc(app: ^Aplicacao, movimento: editor.Movimento) {
	documento := documento_atual(app)
	if !editor.tem_selecao(documento.cursor) {
		documento.cursor.ancora = editor.destino_movimento(documento, movimento, 0)
	}
	digitar(app, nil)
}

@(private)
processar_mouse :: proc(app: ^Aplicacao, modificadores: Modificadores) {
	roda := rl.GetMouseWheelMoveV()
	if roda != {} {
		rolar(app, -roda.x * app.fonte.largura * VELOCIDADE_ROLAGEM, -roda.y * app.fonte.altura_linha * VELOCIDADE_ROLAGEM)
	}

	mouse := rl.GetMousePosition()
	if rl.IsMouseButtonPressed(.LEFT) && mouse.y < altura_abas(app) {
		if indice, ok := aba_no_ponto(app, mouse.x); ok {
			// A barra guarda posições e caminhos da aba em que foi aberta.
			if indice != app.atual && app.entrada.modo != .Nenhum {
				fechar_barra(app)
			}
			app.atual = indice
		}
		return
	}
	if rl.IsMouseButtonPressed(.LEFT) && dentro_do_texto(app, mouse) {
		clicar(app, posicao_do_ponto(app, mouse), modificadores)
	} else if app.selecionando && rl.IsMouseButtonDown(.LEFT) {
		documento_atual(app).cursor.posicao = posicao_do_ponto(app, mouse)
		documento_atual(app).cursor.coluna_desejada = editor.SEM_COLUNA_DESEJADA
		revelar_cursor(app)
	}
	if rl.IsMouseButtonReleased(.LEFT) {
		app.selecionando = false
	}
}

@(private)
clicar :: proc(app: ^Aplicacao, posicao: int, modificadores: Modificadores) {
	documento := documento_atual(app)
	editor.fechar_grupo(&documento.historico)
	clique_duplo := time.tick_since(app.ultimo_clique) < INTERVALO_CLIQUE_DUPLO && posicao == app.posicao_clique
	app.ultimo_clique = time.tick_now()
	app.posicao_clique = posicao

	switch {
	case clique_duplo:
		inicio, fim := editor.limites_palavra(documento, posicao)
		documento.cursor.ancora = inicio
		documento.cursor.posicao = fim
		app.ultimo_clique = {} // um terceiro clique começa do zero
		return
	case modificadores.shift:
		documento.cursor.posicao = posicao
	case modificadores.comando:
		editor.colocar_cursor(documento, posicao)
		pedir_definicao(app)
		return
	case:
		editor.colocar_cursor(documento, posicao)
	}
	app.selecionando = true
}
