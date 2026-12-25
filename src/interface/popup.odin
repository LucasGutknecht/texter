package interface

import "core:strings"
import "core:unicode/utf8"
import rl "vendor:raylib"

import "../arquivos"
import "../editor"
import "../lsp"

ITENS_VISIVEIS_COMPLETAR :: 10
LINHAS_MAXIMAS_HOVER :: 16
COLUNAS_MAXIMAS_POPUP :: 80

Item_Popup :: struct {
	rotulo, texto, filtro, detalhe: string, // do popup
	tem_edicao:                     bool,
	intervalo:                      lsp.Intervalo,
}

Origem_Completar :: enum u8 {
	A_Pedido,   // Cmd+I
	Automatica, // ao digitar
}

// Lista de sugestões: pedida ao servidor e filtrada aqui pelo que se digita.
// Se o servidor avisa que ela está incompleta, cada mudança a pede de novo.
Popup_Completar :: struct {
	origem:           Origem_Completar,
	aguardando:       bool,
	incompleta:       bool,
	contexto:         int,
	aba:              ^Aba, // nil: fechada
	inicio_palavra:   int,
	posicao_abertura: int,
	posicao_pedida:   int, // onde estava o cursor no último pedido
	utf16:            bool,
	itens:            [dynamic]Item_Popup,
	visiveis:         [dynamic]int,
	selecionado:      int,
	andou_na_lista:   bool, // com as setas
	// Estado do último filtro: refiltrar só quando o texto ou o cursor mudam.
	posicao_filtrada: int,
	tamanho_filtrado: int,
}

// Fecha quando o cursor sai da posição em que foi pedida.
Caixa_Hover :: struct {
	contexto: int,
	aba:      ^Aba,
	posicao:  int,
	texto:    string, // vazio: fechada
}

completar_aberto :: proc(app: ^Aplicacao) -> bool {
	return len(app.completar.visiveis) > 0
}

pedir_completar :: proc(app: ^Aplicacao, origem: Origem_Completar) {
	aba := aba_atual(app)
	if !servidor_pronto(aba) {
		if origem == .A_Pedido {
			mostrar_no_cursor(app, "sem sugestões: nenhum servidor de linguagem pronto para este arquivo")
		}
		return
	}
	fechar_completar(app)
	popup := &app.completar
	cursor := aba.documento.cursor.posicao
	popup.origem = origem
	popup.aba = aba
	popup.utf16 = aba.cliente.utf16
	popup.inicio_palavra = inicio_da_palavra(&aba.documento, cursor)
	popup.posicao_abertura = cursor
	enviar_pedido_completar(app)
}

@(private)
servidor_pronto :: proc(aba: ^Aba) -> bool {
	return aba.cliente != nil && aba.cliente.estado == .Pronto
}

@(private)
enviar_pedido_completar :: proc(app: ^Aplicacao) {
	popup := &app.completar
	aba := popup.aba
	// Com a lista aberta, o servidor pode cair ou a aba ficar sem ele (salvar como).
	if !servidor_pronto(aba) {
		fechar_completar(app)
		return
	}
	// O servidor precisa do texto como está agora para sugerir na posição certa.
	consumir_alteracoes(app, aba)
	app.contador_pedidos += 1
	popup.aguardando = true
	popup.contexto = app.contador_pedidos
	popup.posicao_pedida = aba.documento.cursor.posicao
	posicao := posicao_para_servidor(&aba.documento, popup.posicao_pedida, popup.utf16)
	lsp.pedir_completar(aba.cliente, aba.uri, posicao, popup.contexto)
}

// Abre a lista depois de uma letra ou de um gatilho do servidor (como o ponto).
completar_ao_digitar :: proc(app: ^Aplicacao, caractere: rune) {
	if !app.preferencias.completar_automatico || !(eh_letra_de_palavra(caractere) || eh_gatilho_completar(app, caractere)) {
		return
	}
	documento := documento_atual(app)
	popup := &app.completar
	ja_acompanha_a_palavra := popup.aba == aba_atual(app) &&
		popup.inicio_palavra == inicio_da_palavra(documento, documento.cursor.posicao)
	if !ja_acompanha_a_palavra {
		pedir_completar(app, .Automatica)
	}
}

alternar_completar_automatico :: proc(app: ^Aplicacao) {
	fechar_completar(app)
	app.preferencias.completar_automatico = !app.preferencias.completar_automatico
	if erro := guardar_preferencias(app); erro != nil {
		avisar(app, "preferência não gravada, vale só até fechar o texter: ", arquivos.mensagem_erro(erro))
	}
	mostrar_no_cursor(app, app.preferencias.completar_automatico ? "completar automático ligado" : "completar automático desligado: use Cmd+I")
}

receber_completar :: proc(app: ^Aplicacao, evento: lsp.Evento_Completar) {
	popup := &app.completar
	if !popup.aguardando || evento.contexto != popup.contexto || popup.aba != aba_atual(app) {
		return // resposta de um pedido já abandonado
	}
	popup.aguardando = false
	popup.incompleta = evento.incompleta
	limpar_itens(popup)
	for item in evento.itens {
		append(&popup.itens, Item_Popup{
			rotulo = strings.clone(item.rotulo),
			texto = strings.clone(item.texto),
			filtro = strings.clone(item.filtro),
			detalhe = strings.clone(item.detalhe),
			tem_edicao = item.tem_edicao,
			intervalo = item.intervalo,
		})
	}
	filtrar_completar(popup)
	cursor := popup.aba.documento.cursor.posicao
	if popup.incompleta && cursor != popup.posicao_pedida {
		enviar_pedido_completar(app)
		return
	}
	if len(popup.visiveis) > 0 {
		return
	}
	if popup.origem == .A_Pedido && cursor == popup.posicao_abertura {
		avisar_sem_sugestao(app)
	}
	fechar_completar(app)
}

@(private)
avisar_sem_sugestao :: proc(app: ^Aplicacao) {
	digitado := texto_digitado(&app.completar)
	if digitado == "" {
		mostrar_no_cursor(app, "nenhuma sugestão aqui")
		return
	}
	mostrar_no_cursor(app, strings.concatenate({"nenhuma sugestão para \"", digitado, "\""}, context.temp_allocator))
}

fechar_completar :: proc(app: ^Aplicacao) {
	popup := &app.completar
	limpar_itens(popup)
	popup.aguardando = false
	popup.incompleta = false
	popup.selecionado = 0
	popup.andou_na_lista = false
	popup.aba = nil
}

@(private)
limpar_itens :: proc(popup: ^Popup_Completar) {
	for item in popup.itens {
		delete(item.rotulo)
		delete(item.texto)
		delete(item.filtro)
		delete(item.detalhe)
	}
	clear(&popup.itens)
	clear(&popup.visiveis)
}

destruir_popups :: proc(app: ^Aplicacao) {
	fechar_completar(app)
	delete(app.completar.itens)
	delete(app.completar.visiveis)
	delete(app.hover.texto)
}

// Depois de cada edição: refiltra pelo que foi digitado, ou fecha se o cursor
// saiu da palavra que estava sendo completada.
atualizar_completar :: proc(app: ^Aplicacao) {
	popup := &app.completar
	if popup.aba == nil {
		return
	}
	documento := &popup.aba.documento
	cursor := documento.cursor.posicao
	saiu := popup.aba != aba_atual(app) ||
		cursor < popup.inicio_palavra ||
		editor.linha_de_posicao(&documento.indice, cursor) != editor.linha_de_posicao(&documento.indice, popup.inicio_palavra) ||
		inicio_da_palavra(documento, cursor) != popup.inicio_palavra
	// Apagar o que abriu a lista automática não pode deixá-la aberta com tudo.
	apagou_a_abertura := popup.origem == .Automatica && cursor < popup.posicao_abertura
	if saiu || apagou_a_abertura {
		fechar_completar(app)
		return
	}
	mudou := cursor != popup.posicao_filtrada || editor.tamanho_texto(documento) != popup.tamanho_filtrado
	if !mudou {
		return
	}
	popup.selecionado = 0
	popup.andou_na_lista = false
	filtrar_completar(popup)
	switch {
	case popup.aguardando: // a resposta decide se a lista continua
	case popup.incompleta:
		enviar_pedido_completar(app)
	case len(popup.visiveis) == 0:
		fechar_completar(app)
	}
}

@(private)
eh_letra_de_palavra :: proc(caractere: rune) -> bool {
	return caractere >= utf8.RUNE_SELF || editor.classe_de(u8(caractere)) == .Palavra
}

eh_gatilho_completar :: proc(app: ^Aplicacao, caractere: rune) -> bool {
	cliente := aba_atual(app).cliente
	return cliente != nil && caractere < utf8.RUNE_SELF && strings.index_byte(cliente.gatilhos, u8(caractere)) >= 0
}

@(private)
filtrar_completar :: proc(popup: ^Popup_Completar) {
	documento := &popup.aba.documento
	popup.posicao_filtrada = documento.cursor.posicao
	popup.tamanho_filtrado = editor.tamanho_texto(documento)
	filtrar_itens(popup.itens[:], texto_digitado(popup), &popup.visiveis)
	popup.selecionado = clamp(popup.selecionado, 0, max(len(popup.visiveis) - 1, 0))
}

// Primeiro os que começam pelo termo, depois os que só o contêm, como
// GetScreenHeight para "height". Dentro de cada grupo vale a ordem do servidor.
@(private)
filtrar_itens :: proc(itens: []Item_Popup, termo: string, visiveis: ^[dynamic]int) {
	clear(visiveis)
	for item, i in itens {
		if arquivos.indice_sem_caixa(item.filtro, termo) == 0 {
			append(visiveis, i)
		}
	}
	for item, i in itens {
		if arquivos.indice_sem_caixa(item.filtro, termo) > 0 {
			append(visiveis, i)
		}
	}
}

// A parte da palavra que está antes do cursor.
@(private)
texto_digitado :: proc(popup: ^Popup_Completar) -> string {
	documento := &popup.aba.documento
	texto, _ := editor.clonar_intervalo(&documento.buffer, popup.inicio_palavra, documento.cursor.posicao, context.temp_allocator)
	return string(texto)
}

// Setas, Enter/Tab e Esc quando a lista está aberta; devolve true se consumiu a tecla.
processar_teclas_completar :: proc(app: ^Aplicacao) -> bool {
	if !completar_aberto(app) {
		return false
	}
	popup := &app.completar
	switch {
	case acionada(.DOWN):
		popup.selecionado = (popup.selecionado + 1) % len(popup.visiveis)
		popup.andou_na_lista = true
	case acionada(.UP):
		popup.selecionado = (popup.selecionado - 1 + len(popup.visiveis)) % len(popup.visiveis)
		popup.andou_na_lista = true
	case rl.IsKeyPressed(.ENTER) && !enter_aceita(popup):
		fechar_completar(app)
		return false
	case rl.IsKeyPressed(.ENTER), rl.IsKeyPressed(.TAB):
		aceitar_completar(app)
	case rl.IsKeyPressed(.ESCAPE):
		fechar_completar(app)
	case:
		return false
	}
	return true
}

// Se não aceita, o Enter quebra a linha: a lista automática que se abre em
// "case 1:" ou numa palavra já completa não pode engolir a tecla.
@(private)
enter_aceita :: proc(popup: ^Popup_Completar) -> bool {
	if popup.andou_na_lista {
		return true
	}
	digitado := texto_digitado(popup)
	if digitado == "" {
		return popup.origem == .A_Pedido
	}
	return digitado != popup.itens[popup.visiveis[popup.selecionado]].texto
}

@(private)
aceitar_completar :: proc(app: ^Aplicacao) {
	popup := &app.completar
	item := popup.itens[popup.visiveis[popup.selecionado]]
	documento := &popup.aba.documento
	// O servidor calculou o intervalo antes do que foi digitado depois do
	// pedido; o fim vai sempre até o cursor.
	inicio := popup.inicio_palavra
	if item.tem_edicao {
		inicio = min(posicao_do_servidor(documento, item.intervalo.start, popup.utf16), documento.cursor.posicao)
	}
	documento.cursor.ancora = inicio
	texto := strings.clone(item.texto, context.temp_allocator)
	fechar_completar(app)
	editor.fechar_grupo(&documento.historico)
	digitar(app, transmute([]u8)texto)
	editor.fechar_grupo(&documento.historico)
}

pedir_hover :: proc(app: ^Aplicacao) {
	aba := aba_atual(app)
	if aba.cliente == nil || aba.cliente.estado != .Pronto {
		return
	}
	app.contador_pedidos += 1
	app.hover.contexto = app.contador_pedidos
	app.hover.aba = aba
	app.hover.posicao = aba.documento.cursor.posicao
	posicao := posicao_para_servidor(&aba.documento, aba.documento.cursor.posicao, aba.cliente.utf16)
	lsp.pedir_hover(aba.cliente, aba.uri, posicao, app.contador_pedidos)
}

receber_hover :: proc(app: ^Aplicacao, evento: lsp.Evento_Hover) {
	if evento.contexto != app.hover.contexto {
		return
	}
	fechar_hover(app)
	if evento.texto == "" {
		avisar(app, "nada a mostrar aqui")
		return
	}
	app.hover.texto = strings.clone(evento.texto)
}

// Aviso junto do cursor, na caixa da documentação. Na barra inferior, o
// diagnóstico da linha o esconderia.
@(private)
mostrar_no_cursor :: proc(app: ^Aplicacao, texto: string) {
	fechar_hover(app)
	app.hover.aba = aba_atual(app)
	app.hover.posicao = documento_atual(app).cursor.posicao
	app.hover.texto = strings.clone(texto)
}

atualizar_hover :: proc(app: ^Aplicacao) {
	if app.hover.texto == "" {
		return
	}
	if app.hover.aba != aba_atual(app) || app.hover.posicao != documento_atual(app).cursor.posicao {
		fechar_hover(app)
	}
}

fechar_hover :: proc(app: ^Aplicacao) {
	delete(app.hover.texto)
	app.hover.texto = ""
}

pedir_definicao :: proc(app: ^Aplicacao) {
	aba := aba_atual(app)
	if aba.cliente == nil || aba.cliente.estado != .Pronto {
		ir_para_definicao_por_tags(app)
		return
	}
	app.contador_pedidos += 1
	app.pedido_definicao = app.contador_pedidos
	posicao := posicao_para_servidor(&aba.documento, aba.documento.cursor.posicao, aba.cliente.utf16)
	lsp.pedir_definicao(aba.cliente, aba.uri, posicao, app.contador_pedidos)
}

receber_definicao :: proc(app: ^Aplicacao, cliente: ^lsp.Cliente, evento: lsp.Evento_Definicao) {
	if evento.contexto != app.pedido_definicao {
		return
	}
	caminho, ok := lsp.caminho_de_uri(evento.uri)
	if !evento.achou || !ok {
		ir_para_definicao_por_tags(app)
		return
	}
	aba := abrir_aba(app, caminho)
	if aba == nil {
		return // abrir_aba já avisou
	}
	editor.colocar_cursor(&aba.documento, posicao_do_servidor(&aba.documento, evento.posicao, cliente.utf16))
	revelar_cursor(app)
}

@(private)
inicio_da_palavra :: proc(documento: ^editor.Documento, posicao: int) -> int {
	inicio := posicao
	for inicio > 0 && editor.classe_de(editor.byte_em(&documento.buffer, inicio - 1)) == .Palavra {
		inicio -= 1
	}
	return inicio
}

// ---------------------------------------------------------------------------
// Desenho

desenhar_popups :: proc(app: ^Aplicacao, area: rl.Rectangle) {
	if completar_aberto(app) {
		desenhar_completar(app, area)
	} else if app.hover.texto != "" {
		desenhar_hover(app, area)
	}
}

// Canto do cursor na tela: abaixo da linha dele.
@(private)
ponto_do_cursor :: proc(app: ^Aplicacao, area: rl.Rectangle) -> rl.Vector2 {
	documento := documento_atual(app)
	linha := editor.linha_de_posicao(&documento.indice, documento.cursor.posicao)
	coluna := editor.coluna_visual(documento, documento.cursor.posicao)
	return {x_da_coluna(app, area, coluna), y_da_linha(app, area, linha)}
}

@(private)
desenhar_completar :: proc(app: ^Aplicacao, area: rl.Rectangle) {
	popup := &app.completar
	fonte := &app.fonte
	primeiro := clamp(popup.selecionado - ITENS_VISIVEIS_COMPLETAR + 1, 0, max(len(popup.visiveis) - ITENS_VISIVEIS_COMPLETAR, 0))
	ultimo := min(primeiro + ITENS_VISIVEIS_COMPLETAR, len(popup.visiveis))

	colunas := 0
	for i in primeiro ..< ultimo {
		item := popup.itens[popup.visiveis[i]]
		colunas = max(colunas, utf8.rune_count_in_string(item.rotulo) + 2 + utf8.rune_count_in_string(item.detalhe))
	}
	colunas = min(colunas, COLUNAS_MAXIMAS_POPUP)
	caixa := caixa_perto_do_cursor(app, area, f32(colunas) * fonte.largura + 16, f32(ultimo - primeiro) * fonte.altura_linha)
	rl.DrawRectangleRec(caixa, COR_FUNDO_POPUP)

	espaco: [COLUNAS_MAXIMAS_POPUP * 4]u8
	for i in primeiro ..< ultimo {
		item := popup.itens[popup.visiveis[i]]
		y := caixa.y + f32(i - primeiro) * fonte.altura_linha
		if i == popup.selecionado {
			rl.DrawRectangleRec({caixa.x, y, caixa.width, fonte.altura_linha}, COR_SELECAO)
		}
		y_texto := y + (fonte.altura_linha - fonte.tamanho) / 2
		x := desenhar_texto(fonte, recortar_texto(item.rotulo, COLUNAS_MAXIMAS_POPUP, espaco[:]), {caixa.x + 8, y_texto}, COR_TEXTO)
		restante := COLUNAS_MAXIMAS_POPUP - utf8.rune_count_in_string(item.rotulo) - 2
		if restante > 0 && item.detalhe != "" {
			desenhar_texto(fonte, recortar_texto(item.detalhe, restante, espaco[:]), {x + 2 * fonte.largura, y_texto}, COR_COMENTARIO)
		}
	}
}

@(private)
desenhar_hover :: proc(app: ^Aplicacao, area: rl.Rectangle) {
	fonte := &app.fonte
	linhas := make([dynamic]string, context.temp_allocator)
	colunas := 0
	resto := app.hover.texto
	for linha in strings.split_lines_iterator(&resto) {
		if len(linhas) == LINHAS_MAXIMAS_HOVER {
			break
		}
		append(&linhas, linha)
		colunas = max(colunas, min(utf8.rune_count_in_string(linha), COLUNAS_MAXIMAS_POPUP))
	}
	altura := f32(len(linhas)) * fonte.altura_linha + 8
	caixa := caixa_perto_do_cursor(app, area, f32(colunas) * fonte.largura + 16, altura)
	rl.DrawRectangleRec(caixa, COR_FUNDO_POPUP)
	espaco: [COLUNAS_MAXIMAS_POPUP * 4]u8
	for linha, i in linhas {
		y := caixa.y + 4 + f32(i) * fonte.altura_linha + (fonte.altura_linha - fonte.tamanho) / 2
		desenhar_texto(fonte, recortar_texto(linha, COLUNAS_MAXIMAS_POPUP, espaco[:]), {caixa.x + 8, y}, COR_TEXTO)
	}
}

// Abaixo da linha do cursor; se não couber, acima dela. Nunca sai da área de texto.
@(private)
caixa_perto_do_cursor :: proc(app: ^Aplicacao, area: rl.Rectangle, largura, altura: f32) -> rl.Rectangle {
	ponto := ponto_do_cursor(app, area)
	y := ponto.y + app.fonte.altura_linha
	if y + altura > area.y + area.height {
		y = max(area.y, ponto.y - altura)
	}
	x := clamp(ponto.x, area.x, max(area.x, area.x + area.width - largura))
	return {x, y, largura, altura}
}

@(private)
recortar_texto :: proc(texto: string, colunas: int, espaco: []u8) -> string {
	if utf8.rune_count_in_string(texto) <= colunas {
		return texto
	}
	construtor := strings.builder_from_bytes(espaco)
	contagem := 0
	for caractere in texto {
		if contagem == colunas - 1 {
			break
		}
		strings.write_rune(&construtor, caractere)
		contagem += 1
	}
	strings.write_rune(&construtor, '…')
	return strings.to_string(construtor)
}
