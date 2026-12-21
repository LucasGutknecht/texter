package interface

import "core:os"
import "core:unicode/utf8"
import rl "vendor:raylib"

import "../editor"

Modo_Entrada :: enum u8 {
	Nenhum,
	Abrir,
	Buscar,
	Salvar_Como,
}

// Campo de uma linha na base da janela. Edita só no fim do texto, o que basta
// para caminhos e termos de busca.
Barra_Entrada :: struct {
	modo:           Modo_Entrada,
	texto:          [dynamic]u8,
	origem_busca:   int, // posição do cursor quando a busca começou
	sem_ocorrencia: bool,
}

ROTULOS_ENTRADA := [Modo_Entrada]string{
	.Nenhum      = "",
	.Abrir       = "abrir: ",
	.Buscar      = "buscar: ",
	.Salvar_Como = "salvar como: ",
}

destruir_barra_entrada :: proc(barra: ^Barra_Entrada) {
	delete(barra.texto)
}

abrir_barra :: proc(app: ^Aplicacao, modo: Modo_Entrada) {
	barra := &app.entrada
	barra.modo = modo
	barra.sem_ocorrencia = false
	clear(&barra.texto)
	aba := aba_atual(app)
	switch modo {
	case .Nenhum:
	case .Abrir, .Salvar_Como:
		// Começa na pasta do arquivo atual (ou na de trabalho).
		pasta := aba.caminho != "" ? os.dir(aba.caminho) : ""
		if pasta == "" {
			pasta, _ = os.get_working_directory(context.temp_allocator)
		}
		append(&barra.texto, pasta)
		append(&barra.texto, "/")
	case .Buscar:
		inicio, _ := editor.selecao(aba.documento.cursor)
		barra.origem_busca = inicio
		append(&barra.texto, ..app.ultima_busca[:])
	}
}

fechar_barra :: proc(app: ^Aplicacao) {
	app.entrada.modo = .Nenhum
}

processar_barra :: proc(app: ^Aplicacao, modificadores: Modificadores) {
	barra := &app.entrada
	mudou := false

	if modificadores.comando {
		if acionada(.V) {
			for valor in transmute([]u8)string(rl.GetClipboardText()) {
				if valor != '\n' && valor != '\r' {
					append(&barra.texto, valor)
				}
			}
			mudou = true
		}
		for rl.GetCharPressed() != 0 {}
	} else {
		for caractere := rl.GetCharPressed(); caractere != 0; caractere = rl.GetCharPressed() {
			codificado, tamanho := utf8.encode_rune(caractere)
			append(&barra.texto, ..codificado[:tamanho])
			mudou = true
		}
	}
	if acionada(.BACKSPACE) && len(barra.texto) > 0 {
		_, tamanho := utf8.decode_last_rune(barra.texto[:])
		resize(&barra.texto, len(barra.texto) - tamanho)
		mudou = true
	}

	switch {
	case rl.IsKeyPressed(.ESCAPE):
		fechar_barra(app)
	case acionada(.ENTER) || acionada(.KP_ENTER):
		confirmar_barra(app, modificadores)
	case mudou && barra.modo == .Buscar:
		// Busca incremental: sempre a partir de onde a busca começou.
		buscar(app, barra.origem_busca, .Proxima)
	}
}

@(private)
confirmar_barra :: proc(app: ^Aplicacao, modificadores: Modificadores) {
	barra := &app.entrada
	texto := string(barra.texto[:])
	switch barra.modo {
	case .Nenhum:
	case .Abrir:
		fechar_barra(app)
		abrir_aba(app, texto)
	case .Salvar_Como:
		fechar_barra(app)
		salvar_como(app, texto)
	case .Buscar:
		repetir_busca(app, modificadores.shift ? .Anterior : .Proxima)
	}
}

Direcao_Busca :: enum u8 {
	Proxima,
	Anterior,
}

// Procura o texto da barra (ou a última busca) e seleciona a ocorrência.
buscar :: proc(app: ^Aplicacao, a_partir: int, direcao: Direcao_Busca) {
	if app.entrada.modo == .Buscar {
		clear(&app.ultima_busca)
		append(&app.ultima_busca, ..app.entrada.texto[:])
	}
	if len(app.ultima_busca) == 0 {
		return
	}
	documento := documento_atual(app)
	busca := editor.preparar_busca(app.ultima_busca[:])
	posicao: int
	achou: bool
	if direcao == .Proxima {
		posicao, achou = editor.buscar_proxima(documento, busca, a_partir)
	} else {
		posicao, achou = editor.buscar_anterior(documento, busca, a_partir)
	}
	app.entrada.sem_ocorrencia = !achou
	if !achou {
		avisar(app, "sem ocorrências")
		return
	}
	documento.cursor = {posicao = posicao + len(busca.padrao), ancora = posicao, coluna_desejada = editor.SEM_COLUNA_DESEJADA}
	revelar_cursor(app)
}

// Próxima ocorrência depois da seleção atual (ou anterior, antes dela).
repetir_busca :: proc(app: ^Aplicacao, direcao: Direcao_Busca) {
	inicio, fim := editor.selecao(documento_atual(app).cursor)
	buscar(app, direcao == .Proxima ? fim : inicio, direcao)
}

// O padrão a realçar na tela: só enquanto a barra de busca está aberta.
padrao_realcado :: proc(app: ^Aplicacao) -> []u8 {
	if app.entrada.modo != .Buscar {
		return nil
	}
	return app.entrada.texto[:]
}
