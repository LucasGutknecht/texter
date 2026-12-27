package interface

import "core:os"
import "core:strings"
import "core:time"
import rl "vendor:raylib"

import "../arquivos"
import "../editor"
import "../lsp"

Aba :: struct {
	documento:          editor.Documento,
	caminho:            string, // absoluto; vazio para um texto ainda sem arquivo
	info_disco:         arquivos.Info_Disco,
	rolagem:            editor.Posicao_Vertical, // o que está no topo da janela
	diario:             arquivos.Diario,
	alteracoes_salvas:  int, // quantas das alterações pendentes já estão no arquivo salvo
	cliente:            ^lsp.Cliente, // nil: sem servidor de linguagem
	uri:                string,
	id_linguagem:       string,
	versao:             int,
	aberta_no_servidor: bool,
	diagnosticos:       [dynamic]Diagnostico_Aba,
	eh_guia_atalhos:    bool,
	diretorio:          string, // não vazio: a aba mostra esta pasta (ver diretorio.odin)
	listagem:           arquivos.Listagem_Pasta, // as entradas da pasta, na ordem das linhas
	coluna_nome:        int, // onde os nomes começam nas linhas da pasta
	visiveis:           [dynamic]int, // índices em listagem.entradas que passam no filtro
	filtro:             [dynamic]u8, // termo que filtra a pasta pelo nome; vazio mostra todas
	raiz_locais:        string, // não vazio: a aba é a lista de locais (ver navegacao.odin)
}

aba_atual :: proc(app: ^Aplicacao) -> ^Aba {
	return app.abas[app.atual]
}

documento_atual :: proc(app: ^Aplicacao) -> ^editor.Documento {
	return &app.abas[app.atual].documento
}

mostrar_aba :: proc(app: ^Aplicacao, aba: ^Aba) {
	for outra, i in app.abas {
		if outra == aba {
			app.atual = i
			return
		}
	}
}

nova_aba :: proc(app: ^Aplicacao) -> ^Aba {
	aba := new(Aba)
	aba.documento, _ = editor.criar_documento(nil)
	append(&app.abas, aba)
	app.atual = len(app.abas) - 1
	return aba
}

// Só libera memória: não avisa o servidor (no encerramento ele já foi desligado).
destruir_aba :: proc(aba: ^Aba) {
	arquivos.fechar_diario(&aba.diario)
	editor.destruir_documento(&aba.documento)
	limpar_diagnosticos(aba)
	delete(aba.diagnosticos)
	delete(aba.uri)
	delete(aba.caminho)
	delete(aba.diretorio)
	arquivos.destruir_listagem(&aba.listagem)
	delete(aba.visiveis)
	delete(aba.filtro)
	delete(aba.raiz_locais)
	free(aba)
}

// Abre o arquivo numa aba (ou vai para a aba em que já está aberto). Se não
// existir, começa um texto vazio que será gravado nesse caminho.
// Devolve a aba aberta (ou já existente) e torna-a a atual; nil se falhou.
abrir_aba :: proc(app: ^Aplicacao, caminho: string) -> ^Aba {
	absoluto, erro_caminho := arquivos.caminho_absoluto(caminho, context.temp_allocator)
	if erro_caminho != nil {
		avisar(app, "caminho inválido ", caminho, ": ", os.error_string(erro_caminho))
		return nil
	}
	for aba, i in app.abas {
		if aba.caminho == absoluto {
			app.atual = i
			return aba
		}
	}

	documento, info, erro := carregar_documento(absoluto)
	if arquivos.nao_existe(erro) {
		avisar(app, "arquivo novo: ", absoluto)
	} else if erro != nil {
		editor.destruir_documento(&documento)
		avisar(app, "não foi possível abrir ", absoluto, ": ", arquivos.mensagem_erro(erro))
		return nil
	}

	aba := aba_vazia_reaproveitavel(app)
	if aba == nil {
		aba = nova_aba(app)
	} else {
		editor.destruir_documento(&aba.documento)
	}
	aba.documento = documento
	aba.info_disco = info
	definir_caminho(app, aba, absoluto)
	if aba.documento.somente_leitura {
		avisar(app, "arquivo binário: aberto somente para leitura")
	}
	return aba
}

// Lê o arquivo para um documento novo. Se o arquivo não existe, devolve um
// documento vazio junto com o erro.
@(private)
carregar_documento :: proc(caminho: string) -> (documento: editor.Documento, info: arquivos.Info_Disco, erro: arquivos.Erro) {
	lido, erro_leitura := arquivos.ler_arquivo(caminho, editor.TAMANHO_MAXIMO_ARQUIVO, editor.folga_lacuna)
	if erro_leitura != nil {
		documento, _ = editor.criar_documento(nil)
		return documento, {}, erro_leitura
	}
	documento_lido, erro_memoria := editor.adotar_documento(lido.dados, lido.tamanho)
	if erro_memoria != nil {
		return {}, {}, os.Error(erro_memoria)
	}
	documento_lido.somente_leitura = lido.binario
	return documento_lido, lido.info, nil
}

// A aba inicial vazia e intocada é substituída pelo primeiro arquivo aberto.
@(private)
aba_vazia_reaproveitavel :: proc(app: ^Aplicacao) -> ^Aba {
	if len(app.abas) == 0 {
		return nil
	}
	aba := aba_atual(app)
	if aba.caminho == "" && editor.tamanho_texto(&aba.documento) == 0 && !editor.pode_desfazer(&aba.documento.historico) {
		return aba
	}
	return nil
}

// Troca o caminho da aba e escolhe o realce e a contagem de palavras pela extensão.
definir_caminho :: proc(app: ^Aplicacao, aba: ^Aba, caminho: string) {
	// `caminho` pode ser o próprio aba.caminho: depois do delete, só `novo` vale.
	novo := strings.clone(caminho)
	delete(aba.caminho)
	aba.caminho = novo
	_, extensao := os.split_filename(os.base(novo))
	if editor.definir_linguagem(&aba.documento, editor.linguagem_da_extensao(extensao)) != nil {
		avisar(app, "memória insuficiente para o realce de sintaxe")
	}
	editor.definir_formato(&aba.documento, editor.formato_da_extensao(extensao))
	conectar_servidor(app, aba)
}

// Fecha sem perguntar; as alterações não salvas são descartadas.
fechar_aba :: proc(app: ^Aplicacao, aba: ^Aba) {
	for outra, i in app.abas {
		if outra != aba {
			continue
		}
		arquivos.descartar_diario(&aba.diario)
		desconectar_servidor(aba)
		if app.completar.aba == aba {
			fechar_completar(app)
		}
		if app.hover.aba == aba {
			fechar_hover(app)
		}
		destruir_aba(aba)
		ordered_remove(&app.abas, i)
		break
	}
	if len(app.abas) == 0 {
		nova_aba(app)
	}
	app.atual = clamp(app.atual, 0, len(app.abas) - 1)
}

pedir_para_fechar_aba :: proc(app: ^Aplicacao, aba: ^Aba) {
	if !editor.modificado(&aba.documento) {
		fechar_aba(app, aba)
		return
	}
	perguntar(app, "a aba tem alterações não salvas", OPCOES_FECHAR_ABA[:], aba)
}

// Antes de gravar, confere se outro programa mudou o arquivo desde que o abrimos.
salvar :: proc(app: ^Aplicacao, aba: ^Aba) -> bool {
	if aba.documento.somente_leitura {
		avisar(app, "documento somente leitura")
		return false
	}
	if aba.caminho == "" {
		mostrar_aba(app, aba) // a barra vale para a aba em que é aberta
		abrir_barra(app, .Salvar_Como)
		return false
	}
	if alterado_fora(aba) {
		perguntar(app, "o arquivo mudou no disco desde que foi aberto", OPCOES_ALTERADO_FORA[:], aba)
		return false
	}
	return gravar(app, aba)
}

// Salvar com outro nome; se o destino já existe, pergunta antes.
salvar_como :: proc(app: ^Aplicacao, caminho: string) {
	aba := aba_atual(app)
	absoluto, erro := arquivos.caminho_absoluto(caminho, context.temp_allocator)
	if erro != nil {
		avisar(app, "caminho inválido ", caminho, ": ", os.error_string(erro))
		return
	}
	if absoluto != aba.caminho && os.exists(absoluto) {
		delete(app.caminho_pendente)
		app.caminho_pendente = strings.clone(absoluto)
		perguntar(app, "o arquivo já existe", OPCOES_ARQUIVO_EXISTE[:], aba)
		return
	}
	definir_caminho(app, aba, absoluto)
	gravar(app, aba)
}

gravar :: proc(app: ^Aplicacao, aba: ^Aba) -> bool {
	// O servidor precisa receber as mudanças pendentes antes do didSave.
	consumir_alteracoes(app, aba)
	antes, depois := editor.metades(&aba.documento.buffer)
	info, erro := arquivos.salvar_atomico(aba.caminho, antes, depois)
	if erro != nil {
		avisar(app, "falha ao salvar ", aba.caminho, ": ", arquivos.mensagem_erro(erro))
		return false
	}
	aba.info_disco = info
	editor.marcar_salvo(&aba.documento.historico)
	// O arquivo salvo é a nova base: o diário antigo deixa de servir, e as
	// alterações pendentes até aqui já estão no arquivo.
	arquivos.descartar_diario(&aba.diario)
	aba.alteracoes_salvas = len(aba.documento.alteracoes.lista)
	if aba.cliente != nil && aba.aberta_no_servidor {
		lsp.salvar_documento(aba.cliente, aba.uri, aba.cliente.salvar_com_texto ? texto_inteiro(&aba.documento) : "")
	}
	avisar(app, "salvo: ", aba.caminho)
	return true
}

// Recarrega do disco, descartando as alterações em memória; o cursor fica perto de onde estava.
recarregar_aba :: proc(app: ^Aplicacao, aba: ^Aba) {
	documento, info, erro := carregar_documento(aba.caminho)
	if erro != nil {
		avisar(app, "não foi possível recarregar ", aba.caminho, ": ", arquivos.mensagem_erro(erro))
		editor.destruir_documento(&documento)
		return
	}
	posicao := aba.documento.cursor.posicao
	editor.destruir_documento(&aba.documento)
	arquivos.descartar_diario(&aba.diario)
	aba.documento = documento
	aba.info_disco = info
	aba.alteracoes_salvas = 0
	definir_caminho(app, aba, aba.caminho)
	editor.colocar_cursor(&aba.documento, min(posicao, editor.tamanho_texto(&aba.documento)))
}

@(private)
alterado_fora :: proc(aba: ^Aba) -> bool {
	atual, erro := arquivos.info_disco(aba.caminho)
	if erro != nil {
		return false // arquivo novo ou apagado: gravar recria
	}
	return atual.tamanho != aba.info_disco.tamanho || atual.modificado_em != aba.info_disco.modificado_em
}

// Ao voltar o foco para a janela, recarrega os arquivos que mudaram no disco e
// não têm alterações aqui; os que têm alterações só recebem um aviso.
verificar_foco :: proc(app: ^Aplicacao) {
	focada := rl.IsWindowFocused()
	defer app.estava_focada = focada
	if !focada || app.estava_focada {
		return
	}
	for aba in app.abas {
		if aba.caminho == "" || aba.info_disco == {} || !alterado_fora(aba) {
			continue
		}
		if editor.modificado(&aba.documento) {
			avisar(app, os.base(aba.caminho), " mudou no disco; ao salvar, será perguntado o que fazer")
		} else {
			recarregar_aba(app, aba)
			avisar(app, "recarregado do disco: ", os.base(aba.caminho))
		}
	}
}

processar_arquivos_soltos :: proc(app: ^Aplicacao) {
	if !rl.IsFileDropped() {
		return
	}
	soltos := rl.LoadDroppedFiles()
	defer rl.UnloadDroppedFiles(soltos)
	for i in 0 ..< int(soltos.count) {
		abrir_aba(app, string(soltos.paths[i]))
	}
}

// Consome as alterações de cada documento: diário de recuperação e servidor de linguagem.
processar_alteracoes :: proc(app: ^Aplicacao) {
	sincronizar := time.tick_since(app.ultima_sincronizacao) > INTERVALO_SINCRONIZACAO_DIARIO
	for aba in app.abas {
		consumir_alteracoes(app, aba)
		if !sincronizar {
			continue
		}
		if erro := arquivos.sincronizar_diario(&aba.diario); erro != nil {
			avisar(app, "falha ao sincronizar o diário de recuperação: ", arquivos.mensagem_erro(erro))
		}
	}
	if sincronizar {
		app.ultima_sincronizacao = time.tick_now()
	}
}

consumir_alteracoes :: proc(app: ^Aplicacao, aba: ^Aba) {
	registrar_no_diario(app, aba)
	sincronizar_servidor(aba)
	ajustar_diagnosticos(aba)
	editor.limpar_alteracoes(&aba.documento.alteracoes)
	aba.alteracoes_salvas = 0
}

@(private)
registrar_no_diario :: proc(app: ^Aplicacao, aba: ^Aba) {
	documento := &aba.documento
	if !editor.modificado(documento) {
		// Voltou ao texto salvo (por desfazer): o diário não é mais necessário.
		arquivos.descartar_diario(&aba.diario)
		return
	}
	pendentes := documento.alteracoes.lista[aba.alteracoes_salvas:]
	if len(pendentes) == 0 || app.pasta_recuperacao == "" {
		return
	}
	if aba.diario.arquivo == nil {
		app.contador_diarios += 1
		cabecalho := arquivos.Cabecalho_Diario{aba.caminho, aba.info_disco}
		diario, erro := arquivos.criar_diario(app.pasta_recuperacao, cabecalho, app.contador_diarios)
		if erro != nil {
			avisar(app, "falha ao criar o diário de recuperação: ", arquivos.mensagem_erro(erro))
			return
		}
		aba.diario = diario
	}

	registros := make([dynamic]u8, context.temp_allocator)
	editor.codificar_alteracoes(&documento.alteracoes, &registros, aba.alteracoes_salvas)
	if erro := arquivos.anexar_diario(&aba.diario, registros[:]); erro != nil {
		avisar(app, "falha ao gravar o diário de recuperação: ", arquivos.mensagem_erro(erro))
	}
}

// Prepara a pasta dos diários e reabre, em abas, o que ficou de sessões que
// terminaram sem salvar.
preparar_recuperacao :: proc(app: ^Aplicacao) {
	pasta, erro := arquivos.pasta_recuperacao()
	if erro != nil {
		avisar(app, "sem recuperação de queda: ", arquivos.mensagem_erro(erro))
		return
	}
	app.pasta_recuperacao = pasta
	orfaos, _ := arquivos.listar_diarios_orfaos(pasta, context.temp_allocator)
	for caminho in orfaos {
		recuperar_diario(app, caminho)
	}
}

@(private)
recuperar_diario :: proc(app: ^Aplicacao, caminho_diario: string) {
	cabecalho, registros, dados, erro := arquivos.ler_diario(caminho_diario)
	defer delete(dados)
	if erro != nil {
		avisar(app, "diário ilegível mantido em ", caminho_diario)
		return
	}

	// Sem informação de disco, a base era um texto vazio (sem arquivo, ou um
	// arquivo que ainda não existia quando o diário começou).
	documento: editor.Documento
	if cabecalho.info_base == {} {
		documento, _ = editor.criar_documento(nil)
	} else {
		info: arquivos.Info_Disco
		documento, info, erro = carregar_documento(cabecalho.caminho_base)
		// Reaplicar sobre um arquivo diferente do original corromperia o texto.
		if erro != nil || info.tamanho != cabecalho.info_base.tamanho || info.modificado_em != cabecalho.info_base.modificado_em {
			editor.destruir_documento(&documento)
			avisar(app, "o arquivo de ", cabecalho.caminho_base, " mudou; diário mantido em ", caminho_diario)
			return
		}
	}
	documento.somente_leitura = false
	validos, _ := editor.reproduzir_diario(&documento, registros)

	aba := nova_aba(app)
	editor.destruir_documento(&aba.documento)
	aba.documento = documento
	aba.info_disco = cabecalho.info_base
	if cabecalho.caminho_base != "" {
		definir_caminho(app, aba, cabecalho.caminho_base)
	}
	// Grava o diário novo antes de apagar o antigo: em nenhum momento o texto
	// recuperado fica sem cópia no disco.
	registrar_no_diario(app, aba)
	editor.limpar_alteracoes(&aba.documento.alteracoes)
	if aba.diario.arquivo == nil && editor.modificado(&aba.documento) {
		return // sem diário novo: o antigo fica
	}
	arquivos.sincronizar_diario(&aba.diario)
	os.remove(caminho_diario)

	nome := cabecalho.caminho_base == "" ? "texto sem arquivo" : os.base(cabecalho.caminho_base)
	if validos < len(registros) {
		avisar(app, "recuperado (parcialmente; o fim do diário estava corrompido): ", nome)
	} else {
		avisar(app, "recuperadas alterações não salvas: ", nome)
	}
}

nome_da_aba :: proc(aba: ^Aba, espaco: []u8) -> string {
	nome := aba.caminho == "" ? "sem título" : os.base(aba.caminho)
	if aba.eh_guia_atalhos {
		nome = NOME_GUIA_ATALHOS
	}
	if eh_diretorio(aba) {
		nome = juntar_em(espaco, os.base(aba.diretorio), "/")
	}
	if eh_lista_locais(aba) {
		nome = NOME_LISTA_LOCAIS
	}
	marca := editor.modificado(&aba.documento) ? " ●" : ""
	return juntar_em(espaco, nome, marca)
}
