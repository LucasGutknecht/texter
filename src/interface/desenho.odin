package interface

import "core:strconv"
import "core:strings"
import "core:time"
import "core:unicode/utf8"
import rl "vendor:raylib"

import "../editor"

DIGITOS_MINIMOS_NUMERACAO :: 3
TAMANHO_MAXIMO_NOME :: 255 // de um nome de arquivo, em bytes, no macOS e no Linux
MARGEM_ABA :: 14

area_texto :: proc(app: ^Aplicacao) -> rl.Rectangle {
	x := largura_numeracao(app)
	y := altura_abas(app)
	return {x, y, f32(rl.GetScreenWidth()) - x, f32(rl.GetScreenHeight()) - y - altura_status(app)}
}

altura_abas :: proc(app: ^Aplicacao) -> f32 {
	return app.fonte.altura_linha + 8
}

altura_status :: proc(app: ^Aplicacao) -> f32 {
	return app.fonte.altura_linha + 6
}

largura_numeracao :: proc(app: ^Aplicacao) -> f32 {
	digitos := max(DIGITOS_MINIMOS_NUMERACAO, contar_digitos(editor.total_linhas(&documento_atual(app).indice)))
	return f32(digitos) * app.fonte.largura + 2 * MARGEM_NUMERACAO
}

linhas_visiveis :: proc(app: ^Aplicacao) -> int {
	return max(1, int(area_texto(app).height / app.fonte.altura_linha))
}

dentro_do_texto :: proc(app: ^Aplicacao, ponto: rl.Vector2) -> bool {
	return rl.CheckCollisionPointRec(ponto, area_texto(app))
}

posicao_do_ponto :: proc(app: ^Aplicacao, ponto: rl.Vector2) -> int {
	area := area_texto(app)
	aba := aba_atual(app)
	linha := int((ponto.y - area.y + aba.rolagem.y) / app.fonte.altura_linha)
	linha = clamp(linha, 0, editor.total_linhas(&aba.documento.indice) - 1)
	// +0.5: clicar na metade direita de um caractere põe o cursor depois dele.
	coluna := int((ponto.x - area.x - MARGEM_TEXTO + aba.rolagem.x) / app.fonte.largura + 0.5)
	return editor.posicao_na_coluna(&aba.documento, linha, max(coluna, 0))
}

rolar :: proc(app: ^Aplicacao, delta_x, delta_y: f32) {
	aba := aba_atual(app)
	maximo_y := f32(editor.total_linhas(&aba.documento.indice) - 1) * app.fonte.altura_linha
	aba.rolagem.y = clamp(aba.rolagem.y + delta_y, 0, max(maximo_y, 0))
	aba.rolagem.x = max(aba.rolagem.x + delta_x, 0)
}

// Rola o mínimo necessário para o cursor ficar visível, com uma folga nas bordas.
revelar_cursor :: proc(app: ^Aplicacao) {
	aba := aba_atual(app)
	documento := &aba.documento
	area := area_texto(app)
	altura := app.fonte.altura_linha
	folga := min(LINHAS_FOLGA_ROLAGEM * altura, area.height / 3)

	linha := editor.linha_de_posicao(&documento.indice, documento.cursor.posicao)
	y := f32(linha) * altura
	if y - folga < aba.rolagem.y {
		aba.rolagem.y = y - folga
	} else if y + altura + folga > aba.rolagem.y + area.height {
		aba.rolagem.y = y + altura + folga - area.height
	}

	x := f32(editor.coluna_visual(documento, documento.cursor.posicao)) * app.fonte.largura
	largura_util := area.width - 2 * MARGEM_TEXTO
	if x < aba.rolagem.x {
		aba.rolagem.x = x
	} else if x + app.fonte.largura > aba.rolagem.x + largura_util {
		aba.rolagem.x = x + app.fonte.largura - largura_util
	}
	rolar(app, 0, 0)
}

desenhar :: proc(app: ^Aplicacao) {
	rl.ClearBackground(COR_FUNDO)
	area := area_texto(app)
	primeira, ultima := faixa_visivel(app)
	// O par de um agrupador pode estar abaixo da tela, e a busca por ele só
	// enxerga linhas já calculadas.
	ultima_calculada := min(ultima + ALCANCE_LINHAS_PAR, editor.total_linhas(&documento_atual(app).indice) - 1)
	// Se o realce não terminou dentro do orçamento, a tela sai com o melhor
	// palpite e o próximo quadro continua o cálculo.
	if !editor.calcular_estados(documento_atual(app), ultima_calculada, ORCAMENTO_LINHAS_REALCE) {
		app.redesenhar_logo = true
	}

	// Fundos primeiro e texto depois: alternar entre retângulos e glifos troca de
	// textura e força o raylib a esvaziar o lote de desenho a cada troca.
	desenhar_fundos(app, area, primeira, ultima)
	rascunho := make([dynamic]u8, context.temp_allocator)
	tokens := make([dynamic]editor.Token, context.temp_allocator)
	for linha in primeira ..= ultima {
		desenhar_linha(app, area, linha, &rascunho, &tokens)
	}
	desenhar_cursor(app, area)
	desenhar_numeracao(app, area, primeira, ultima)
	desenhar_abas(app)
	desenhar_status(app)
	desenhar_candidatos_caminho(app)
	desenhar_popups(app, area)
	if app.mostrar_desempenho {
		desenhar_desempenho(app)
	}
}

@(private)
faixa_visivel :: proc(app: ^Aplicacao) -> (primeira, ultima: int) {
	total := editor.total_linhas(&documento_atual(app).indice)
	primeira = min(int(aba_atual(app).rolagem.y / app.fonte.altura_linha), total - 1)
	ultima = min(total - 1, primeira + linhas_visiveis(app) + 1)
	return
}

@(private)
y_da_linha :: proc(app: ^Aplicacao, area: rl.Rectangle, linha: int) -> f32 {
	return area.y + f32(linha) * app.fonte.altura_linha - aba_atual(app).rolagem.y
}

@(private)
x_da_coluna :: proc(app: ^Aplicacao, area: rl.Rectangle, coluna: int) -> f32 {
	return area.x + MARGEM_TEXTO + f32(coluna) * app.fonte.largura - aba_atual(app).rolagem.x
}

@(private)
desenhar_fundos :: proc(app: ^Aplicacao, area: rl.Rectangle, primeira, ultima: int) {
	documento := documento_atual(app)
	if !editor.tem_selecao(documento.cursor) {
		linha := editor.linha_de_posicao(&documento.indice, documento.cursor.posicao)
		rl.DrawRectangleRec({area.x, y_da_linha(app, area, linha), area.width, app.fonte.altura_linha}, COR_LINHA_ATUAL)
	}
	desenhar_ocorrencias(app, area, primeira, ultima)
	desenhar_par_agrupadores(app, area, primeira, ultima)
	desenhar_diagnosticos(app, area, primeira, ultima)
	if editor.tem_selecao(documento.cursor) {
		desenhar_selecao(app, area, primeira, ultima)
	}
}

@(private)
desenhar_selecao :: proc(app: ^Aplicacao, area: rl.Rectangle, primeira, ultima: int) {
	documento := documento_atual(app)
	indice := &documento.indice
	inicio_selecao, fim_selecao := editor.selecao(documento.cursor)
	linha_inicio := max(primeira, editor.linha_de_posicao(indice, inicio_selecao))
	linha_fim := min(ultima, editor.linha_de_posicao(indice, fim_selecao))
	for linha in linha_inicio ..= linha_fim {
		inicio := max(inicio_selecao, editor.inicio_linha(indice, linha))
		fim_visivel := editor.fim_visivel_linha(documento, linha)
		coluna_inicio := editor.coluna_visual(documento, inicio)
		coluna_fim := editor.coluna_visual(documento, min(fim_selecao, fim_visivel))
		if fim_selecao > fim_visivel {
			coluna_fim += 1 // a quebra de linha também está selecionada
		}
		x := x_da_coluna(app, area, coluna_inicio)
		largura := f32(coluna_fim - coluna_inicio) * app.fonte.largura
		rl.DrawRectangleRec({x, y_da_linha(app, area, linha), largura, app.fonte.altura_linha}, COR_SELECAO)
	}
}

// Realça as ocorrências do que se busca ou substitui nas linhas visíveis (as
// que atravessam linhas, não).
@(private)
desenhar_ocorrencias :: proc(app: ^Aplicacao, area: rl.Rectangle, primeira, ultima: int) {
	busca := busca_realcada(app)
	if len(busca.padrao) == 0 {
		return
	}
	documento := documento_atual(app)
	rascunho := make([dynamic]u8, context.temp_allocator)
	for linha in primeira ..= ultima {
		texto := editor.texto_linha(documento, linha, &rascunho)
		inicio_linha := editor.inicio_linha(&documento.indice, linha)
		for desde := 0; desde < len(texto); {
			i := editor.indice_em(texto[desde:], busca)
			if i < 0 {
				break
			}
			inicio := inicio_linha + desde + i
			coluna_inicio := editor.coluna_visual(documento, inicio)
			coluna_fim := editor.coluna_visual(documento, inicio + len(busca.padrao))
			x := x_da_coluna(app, area, coluna_inicio)
			largura := f32(coluna_fim - coluna_inicio) * app.fonte.largura
			rl.DrawRectangleRec({x, y_da_linha(app, area, linha), largura, app.fonte.altura_linha}, COR_OCORRENCIA)
			desde += i + len(busca.padrao)
		}
	}
}

// Realça o parêntese, colchete ou chave encostado no cursor e o seu par.
@(private)
desenhar_par_agrupadores :: proc(app: ^Aplicacao, area: rl.Rectangle, primeira, ultima: int) {
	aba := aba_atual(app)
	documento := &aba.documento
	if editor.tem_selecao(documento.cursor) || eh_diretorio(aba) || eh_lista_locais(aba) {
		return
	}
	par, achou := editor.par_no_cursor(documento, ALCANCE_LINHAS_PAR)
	if !achou {
		return
	}
	for posicao in par {
		linha := editor.linha_de_posicao(&documento.indice, posicao)
		if linha < primeira || linha > ultima {
			continue
		}
		x := x_da_coluna(app, area, editor.coluna_visual(documento, posicao))
		rl.DrawRectangleRec({x, y_da_linha(app, area, linha), app.fonte.largura, app.fonte.altura_linha}, COR_PAR_AGRUPADORES)
	}
}

@(private)
desenhar_linha :: proc(app: ^Aplicacao, area: rl.Rectangle, linha: int, rascunho: ^[dynamic]u8, tokens: ^[dynamic]editor.Token) {
	fonte := &app.fonte
	documento := documento_atual(app)
	texto := editor.texto_linha(documento, linha, rascunho)
	aba := aba_atual(app)
	switch {
	case eh_diretorio(aba):
		tokens_do_diretorio(aba, linha, texto, tokens)
	case eh_lista_locais(aba):
		tokens_dos_locais(linha, texto, tokens)
	case:
		editor.tokens_da_linha(documento, linha, texto, tokens)
	}
	proximo_token := 0
	y := y_da_linha(app, area, linha) + (fonte.altura_linha - fonte.tamanho) / 2
	limite_esquerdo := area.x
	limite_direito := area.x + area.width

	coluna := 0
	for i := 0; i < len(texto); {
		caractere, tamanho := utf8.decode_rune_in_bytes(texto[i:])
		x := x_da_coluna(app, area, coluna)
		if x > limite_direito {
			break
		}
		for proximo_token < len(tokens) && tokens[proximo_token].fim <= i {
			proximo_token += 1
		}
		if x + fonte.largura > limite_esquerdo && caractere != ' ' && caractere != '\t' {
			cor := COR_TEXTO
			if proximo_token < len(tokens) && tokens[proximo_token].inicio <= i {
				cor = cor_do_token(tokens[proximo_token].tipo)
			}
			if caractere == utf8.RUNE_ERROR && tamanho == 1 {
				desenhar_caractere(fonte, CARACTERE_SUBSTITUTO, {x, y}, COR_BYTE_INVALIDO)
			} else {
				desenhar_caractere(fonte, caractere, {x, y}, cor)
			}
		}
		coluna = editor.avancar_coluna(coluna, caractere)
		i += tamanho
	}
}

@(private)
desenhar_cursor :: proc(app: ^Aplicacao, area: rl.Rectangle) {
	documento := documento_atual(app)
	linha := editor.linha_de_posicao(&documento.indice, documento.cursor.posicao)
	x := x_da_coluna(app, area, editor.coluna_visual(documento, documento.cursor.posicao))
	if x < area.x {
		return
	}
	y := y_da_linha(app, area, linha)
	if app.entrada.modo == .Nenhum {
		x = desenhar_acento_pendente(&app.fonte, {x, y})
	}
	rl.DrawRectangleRec({x, y, LARGURA_CURSOR, app.fonte.altura_linha}, COR_CURSOR)
}

// Sublinhado, no lugar em que vai entrar, por cima do que estiver à direita do
// cursor. `posicao` é o topo da linha; devolve o x depois do acento.
@(private)
desenhar_acento_pendente :: proc(fonte: ^Fonte, posicao: rl.Vector2) -> f32 {
	espaco: [TAMANHO_ACENTO]u8
	acento := acento_pendente(espaco[:])
	if acento == "" {
		return posicao.x
	}
	largura := f32(utf8.rune_count_in_string(acento)) * fonte.largura
	rl.DrawRectangleRec({posicao.x, posicao.y, largura, fonte.altura_linha}, COR_FUNDO_POPUP)
	rl.DrawRectangleRec({posicao.x, posicao.y + fonte.altura_linha - 2, largura, 1}, COR_TEXTO)
	return desenhar_texto(fonte, acento, {posicao.x, posicao.y + (fonte.altura_linha - fonte.tamanho) / 2}, COR_TEXTO)
}

@(private)
desenhar_numeracao :: proc(app: ^Aplicacao, area: rl.Rectangle, primeira, ultima: int) {
	fonte := &app.fonte
	documento := documento_atual(app)
	rl.DrawRectangleRec({0, area.y, area.x, area.height}, COR_FUNDO_NUMERACAO)
	linha_cursor := editor.linha_de_posicao(&documento.indice, documento.cursor.posicao)
	numero: [24]u8
	for linha in primeira ..= ultima {
		texto := strconv.write_int(numero[:], i64(linha + 1), 10)
		x := area.x - MARGEM_NUMERACAO - f32(len(texto)) * fonte.largura
		y := y_da_linha(app, area, linha) + (fonte.altura_linha - fonte.tamanho) / 2
		desenhar_texto(fonte, texto, {x, y}, linha == linha_cursor ? COR_NUMERACAO_ATUAL : COR_NUMERACAO)
	}
}

largura_aba :: proc(app: ^Aplicacao, aba: ^Aba) -> f32 {
	espaco: [256]u8
	return f32(utf8.rune_count_in_string(nome_da_aba(aba, espaco[:]))) * app.fonte.largura + 2 * MARGEM_ABA
}

// Desloca a faixa de abas para a atual ficar sempre visível.
@(private)
deslocamento_abas :: proc(app: ^Aplicacao) -> f32 {
	fim_atual: f32
	for aba, i in app.abas {
		fim_atual += largura_aba(app, aba)
		if i == app.atual {
			break
		}
	}
	return max(0, fim_atual - f32(rl.GetScreenWidth()))
}

aba_no_ponto :: proc(app: ^Aplicacao, x: f32) -> (indice: int, ok: bool) {
	inicio := -deslocamento_abas(app)
	for aba, i in app.abas {
		fim := inicio + largura_aba(app, aba)
		if inicio <= x && x < fim {
			return i, true
		}
		inicio = fim
	}
	return 0, false
}

@(private)
desenhar_abas :: proc(app: ^Aplicacao) {
	fonte := &app.fonte
	altura := altura_abas(app)
	rl.DrawRectangleRec({0, 0, f32(rl.GetScreenWidth()), altura}, COR_FUNDO_ABAS)
	x := -deslocamento_abas(app)
	espaco: [256]u8
	for aba, i in app.abas {
		largura := largura_aba(app, aba)
		if i == app.atual {
			rl.DrawRectangleRec({x, 0, largura, altura}, COR_FUNDO)
		}
		cor := i == app.atual ? COR_TEXTO : COR_TEXTO_STATUS
		desenhar_texto(fonte, nome_da_aba(aba, espaco[:]), {x + MARGEM_ABA, (altura - fonte.tamanho) / 2}, cor)
		x += largura
	}
}

@(private)
desenhar_status :: proc(app: ^Aplicacao) {
	fonte := &app.fonte
	altura := altura_status(app)
	y := f32(rl.GetScreenHeight()) - altura
	y_texto := y + (altura - fonte.tamanho) / 2
	largura_tela := f32(rl.GetScreenWidth())

	if app.confirmacao.ativa {
		rl.DrawRectangleRec({0, y, largura_tela, altura}, COR_FUNDO_CONFIRMACAO)
		x := desenhar_texto(fonte, app.confirmacao.pergunta, {MARGEM_NUMERACAO, y_texto}, COR_TEXTO)
		for opcao in app.confirmacao.opcoes {
			x = desenhar_texto(fonte, opcao.rotulo, {x + 3 * fonte.largura, y_texto}, COR_AVISO)
		}
		return
	}

	if app.entrada.modo != .Nenhum {
		rl.DrawRectangleRec({0, y, largura_tela, altura}, COR_FUNDO_ENTRADA)
		x := desenhar_texto(fonte, ROTULOS_ENTRADA[app.entrada.modo], {MARGEM_NUMERACAO, y_texto}, COR_AVISO)
		cor := app.entrada.modo == .Buscar && app.entrada.sem_ocorrencia ? COR_BYTE_INVALIDO : COR_TEXTO
		x = desenhar_texto(fonte, string(app.entrada.texto[:]), {x, y_texto}, cor)
		x = desenhar_acento_pendente(fonte, {x, y + (altura - fonte.altura_linha) / 2})
		rl.DrawRectangleRec({x, y + 2, LARGURA_CURSOR, altura - 4}, COR_CURSOR)
		if eh_modo_caminho(app.entrada.modo) {
			desenhar_contagem_candidatos(app, y_texto)
		}
		if app.entrada.modo == .Substituir {
			desenhar_dica_substituicao(app, x, y_texto)
		}
		return
	}

	rl.DrawRectangleRec({0, y, largura_tela, altura}, COR_FUNDO_STATUS)
	aba := aba_atual(app)
	documento := &aba.documento
	linha := editor.linha_de_posicao(&documento.indice, documento.cursor.posicao)
	coluna := editor.coluna_visual(documento, documento.cursor.posicao)
	nome := aba.caminho == "" ? "(sem arquivo)" : aba.caminho
	if aba.eh_guia_atalhos {
		nome = NOME_GUIA_ATALHOS
	}
	if eh_diretorio(aba) {
		nome = aba.diretorio
	}
	if eh_lista_locais(aba) {
		nome = aba.raiz_locais
	}
	marca := documento.somente_leitura && !eh_diretorio(aba) && !eh_lista_locais(aba) ? " [somente leitura]" : ""

	espaco: [1024]u8
	numero_linha, numero_coluna: [24]u8
	esquerda := juntar_em(espaco[:], nome, marca,
		"   L ", strconv.write_int(numero_linha[:], i64(linha + 1), 10),
		", C ", strconv.write_int(numero_coluna[:], i64(coluna + 1), 10))
	x := desenhar_texto(fonte, esquerda, {MARGEM_NUMERACAO, y_texto}, COR_TEXTO_STATUS)
	if diagnostico, achou := diagnostico_na_linha(aba, linha); achou {
		desenhar_texto(fonte, primeira_linha(diagnostico.mensagem), {x + 3 * fonte.largura, y_texto}, cor_da_severidade(diagnostico.severidade))
	} else {
		desenhar_texto(fonte, mensagem_atual(app), {x + 3 * fonte.largura, y_texto}, COR_AVISO)
	}
}

// "3/120" à direita da barra: o escolhido e quantos casam com o termo.
@(private)
desenhar_contagem_candidatos :: proc(app: ^Aplicacao, y_texto: f32) {
	barra := &app.entrada
	espaco: [64]u8
	escolhido, total: [24]u8
	numero_escolhido := len(barra.candidatos) == 0 ? 0 : barra.selecionado + 1
	texto := juntar_em(espaco[:],
		strconv.write_int(escolhido[:], i64(numero_escolhido), 10), "/",
		strconv.write_int(total[:], i64(len(barra.candidatos)), 10))
	x := f32(rl.GetScreenWidth()) - f32(len(texto)) * app.fonte.largura - MARGEM_NUMERACAO
	desenhar_texto(&app.fonte, texto, {x, y_texto}, COR_COMENTARIO)
}

// As teclas de substituir, à direita da barra; somem se o texto digitado chegar até elas.
@(private)
desenhar_dica_substituicao :: proc(app: ^Aplicacao, fim_texto, y_texto: f32) {
	barra := &app.entrada
	espaco: [128]u8
	contagem: [24]u8
	dica := "nenhuma ocorrência restante   Esc fechar"
	if barra.ocorrencias > 0 {
		dica = juntar_em(espaco[:],
			barra.sem_ocorrencia ? "fim do texto   Cmd+G do começo" : "Enter só esta   Cmd+G pular",
			"   Cmd+Enter todas (", strconv.write_int(contagem[:], i64(barra.ocorrencias), 10), ")")
	}
	x := f32(rl.GetScreenWidth()) - f32(utf8.rune_count_in_string(dica)) * app.fonte.largura - MARGEM_NUMERACAO
	if x > fim_texto + app.fonte.largura {
		desenhar_texto(&app.fonte, dica, {x, y_texto}, COR_COMENTARIO)
	}
}

// Lista do find-file logo acima da barra, com o escolhido sempre visível.
@(private)
desenhar_candidatos_caminho :: proc(app: ^Aplicacao) {
	barra := &app.entrada
	if !eh_modo_caminho(barra.modo) || len(barra.candidatos) == 0 {
		return
	}
	fonte := &app.fonte
	primeiro := max(barra.selecionado - ITENS_VISIVEIS_CAMINHO + 1, 0)
	ultimo := min(primeiro + ITENS_VISIVEIS_CAMINHO, len(barra.candidatos))
	largura := f32(rl.GetScreenWidth())
	altura := f32(ultimo - primeiro) * fonte.altura_linha
	topo := f32(rl.GetScreenHeight()) - altura_status(app) - altura
	rl.DrawRectangleRec({0, topo, largura, altura}, COR_FUNDO_POPUP)

	colunas := clamp(int(largura / fonte.largura) - 4, 1, TAMANHO_MAXIMO_NOME)
	espaco: [TAMANHO_MAXIMO_NOME * 4]u8
	for i in primeiro ..< ultimo {
		entrada := barra.listagem.entradas[barra.candidatos[i]]
		y := topo + f32(i - primeiro) * fonte.altura_linha
		if i == barra.selecionado {
			rl.DrawRectangleRec({0, y, largura, fonte.altura_linha}, COR_SELECAO)
		}
		y_texto := y + (fonte.altura_linha - fonte.tamanho) / 2
		x := desenhar_texto(fonte, recortar_texto(entrada.nome, colunas, espaco[:]), {MARGEM_NUMERACAO, y_texto}, entrada.eh_pasta ? COR_TIPO : COR_TEXTO)
		if entrada.eh_pasta {
			desenhar_texto(fonte, "/", {x, y_texto}, COR_TIPO)
		}
	}
}

@(private)
desenhar_desempenho :: proc(app: ^Aplicacao) {
	documento := documento_atual(app)
	espaco: [128]u8
	milissegundos, linhas, tamanho: [32]u8
	texto := juntar_em(espaco[:],
		"quadro ", strconv.write_float(milissegundos[:], time.duration_milliseconds(app.tempo_quadro), 'f', 2, 64, {}),
		" ms | ", strconv.write_int(linhas[:], i64(editor.total_linhas(&documento.indice)), 10),
		" linhas | ", strconv.write_int(tamanho[:], i64(editor.tamanho_texto(documento)), 10), " bytes")
	largura := f32(len(texto)) * app.fonte.largura
	x := f32(rl.GetScreenWidth()) - largura - MARGEM_NUMERACAO
	y := altura_abas(app) + 4
	rl.DrawRectangleRec({x - 6, y, largura + 12, app.fonte.altura_linha}, COR_FUNDO_STATUS)
	desenhar_texto(&app.fonte, texto, {x, y + (app.fonte.altura_linha - app.fonte.tamanho) / 2}, COR_AVISO)
}

@(private)
contar_digitos :: proc(numero: int) -> int {
	digitos := 1
	for resto := numero / 10; resto > 0; resto /= 10 {
		digitos += 1
	}
	return digitos
}

ALTURA_ONDULADO :: 2
PASSO_ONDULADO :: 3

// Sublinhado ondulado sob o trecho de cada diagnóstico visível.
@(private)
desenhar_diagnosticos :: proc(app: ^Aplicacao, area: rl.Rectangle, primeira, ultima: int) {
	aba := aba_atual(app)
	if len(aba.diagnosticos) == 0 || aba.cliente == nil {
		return
	}
	documento := &aba.documento
	for diagnostico in aba.diagnosticos {
		intervalo := diagnostico.intervalo
		if intervalo.end.line < primeira || intervalo.start.line > ultima {
			continue
		}
		inicio := posicao_do_servidor(documento, intervalo.start, aba.cliente.utf16)
		fim := max(posicao_do_servidor(documento, intervalo.end, aba.cliente.utf16), inicio)
		linha_inicio := editor.linha_de_posicao(&documento.indice, inicio)
		linha_fim := editor.linha_de_posicao(&documento.indice, fim)
		cor := cor_da_severidade(diagnostico.severidade)
		for linha in max(linha_inicio, primeira) ..= min(linha_fim, ultima) {
			coluna_inicio := linha == linha_inicio ? editor.coluna_visual(documento, inicio) : 0
			coluna_fim := editor.coluna_visual(documento, linha == linha_fim ? fim : editor.fim_visivel_linha(documento, linha))
			// Trecho vazio (comum em "falta algo aqui") ainda marca um caractere.
			coluna_fim = max(coluna_fim, coluna_inicio + 1)
			y := y_da_linha(app, area, linha) + app.fonte.altura_linha - ALTURA_ONDULADO - 1
			desenhar_ondulado(x_da_coluna(app, area, coluna_inicio), x_da_coluna(app, area, coluna_fim), y, cor)
		}
	}
}

@(private)
desenhar_ondulado :: proc(x_inicio, x_fim, y: f32, cor: rl.Color) {
	acima := true
	for x := x_inicio; x < x_fim; x += PASSO_ONDULADO {
		proximo := min(x + PASSO_ONDULADO, x_fim)
		y_de := acima ? y : y + ALTURA_ONDULADO
		y_para := acima ? y + ALTURA_ONDULADO : y
		rl.DrawLineV({x, y_de}, {proximo, y_para}, cor)
		acima = !acima
	}
}

cor_da_severidade :: proc(severidade: int) -> rl.Color {
	switch severidade {
	case 1: return COR_BYTE_INVALIDO
	case 2: return COR_AVISO
	}
	return COR_COMENTARIO
}

primeira_linha :: proc(texto: string) -> string {
	fim := strings.index_byte(texto, '\n')
	return fim < 0 ? texto : texto[:fim]
}
