package interface

import "core:os"
import "core:strings"
when ODIN_OS != .Windows {
	import "core:sys/posix"
}
import "core:time"
import rl "vendor:raylib"

import "../arquivos"
import "../editor"
import "../lsp"

Acao_Confirmacao :: enum u8 {
	Cancelar,
	Salvar_Tudo_E_Sair,
	Sair_Sem_Salvar,
	Sobrescrever,
	Recarregar,
	Salvar_E_Fechar_Aba,
	Fechar_Aba_Sem_Salvar,
	Sobrescrever_Outro_Arquivo,
	Apagar_Entrada,
}

Opcao_Confirmacao :: struct {
	tecla:  rl.KeyboardKey,
	rotulo: string,
	acao:   Acao_Confirmacao,
}

// Pergunta modal: enquanto ativa, só as teclas das opções valem.
Confirmacao :: struct {
	ativa:    bool,
	pergunta: string,
	opcoes:   []Opcao_Confirmacao,
	aba:      ^Aba, // a aba a que a pergunta se refere
}

Aplicacao :: struct {
	abas:                  [dynamic]^Aba,
	atual:                 int,
	fonte:                 Fonte,
	confirmacao:           Confirmacao,
	entrada:               Barra_Entrada,
	ultima_busca:          [dynamic]u8,
	caminho_pendente:      string, // destino de "salvar como" ou alvo de uma operação de pasta, à espera
	texto_pergunta:        [512]u8, // para perguntas que citam um nome
	pasta_recuperacao:     string, // vazio se não foi possível criá-la
	contador_diarios:      int,
	ultima_sincronizacao:  time.Tick,
	mensagem:              [512]u8,
	tamanho_mensagem:      int,
	mostrar_desempenho:    bool,
	tempo_quadro:          time.Duration,
	selecionando:          bool, // arrastando o mouse
	ultima_edicao:         time.Tick,
	ultimo_clique:         time.Tick,
	posicao_clique:        int,
	estava_focada:         bool,
	clientes:              [dynamic]^lsp.Cliente,
	contador_pedidos:      int,
	path_do_shell_lido:    bool,
	completar:             Popup_Completar,
	preferencias:          arquivos.Preferencias,
	hover:                 Caixa_Hover,
	pedido_definicao:      int,
	busca:                 ^Busca_Externa, // busca de referências em andamento; nil se nenhuma
	deve_sair:             bool,
	redesenhar_logo:       bool, // há trabalho pendente: não esperar por eventos
}

INTERVALO_SINCRONIZACAO_DIARIO :: 2 * time.Second

OPCOES_SAIR := [?]Opcao_Confirmacao{
	{.S, "S salvar tudo e sair", .Salvar_Tudo_E_Sair},
	{.D, "D descartar e sair", .Sair_Sem_Salvar},
	{.ESCAPE, "Esc cancelar", .Cancelar},
}

OPCOES_FECHAR_ABA := [?]Opcao_Confirmacao{
	{.S, "S salvar e fechar", .Salvar_E_Fechar_Aba},
	{.D, "D descartar", .Fechar_Aba_Sem_Salvar},
	{.ESCAPE, "Esc cancelar", .Cancelar},
}

OPCOES_ALTERADO_FORA := [?]Opcao_Confirmacao{
	{.O, "O sobrescrever", .Sobrescrever},
	{.R, "R recarregar do disco", .Recarregar},
	{.ESCAPE, "Esc cancelar", .Cancelar},
}

OPCOES_ARQUIVO_EXISTE := [?]Opcao_Confirmacao{
	{.O, "O sobrescrever", .Sobrescrever_Outro_Arquivo},
	{.ESCAPE, "Esc cancelar", .Cancelar},
}

executar :: proc(argumentos: []string) -> int {
	rl.SetConfigFlags({.WINDOW_RESIZABLE, .WINDOW_HIGHDPI, .VSYNC_HINT})
	rl.SetTraceLogLevel(.ERROR)
	rl.InitWindow(LARGURA_JANELA_INICIAL, ALTURA_JANELA_INICIAL, "texter")
	if !rl.IsWindowReady() {
		os.write_string(os.stderr, "texter: não foi possível abrir a janela (há um monitor ativo?)\n")
		return 1
	}
	defer rl.CloseWindow()
	rl.SetExitKey(.KEY_NULL)
	rl.EnableEventWaiting()
	corrigir_acento_pendente()
	// Escrever no pipe de um servidor de linguagem que morreu não pode derrubar o editor.
	when ODIN_OS != .Windows {
		posix.signal(.SIGPIPE, auto_cast posix.SIG_IGN)
	}

	registrador, erro_registro := arquivos.abrir_registro()
	if erro_registro != nil {
		registrador = context.logger
	}
	// Fora de bloco: no Odin, mudar o context dentro de um `if` só vale até o fim dele.
	context.logger = registrador
	defer if erro_registro == nil {
		arquivos.fechar_registro(registrador)
	}

	app: Aplicacao
	defer encerrar(&app)
	if erro_registro != nil {
		avisar(&app, "registro de erros indisponível: ", arquivos.mensagem_erro(erro_registro))
	}
	aviso_fonte: string
	app.fonte, aviso_fonte = carregar_fonte(TAMANHO_FONTE)
	if aviso_fonte != "" {
		avisar(&app, aviso_fonte)
	}
	carregar_preferencias(&app)
	preparar_recuperacao(&app)
	for caminho in argumentos {
		abrir_aba(&app, caminho)
	}
	if len(app.abas) == 0 {
		nova_aba(&app)
	}

	for !app.deve_sair {
		inicio_quadro := time.tick_now()
		app.redesenhar_logo = false
		if rl.WindowShouldClose() {
			pedir_para_sair(&app)
		}
		verificar_foco(&app)
		processar_arquivos_soltos(&app)
		processar_servidores(&app)
		processar_busca(&app)
		processar_entrada(&app)
		processar_alteracoes(&app)
		rl.BeginDrawing()
		desenhar(&app)
		app.tempo_quadro = time.tick_since(inicio_quadro)
		if app.redesenhar_logo {
			rl.DisableEventWaiting()
		} else {
			rl.EnableEventWaiting()
		}
		rl.EndDrawing()
		free_all(context.temp_allocator)
	}
	return 0
}

// Ao sair, só os diários de textos ainda modificados (por uma saída sem
// confirmação, que não deveria ocorrer) sobrevivem; os demais já foram apagados.
@(private)
encerrar :: proc(app: ^Aplicacao) {
	encerrar_busca(app)
	encerrar_servidores(app)
	destruir_popups(app)
	for aba in app.abas {
		destruir_aba(aba)
	}
	delete(app.abas)
	delete(app.ultima_busca)
	delete(app.caminho_pendente)
	delete(app.pasta_recuperacao)
	destruir_barra_entrada(&app.entrada)
	descarregar_fonte(&app.fonte)
}

avisar :: proc(app: ^Aplicacao, partes: ..string) {
	texto := juntar_em(app.mensagem[:], ..partes)
	app.tamanho_mensagem = len(texto)
	registrador := context.logger
	if registrador.procedure != nil && .Info >= registrador.lowest_level {
		registrador.procedure(registrador.data, .Info, texto, registrador.options)
	}
}

// Junta as partes no espaço dado, sem alocar; o que não couber é cortado.
juntar_em :: proc(espaco: []u8, partes: ..string) -> string {
	texto := strings.builder_from_bytes(espaco)
	for parte in partes {
		strings.write_string(&texto, parte)
	}
	return strings.to_string(texto)
}

mensagem_atual :: proc(app: ^Aplicacao) -> string {
	return string(app.mensagem[:app.tamanho_mensagem])
}

perguntar :: proc(app: ^Aplicacao, pergunta: string, opcoes: []Opcao_Confirmacao, aba: ^Aba) {
	app.confirmacao = {ativa = true, pergunta = pergunta, opcoes = opcoes, aba = aba}
}

pedir_para_sair :: proc(app: ^Aplicacao) {
	modificadas := 0
	for aba in app.abas {
		if editor.modificado(&aba.documento) {
			modificadas += 1
		}
	}
	if modificadas == 0 {
		app.deve_sair = true
		return
	}
	perguntar(app, modificadas == 1 ? "1 aba com alterações não salvas" : "abas com alterações não salvas", OPCOES_SAIR[:], nil)
}

executar_confirmacao :: proc(app: ^Aplicacao, acao: Acao_Confirmacao) {
	aba := app.confirmacao.aba
	app.confirmacao = {}
	switch acao {
	case .Cancelar:
	case .Salvar_Tudo_E_Sair:
		app.deve_sair = salvar_todas(app)
	case .Sair_Sem_Salvar:
		for outra in app.abas {
			arquivos.descartar_diario(&outra.diario)
		}
		app.deve_sair = true
	case .Sobrescrever:
		gravar(app, aba)
	case .Recarregar:
		recarregar_aba(app, aba)
	case .Salvar_E_Fechar_Aba:
		if salvar(app, aba) {
			fechar_aba(app, aba)
		}
	case .Fechar_Aba_Sem_Salvar:
		fechar_aba(app, aba)
	case .Sobrescrever_Outro_Arquivo:
		definir_caminho(app, aba, app.caminho_pendente)
		gravar(app, aba)
	case .Apagar_Entrada:
		executar_apagar(app, aba)
	}
}

@(private)
carregar_preferencias :: proc(app: ^Aplicacao) {
	app.preferencias = arquivos.PREFERENCIAS_PADRAO
	caminho, erro := arquivos.caminho_preferencias(context.temp_allocator)
	if erro == nil {
		app.preferencias, erro = arquivos.ler_preferencias(caminho)
	}
	if erro != nil {
		avisar(app, "preferências não lidas, valem as padrão: ", arquivos.mensagem_erro(erro))
	}
}

@(private)
guardar_preferencias :: proc(app: ^Aplicacao) -> arquivos.Erro {
	caminho := arquivos.caminho_preferencias(context.temp_allocator) or_return
	return arquivos.gravar_preferencias(caminho, app.preferencias)
}

@(private)
salvar_todas :: proc(app: ^Aplicacao) -> bool {
	for aba, i in app.abas {
		if !editor.modificado(&aba.documento) {
			continue
		}
		if !salvar(app, aba) {
			app.atual = i // mostra a aba que impediu a saída
			return false
		}
	}
	return true
}
