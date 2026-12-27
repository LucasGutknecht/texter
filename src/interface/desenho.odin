package interface

import "core:slice"
import "core:strconv"
import "core:strings"
import "core:time"
import "core:unicode/utf8"
import rl "vendor:raylib"

import "../editor"

DIGITOS_MINIMOS_NUMERACAO :: 3
TAMANHO_MAXIMO_NOME :: 255 // de um nome de arquivo, em bytes, no macOS e no Linux
MARGEM_ABA :: 14

// Uma fileira de uma linha, no lugar em que aparece na janela.
Fileira_Visivel :: struct {
	using fileira: editor.Fileira,
	linha:         int,
	inicio_linha:  int, // posição no texto
	texto:         []u8, // da linha inteira
	x, y:          f32, // canto superior esquerdo, antes do recuo
}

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

vista_atual :: proc(app: ^Aplicacao) -> editor.Vista {
	area := area_texto(app)
	return {
		documento = documento_atual(app),
		colunas   = max(1, int((area.width - 2 * MARGEM_TEXTO) / app.fonte.largura)),
		fileiras  = max(1, int(area.height / app.fonte.altura_linha)),
	}
}

dentro_do_texto :: proc(app: ^Aplicacao, ponto: rl.Vector2) -> bool {
	return rl.CheckCollisionPointRec(ponto, area_texto(app))
}

posicao_do_ponto :: proc(app: ^Aplicacao, ponto: rl.Vector2) -> int {
	area := area_texto(app)
	vista := vista_atual(app)
	altura := editor.deslocar_vertical(vista, aba_atual(app).rolagem, (ponto.y - area.y) / app.fonte.altura_linha)
	// +0.5: clicar na metade direita de um caractere põe o cursor depois dele.
	coluna := int((ponto.x - area.x - MARGEM_TEXTO) / app.fonte.largura + 0.5)
	return editor.posicao_na_tela(vista, altura, coluna)
}

rolar :: proc(app: ^Aplicacao, fileiras: f32) {
	aba := aba_atual(app)
	aba.rolagem = editor.deslocar_vertical(vista_atual(app), aba.rolagem, fileiras)
}

// Rola o mínimo necessário para o cursor ficar visível, com uma folga nas bordas.
revelar_cursor :: proc(app: ^Aplicacao) {
	aba := aba_atual(app)
	vista := vista_atual(app)
	altura_janela := area_texto(app).height / app.fonte.altura_linha // em fileiras
	folga := min(FILEIRAS_FOLGA_ROLAGEM, altura_janela / 3)

	cursor := editor.vertical_da_posicao(vista, aba.documento.cursor.posicao)
	topo_mais_baixo := editor.deslocar_vertical(vista, cursor, -folga)
	topo_mais_alto := editor.deslocar_vertical(vista, cursor, 1 + folga - altura_janela)
	if editor.esta_acima(topo_mais_baixo, aba.rolagem) {
		aba.rolagem = topo_mais_baixo
	} else if editor.esta_acima(aba.rolagem, topo_mais_alto) {
		aba.rolagem = topo_mais_alto
	}
}

desenhar :: proc(app: ^Aplicacao) {
	rl.ClearBackground(COR_FUNDO)
	area := area_texto(app)
	rolar(app, 0) // uma edição ou outra largura da janela pode ter encurtado a linha do topo
	fileiras := fileiras_visiveis(app, area)
	// O par de um agrupador pode estar abaixo da tela, e a busca por ele só
	// enxerga linhas já calculadas.
	ultima_calculada := min(slice.last(fileiras).linha + ALCANCE_LINHAS_PAR, editor.total_linhas(&documento_atual(app).indice) - 1)
	// Se o realce não terminou dentro do orçamento, a tela sai com o melhor
	// palpite e o próximo quadro continua o cálculo.
	if !editor.calcular_estados(documento_atual(app), ultima_calculada, ORCAMENTO_LINHAS_REALCE) {
		app.redesenhar_logo = true
	}
	if !editor.contar_palavras(documento_atual(app), ORCAMENTO_BYTES_CONTAGEM) {
		app.redesenhar_logo = true
	}

	// Fundos primeiro e texto depois: alternar entre retângulos e glifos troca de
	// textura e força o raylib a esvaziar o lote de desenho a cada troca.
	desenhar_fundos(app, area, fileiras)
	desenhar_textos(app, fileiras)
	desenhar_cursor(app, fileiras)
	desenhar_numeracao(app, area, fileiras)
	desenhar_abas(app)
	desenhar_status(app)
	desenhar_candidatos_caminho(app)
	desenhar_popups(app, area, fileiras)
	if app.mostrar_desempenho {
		desenhar_desempenho(app)
	}
}

// De cima para baixo; sempre há pelo menos uma.
@(private)
fileiras_visiveis :: proc(app: ^Aplicacao, area: rl.Rectangle) -> []Fileira_Visivel {
	vista := vista_atual(app)
	rolagem := aba_atual(app).rolagem
	indice := &vista.documento.indice
	visiveis := make([dynamic]Fileira_Visivel, context.temp_allocator)
	// Só a linha que atravessa a lacuna do buffer é copiada para o rascunho, e
	// não há duas: os textos das outras apontam para o próprio buffer.
	rascunho := make([dynamic]u8, context.temp_allocator)
	distancia := -rolagem.fileiras // do topo da janela ao da fileira, em fileiras
	for linha in rolagem.linha ..< editor.total_linhas(indice) {
		texto := editor.texto_linha(vista.documento, linha, &rascunho)
		divisao := editor.dividir_em_fileiras(texto, vista.colunas)
		for fileira in editor.proxima_fileira(&divisao) {
			y := area.y + distancia * app.fonte.altura_linha
			if y >= area.y + area.height && len(visiveis) > 0 {
				return visiveis[:]
			}
			if distancia > -1 {
				append(&visiveis, Fileira_Visivel{fileira, linha, editor.inicio_linha(indice, linha), texto, area.x + MARGEM_TEXTO, y})
			}
			distancia += 1
		}
	}
	return visiveis[:]
}

// Onde o trecho [inicio, fim) do texto aparece na fileira; toca = false se é só
// em outras. Um trecho vazio aparece, sem largura, na fileira da sua posição.
@(private)
retangulo_do_trecho :: proc(fonte: ^Fonte, fileira: Fileira_Visivel, inicio, fim: int) -> (retangulo: rl.Rectangle, toca: bool) {
	inicio_na_linha := max(inicio - fileira.inicio_linha, fileira.inicio)
	fim_na_linha := max(fim, inicio + 1) - fileira.inicio_linha
	if !editor.contem_posicao(fileira, inicio_na_linha) || fim_na_linha <= inicio_na_linha {
		return
	}
	coluna_inicio := editor.coluna_na_fileira(fileira.texto, fileira, inicio_na_linha)
	coluna_fim := editor.coluna_na_fileira(fileira.texto, fileira, fim - fileira.inicio_linha)
	x := fileira.x + f32(coluna_inicio) * fonte.largura
	return {x, fileira.y, f32(coluna_fim - coluna_inicio) * fonte.largura, fonte.altura_linha}, true
}

@(private)
desenhar_fundos :: proc(app: ^Aplicacao, area: rl.Rectangle, fileiras: []Fileira_Visivel) {
	tem_selecao := editor.tem_selecao(documento_atual(app).cursor)
	if !tem_selecao {
		desenhar_linha_atual(app, area, fileiras)
	}
	desenhar_ocorrencias(app, fileiras)
	desenhar_par_agrupadores(app, fileiras)
	desenhar_diagnosticos(app, fileiras)
	if tem_selecao {
		desenhar_selecao(app, fileiras)
	}
}

// Todas as fileiras da linha do cursor, para se ver que são uma linha só.
@(private)
desenhar_linha_atual :: proc(app: ^Aplicacao, area: rl.Rectangle, fileiras: []Fileira_Visivel) {
	documento := documento_atual(app)
	linha := editor.linha_de_posicao(&documento.indice, documento.cursor.posicao)
	for fileira in fileiras {
		if fileira.linha == linha {
			rl.DrawRectangleRec({area.x, fileira.y, area.width, app.fonte.altura_linha}, COR_LINHA_ATUAL)
		}
	}
}

@(private)
desenhar_selecao :: proc(app: ^Aplicacao, fileiras: []Fileira_Visivel) {
	inicio, fim := editor.selecao(documento_atual(app).cursor)
	for fileira in fileiras {
		retangulo := retangulo_do_trecho(&app.fonte, fileira, inicio, fim) or_continue
		if fileira.ultima && fim > fileira.inicio_linha + fileira.fim {
			retangulo.width += app.fonte.largura // a quebra de linha também está selecionada
		}
		rl.DrawRectangleRec(retangulo, COR_SELECAO)
	}
}

// Realça as ocorrências do que se busca ou substitui nas linhas visíveis (as
// que atravessam linhas, não).
@(private)
desenhar_ocorrencias :: proc(app: ^Aplicacao, fileiras: []Fileira_Visivel) {
	busca := busca_realcada(app)
	tamanho := len(busca.padrao)
	if tamanho == 0 {
		return
	}
	for fileira in fileiras {
		// Um pouco além da fileira, para achar também as ocorrências cortadas pela dobra.
		ate := min(fileira.fim + tamanho - 1, len(fileira.texto))
		for desde := max(fileira.inicio - tamanho + 1, 0); desde < ate; {
			i := editor.indice_em(fileira.texto[desde:ate], busca)
			if i < 0 {
				break
			}
			inicio := fileira.inicio_linha + desde + i
			if retangulo, toca := retangulo_do_trecho(&app.fonte, fileira, inicio, inicio + tamanho); toca {
				rl.DrawRectangleRec(retangulo, COR_OCORRENCIA)
			}
			desde += i + tamanho
		}
	}
}

// Realça o parêntese, colchete ou chave encostado no cursor e o seu par.
@(private)
desenhar_par_agrupadores :: proc(app: ^Aplicacao, fileiras: []Fileira_Visivel) {
	aba := aba_atual(app)
	documento := &aba.documento
	if editor.tem_selecao(documento.cursor) || eh_diretorio(aba) || eh_lista_locais(aba) {
		return
	}
	par, achou := editor.par_no_cursor(documento, ALCANCE_LINHAS_PAR)
	if !achou {
		return
	}
	for fileira in fileiras {
		for posicao in par {
			if retangulo, toca := retangulo_do_trecho(&app.fonte, fileira, posicao, posicao + 1); toca {
				rl.DrawRectangleRec(retangulo, COR_PAR_AGRUPADORES)
			}
		}
	}
}

@(private)
desenhar_textos :: proc(app: ^Aplicacao, fileiras: []Fileira_Visivel) {
	tokens := make([dynamic]editor.Token, context.temp_allocator)
	restantes: []editor.Token
	for fileira, i in fileiras {
		if i == 0 || fileira.linha != fileiras[i - 1].linha {
			tokens_da_aba(aba_atual(app), fileira.linha, fileira.texto, &tokens)
			restantes = tokens[:]
		}
		restantes = desenhar_fileira(&app.fonte, fileira, restantes)
	}
}

@(private)
tokens_da_aba :: proc(aba: ^Aba, linha: int, texto: []u8, tokens: ^[dynamic]editor.Token) {
	switch {
	case eh_diretorio(aba):
		tokens_do_diretorio(aba, linha, texto, tokens)
	case eh_lista_locais(aba):
		tokens_dos_locais(linha, texto, tokens)
	case:
		editor.tokens_da_linha(&aba.documento, linha, texto, tokens)
	}
}

// Devolve os tokens que sobram para as fileiras de baixo da mesma linha.
@(private)
desenhar_fileira :: proc(fonte: ^Fonte, fileira: Fileira_Visivel, tokens: []editor.Token) -> (restantes: []editor.Token) {
	restantes = tokens
	y := fileira.y + (fonte.altura_linha - fonte.tamanho) / 2
	coluna := fileira.coluna_inicio
	for i := fileira.inicio; i < fileira.fim; {
		caractere, tamanho := utf8.decode_rune_in_bytes(fileira.texto[i:])
		for len(restantes) > 0 && restantes[0].fim <= i {
			restantes = restantes[1:]
		}
		if caractere != ' ' && caractere != '\t' {
			x := fileira.x + f32(fileira.recuo + coluna - fileira.coluna_inicio) * fonte.largura
			cor := COR_TEXTO
			if len(restantes) > 0 && restantes[0].inicio <= i {
				cor = cor_do_token(restantes[0].tipo)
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
	return
}

@(private)
desenhar_cursor :: proc(app: ^Aplicacao, fileiras: []Fileira_Visivel) {
	ponto, visivel := ponto_do_cursor(app, fileiras)
	if !visivel {
		return
	}
	if app.entrada.modo == .Nenhum {
		ponto.x = desenhar_acento_pendente(&app.fonte, ponto)
	}
	rl.DrawRectangleRec({ponto.x, ponto.y, LARGURA_CURSOR, app.fonte.altura_linha}, COR_CURSOR)
}

// O topo do cursor na janela.
ponto_do_cursor :: proc(app: ^Aplicacao, fileiras: []Fileira_Visivel) -> (ponto: rl.Vector2, visivel: bool) {
	posicao := documento_atual(app).cursor.posicao
	for fileira in fileiras {
		if retangulo, toca := retangulo_do_trecho(&app.fonte, fileira, posicao, posicao); toca {
			return {retangulo.x, retangulo.y}, true
		}
	}
	return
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
desenhar_numeracao :: proc(app: ^Aplicacao, area: rl.Rectangle, fileiras: []Fileira_Visivel) {
	fonte := &app.fonte
	documento := documento_atual(app)
	rl.DrawRectangleRec({0, area.y, area.x, area.height}, COR_FUNDO_NUMERACAO)
	linha_cursor := editor.linha_de_posicao(&documento.indice, documento.cursor.posicao)
	numero: [24]u8
	for fileira in fileiras {
		if fileira.numero > 0 {
			continue // a linha já tem o número na primeira fileira
		}
		texto := strconv.write_int(numero[:], i64(fileira.linha + 1), 10)
		x := area.x - MARGEM_NUMERACAO - f32(len(texto)) * fonte.largura
		y := fileira.y + (fonte.altura_linha - fonte.tamanho) / 2
		desenhar_texto(fonte, texto, {x, y}, fileira.linha == linha_cursor ? COR_NUMERACAO_ATUAL : COR_NUMERACAO)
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
	espaco_contagem: [64]u8
	esquerda := juntar_em(espaco[:], nome, marca,
		"   L ", strconv.write_int(numero_linha[:], i64(linha + 1), 10),
		", C ", strconv.write_int(numero_coluna[:], i64(coluna + 1), 10),
		texto_da_contagem(documento, espaco_contagem[:]))
	x := desenhar_texto(fonte, esquerda, {MARGEM_NUMERACAO, y_texto}, COR_TEXTO_STATUS)
	if diagnostico, achou := diagnostico_na_linha(aba, linha); achou {
		desenhar_texto(fonte, primeira_linha(diagnostico.mensagem), {x + 3 * fonte.largura, y_texto}, cor_da_severidade(diagnostico.severidade))
	} else {
		desenhar_texto(fonte, mensagem_atual(app), {x + 3 * fonte.largura, y_texto}, COR_AVISO)
	}
}

// "   120 palavras"; vazio se o arquivo não é .md nem .tex, ou se a primeira
// contagem ainda não chegou ao fim.
@(private)
texto_da_contagem :: proc(documento: ^editor.Documento, espaco: []u8) -> string {
	total, contou := documento.contagem.total.?
	if !contou {
		return ""
	}
	numero: [24]u8
	return juntar_em(espaco, "   ", strconv.write_int(numero[:], i64(total), 10), total == 1 ? " palavra" : " palavras")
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
desenhar_diagnosticos :: proc(app: ^Aplicacao, fileiras: []Fileira_Visivel) {
	aba := aba_atual(app)
	if len(aba.diagnosticos) == 0 || aba.cliente == nil {
		return
	}
	documento := &aba.documento
	for diagnostico in aba.diagnosticos {
		intervalo := diagnostico.intervalo
		if intervalo.end.line < fileiras[0].linha || intervalo.start.line > slice.last(fileiras).linha {
			continue
		}
		inicio := posicao_do_servidor(documento, intervalo.start, aba.cliente.utf16)
		fim := max(posicao_do_servidor(documento, intervalo.end, aba.cliente.utf16), inicio)
		for fileira in fileiras {
			trecho := retangulo_do_trecho(&app.fonte, fileira, inicio, fim) or_continue
			// Trecho vazio (comum em "falta algo aqui") ainda marca um caractere.
			largura := max(trecho.width, app.fonte.largura)
			y := trecho.y + trecho.height - ALTURA_ONDULADO - 1
			desenhar_ondulado(trecho.x, trecho.x + largura, y, cor_da_severidade(diagnostico.severidade))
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
