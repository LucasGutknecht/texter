package interface

import "core:os"
import "core:strings"
import "core:unicode/utf8"
import rl "vendor:raylib"

import "../arquivos"
import "../editor"

ITENS_VISIVEIS_CAMINHO :: 10

Modo_Entrada :: enum u8 {
	Nenhum,
	Abrir,
	Buscar,
	Substituir,
	Salvar_Como,
	// Operações da visão de pasta (diretorio.odin).
	Criar_Pasta,
	Novo_Arquivo,
	Renomear,
	Copiar,
	Filtrar_Pasta,
}

// Campo de uma linha na base da janela. Edita só no fim do texto, o que basta
// para caminhos e termos de busca.
//
// Nos modos de caminho, como o find-file do Emacs: lista as entradas da pasta
// digitada que contêm o termo depois da última barra.
//
// O que se confirma vale para `aba`, e não para a atual: um arquivo solto na
// janela ou uma resposta em segundo plano (definição, referências) pode trocar
// de aba com a barra aberta.
Barra_Entrada :: struct {
	modo:           Modo_Entrada,
	aba:            ^Aba, // em que a barra foi aberta
	texto:          [dynamic]u8,
	origem_busca:   int, // posição do cursor quando a busca começou
	sem_ocorrencia: bool,
	alvo:           [dynamic]u8, // o trecho a substituir, como foi selecionado
	ocorrencias:    int, // do alvo, no texto todo
	listagem:       arquivos.Listagem_Pasta,
	pasta_listada:  [dynamic]u8, // a pasta de `listagem`, para só reler quando ela muda
	candidatos:     [dynamic]int, // índices em listagem.entradas
	selecionado:    int, // índice em candidatos
}

ROTULOS_ENTRADA := [Modo_Entrada]string{
	.Nenhum      = "",
	.Abrir       = "abrir: ",
	.Buscar      = "buscar: ",
	.Substituir  = "substituir por: ",
	.Salvar_Como = "salvar como: ",
	.Criar_Pasta  = "nova pasta: ",
	.Novo_Arquivo = "novo arquivo: ",
	.Renomear     = "renomear para: ",
	.Copiar       = "copiar para: ",
	.Filtrar_Pasta = "filtrar: ",
}

destruir_barra_entrada :: proc(barra: ^Barra_Entrada) {
	delete(barra.texto)
	delete(barra.alvo)
	delete(barra.pasta_listada)
	delete(barra.candidatos)
	arquivos.destruir_listagem(&barra.listagem)
}

eh_modo_caminho :: proc(modo: Modo_Entrada) -> bool {
	return modo != .Nenhum && modo != .Buscar && modo != .Substituir && modo != .Filtrar_Pasta
}

abrir_barra :: proc(app: ^Aplicacao, modo: Modo_Entrada) {
	barra := &app.entrada
	barra.modo = modo
	barra.sem_ocorrencia = false
	clear(&barra.texto)
	aba := aba_atual(app)
	barra.aba = aba
	switch modo {
	case .Nenhum, .Substituir:
	case .Abrir, .Salvar_Como, .Criar_Pasta, .Novo_Arquivo:
		pasta := arquivos.barras_de_caminho(pasta_da_aba(aba))
		append(&barra.texto, pasta)
		if !strings.has_suffix(pasta, "/") {
			append(&barra.texto, "/")
		}
		atualizar_candidatos(app)
	case .Renomear, .Copiar:
		append(&barra.texto, arquivos.barras_de_caminho(app.caminho_pendente))
		atualizar_candidatos(app)
	case .Filtrar_Pasta:
		append(&barra.texto, ..aba.filtro[:])
	case .Buscar:
		inicio, _ := editor.selecao(aba.documento.cursor)
		barra.origem_busca = inicio
		append(&barra.texto, ..app.ultima_busca[:])
	}
}

fechar_barra :: proc(app: ^Aplicacao) {
	barra := &app.entrada
	barra.modo = .Nenhum
	arquivos.destruir_listagem(&barra.listagem)
	clear(&barra.pasta_listada)
	clear(&barra.candidatos)
}

processar_barra :: proc(app: ^Aplicacao, modificadores: Modificadores) {
	barra := &app.entrada
	mudou := false

	if modificadores.comando {
		if acionada(.V) {
			for valor in transmute([]u8)string(rl.GetClipboardText()) {
				valor := valor
				when ODIN_OS == .Windows {
					if eh_modo_caminho(barra.modo) && valor == '\\' {
						valor = '/'
					}
				}
				if valor != '\n' && valor != '\r' {
					append(&barra.texto, valor)
				}
			}
			mudou = true
		}
		for rl.GetCharPressed() != 0 {}
	} else {
		for caractere := proximo_caractere(); caractere != 0; caractere = proximo_caractere() {
			when ODIN_OS == .Windows {
				if eh_modo_caminho(barra.modo) && caractere == '\\' {
					caractere = '/'
				}
			}
			codificado, tamanho := utf8.encode_rune(caractere)
			append(&barra.texto, ..codificado[:tamanho])
			mudou = true
		}
		if mudou && eh_modo_caminho(barra.modo) {
			aplicar_atalho_de_pasta(barra)
		}
	}
	if acionada(.BACKSPACE) && len(barra.texto) > 0 {
		apagar_na_barra(barra)
		mudou = true
	}
	if mudou && eh_modo_caminho(barra.modo) {
		atualizar_candidatos(app)
	}
	if eh_modo_caminho(barra.modo) && processar_teclas_caminho(app, modificadores) {
		return
	}
	if barra.modo == .Filtrar_Pasta && processar_setas_filtro(app, modificadores) {
		return
	}

	switch {
	case rl.IsKeyPressed(.ESCAPE) && barra.modo == .Filtrar_Pasta:
		fechar_barra(app)
		filtrar_diretorio(app, barra.aba, "")
	case rl.IsKeyPressed(.ESCAPE):
		fechar_barra(app)
	case acionada(.ENTER) || acionada(.KP_ENTER):
		confirmar_barra(app, modificadores)
	case mudou && barra.modo == .Buscar:
		// Busca incremental: sempre a partir de onde a busca começou.
		buscar(app, barra.origem_busca, .Proxima)
	case mudou && barra.modo == .Filtrar_Pasta:
		filtrar_diretorio(app, barra.aba, string(barra.texto[:]))
	}
}

// Num caminho que termina em barra, Backspace apaga a pasta inteira, como no Emacs.
@(private)
apagar_na_barra :: proc(barra: ^Barra_Entrada) {
	texto := string(barra.texto[:])
	if eh_modo_caminho(barra.modo) && strings.has_suffix(texto, "/") {
		resize(&barra.texto, len(arquivos.subir_pasta(texto)))
		return
	}
	_, tamanho := utf8.decode_last_rune(barra.texto[:])
	resize(&barra.texto, len(barra.texto) - tamanho)
}

@(private)
aplicar_atalho_de_pasta :: proc(barra: ^Barra_Entrada) {
	pasta_pessoal, _ := os.user_home_dir(context.temp_allocator)
	if novo, ok := arquivos.aplicar_atalho_de_pasta(string(barra.texto[:]), pasta_pessoal, context.temp_allocator); ok {
		substituir_texto(barra, novo)
	}
}

// Setas (ou Ctrl+N/Ctrl+P) escolhem, Tab insere o escolhido e Ctrl+J usa o
// texto como está. Devolve true se consumiu a tecla.
@(private)
processar_teclas_caminho :: proc(app: ^Aplicacao, modificadores: Modificadores) -> bool {
	barra := &app.entrada
	ultimo := max(len(barra.candidatos) - 1, 0)
	switch {
	case acionada(.DOWN), modificadores.controle && acionada(.N):
		barra.selecionado = min(barra.selecionado + 1, ultimo)
	case acionada(.UP), modificadores.controle && acionada(.P):
		barra.selecionado = max(barra.selecionado - 1, 0)
	case acionada(.TAB):
		if caminho, eh_pasta, ok := candidato_escolhido(barra); ok {
			substituir_texto(barra, caminho, eh_pasta ? "/" : "")
			atualizar_candidatos(app)
		}
	case modificadores.controle && rl.IsKeyPressed(.J):
		concluir_caminho(app, strings.clone(string(barra.texto[:]), context.temp_allocator))
	case:
		return false
	}
	return true
}

// Com o filtro aberto, as setas (ou Ctrl+N/Ctrl+P) andam pelas entradas que
// sobraram, sem fechar a barra.
@(private)
processar_setas_filtro :: proc(app: ^Aplicacao, modificadores: Modificadores) -> bool {
	switch {
	case acionada(.DOWN), modificadores.controle && acionada(.N):
		mover_no_diretorio(app, app.entrada.aba, 1)
	case acionada(.UP), modificadores.controle && acionada(.P):
		mover_no_diretorio(app, app.entrada.aba, -1)
	case:
		return false
	}
	return true
}

@(private)
substituir_texto :: proc(barra: ^Barra_Entrada, partes: ..string) {
	clear(&barra.texto)
	for parte in partes {
		append(&barra.texto, parte)
	}
}

// Relê a pasta se ela mudou e refiltra pelo termo; a escolha volta ao primeiro.
@(private)
atualizar_candidatos :: proc(app: ^Aplicacao) {
	barra := &app.entrada
	pasta, termo := arquivos.separar_caminho(string(barra.texto[:]))
	if pasta != string(barra.pasta_listada[:]) {
		listar(app, pasta)
	}
	arquivos.filtrar_entradas(barra.listagem.entradas, termo, &barra.candidatos)
	barra.selecionado = 0
}

// Pasta inexistente é o normal enquanto se digita um caminho novo: lista vazia.
@(private)
listar :: proc(app: ^Aplicacao, pasta: string) {
	barra := &app.entrada
	arquivos.destruir_listagem(&barra.listagem)
	clear(&barra.pasta_listada)
	append(&barra.pasta_listada, pasta)
	listagem, erro := arquivos.listar_pasta(pasta == "" ? "." : pasta)
	if erro != nil && erro != .Not_Exist {
		avisar(app, "não foi possível listar ", pasta, ": ", os.error_string(erro))
	}
	barra.listagem = listagem
}

// O caminho do candidato escolhido; ok = false se não há candidatos.
@(private)
candidato_escolhido :: proc(barra: ^Barra_Entrada) -> (caminho: string, eh_pasta, ok: bool) {
	if len(barra.candidatos) == 0 {
		return "", false, false
	}
	entrada := barra.listagem.entradas[barra.candidatos[barra.selecionado]]
	pasta, _ := arquivos.separar_caminho(string(barra.texto[:]))
	return strings.concatenate({pasta, entrada.nome}, context.temp_allocator), entrada.eh_pasta, true
}

@(private)
concluir_caminho :: proc(app: ^Aplicacao, caminho: string) {
	modo := app.entrada.modo
	fechar_barra(app)
	mostrar_aba(app, app.entrada.aba)
	switch modo {
	case .Abrir:
		// Como o find-file do Emacs numa pasta, que abre o dired.
		if os.is_dir(caminho) {
			abrir_diretorio(app, caminho, "")
		} else {
			abrir_aba(app, caminho)
		}
	case .Salvar_Como:
		salvar_como(app, caminho)
	case .Criar_Pasta, .Novo_Arquivo, .Renomear, .Copiar:
		executar_operacao_pasta(app, modo, caminho)
	case .Nenhum, .Buscar, .Substituir, .Filtrar_Pasta:
	}
}

@(private)
confirmar_barra :: proc(app: ^Aplicacao, modificadores: Modificadores) {
	barra := &app.entrada
	texto := string(barra.texto[:])
	switch barra.modo {
	case .Nenhum:
	case .Criar_Pasta, .Novo_Arquivo, .Renomear, .Copiar:
		// O texto nomeia algo novo: Enter usa o que foi digitado, e Tab completa.
		concluir_caminho(app, strings.clone(texto, context.temp_allocator))
	case .Abrir, .Salvar_Como:
		// Enter numa pasta entra nela; num arquivo, conclui. Sem candidatos, vale o texto.
		caminho, eh_pasta, ok := candidato_escolhido(barra)
		if !ok {
			concluir_caminho(app, strings.clone(texto, context.temp_allocator))
		} else if eh_pasta {
			substituir_texto(barra, caminho, "/")
			atualizar_candidatos(app)
		} else {
			concluir_caminho(app, caminho)
		}
	case .Buscar:
		repetir_busca(app, modificadores.shift ? .Anterior : .Proxima)
	case .Substituir:
		confirmar_substituicao(app, modificadores)
	case .Filtrar_Pasta:
		// O filtro continua valendo; Enter já abre a entrada escolhida.
		fechar_barra(app)
		mostrar_aba(app, barra.aba)
		abrir_entrada(app, barra.aba)
	}
}

Direcao_Busca :: enum u8 {
	Proxima,
	Anterior,
}

// Procura o texto da barra (ou a última busca, ou o alvo da substituição) e
// seleciona a ocorrência.
buscar :: proc(app: ^Aplicacao, a_partir: int, direcao: Direcao_Busca) {
	if app.entrada.modo == .Buscar {
		clear(&app.ultima_busca)
		append(&app.ultima_busca, ..app.entrada.texto[:])
	}
	busca := busca_atual(app)
	if len(busca.padrao) == 0 {
		return
	}
	documento := documento_atual(app)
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
	selecionar_ocorrencia(app, posicao, len(busca.padrao))
}

selecionar_ocorrencia :: proc(app: ^Aplicacao, posicao, tamanho: int) {
	documento_atual(app).cursor = {posicao = posicao + tamanho, ancora = posicao, coluna_desejada = editor.SEM_COLUNA_DESEJADA}
	revelar_cursor(app)
}

// Próxima ocorrência depois da seleção atual (ou anterior, antes dela).
repetir_busca :: proc(app: ^Aplicacao, direcao: Direcao_Busca) {
	inicio, fim := editor.selecao(documento_atual(app).cursor)
	buscar(app, direcao == .Proxima ? fim : inicio, direcao)
}

// Ao substituir, vale a grafia exata do alvo: trocar "nome" não toca em "Nome".
busca_atual :: proc(app: ^Aplicacao) -> editor.Busca {
	if app.entrada.modo == .Substituir {
		return {padrao = app.entrada.alvo[:]}
	}
	return editor.preparar_busca(app.ultima_busca[:])
}

// O que realçar na tela: só enquanto a barra de buscar ou de substituir está aberta.
busca_realcada :: proc(app: ^Aplicacao) -> editor.Busca {
	if app.entrada.modo != .Buscar && app.entrada.modo != .Substituir {
		return {}
	}
	return busca_atual(app)
}
