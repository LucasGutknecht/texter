package lsp

import "core:encoding/json"
import "core:os"
import "core:reflect"
import "core:slice"
import "core:sort"
import "core:strings"
import "core:time"

Estado_Cliente :: enum u8 {
	Iniciando, // initialize enviado, esperando a resposta
	Pronto,
	Morto, // o processo terminou; o editor decide se reinicia
}

Sincronizacao :: enum u8 {
	Nenhuma,
	Completa,
	Incremental,
}

Tipo_Pedido :: enum u8 {
	Inicializar,
	Completar,
	Hover,
	Definicao,
	Encerrar,
}

Pedido :: struct {
	tipo:       Tipo_Pedido,
	enviado_em: time.Tick,
	contexto:   int, // o editor usa para descartar respostas velhas
}

Cliente :: struct {
	servidor:       ^Processo_Servidor,
	comando:        []string,
	pasta_raiz:     string,
	estado:         Estado_Cliente,
	proximo_id:     i64,
	pendentes:      map[i64]Pedido,
	sincronizacao:  Sincronizacao,
	utf16:          bool,
	salvar_com_texto: bool,
	gatilhos:       string, // caracteres que disparam completar
	// Notificações feitas antes da resposta do initialize: o protocolo proíbe
	// enviá-las antes, então esperam aqui.
	adiadas:        [dynamic][]u8,
	reinicios:      int,
	caiu_em:        time.Tick,
	acordar:        proc "c" (),
}

// Fixas: o editor não muda o que oferece. Os servidores usam UTF-8 nas
// posições se aceitarem; senão, o padrão do LSP (UTF-16).
CAPACIDADES_CLIENTE :: `{"general":{"positionEncodings":["utf-8","utf-16"]},` +
	`"textDocument":{"synchronization":{"didSave":true},"publishDiagnostics":{},` +
	`"completion":{"completionItem":{"snippetSupport":false}},` +
	`"hover":{"contentFormat":["plaintext","markdown"]},"definition":{}}}`

TEMPO_LIMITE_PEDIDO :: 5 * time.Second
TEMPO_LIMITE_INICIALIZAR :: 20 * time.Second
ESPERA_RESPOSTA_ENCERRAR :: 300 * time.Millisecond

// Posição como o servidor conta: coluna em UTF-16 ou em bytes, conforme `utf16`.
Posicao :: struct {
	line:      int,
	character: int,
}

Intervalo :: struct {
	start: Posicao,
	end:   Posicao,
}

Diagnostico :: struct {
	intervalo:  Intervalo,
	severidade: int, // 1 erro, 2 aviso, 3 informação, 4 dica
	mensagem:   string,
}

Item_Completar :: struct {
	rotulo:       string,
	texto:        string, // o que inserir
	filtro:       string,
	ordem:        string,
	detalhe:      string,
	tem_edicao:   bool,
	intervalo:    Intervalo, // trecho a substituir, se tem_edicao
}

// Eventos que a interface trata depois de `processar`. As strings vivem no
// alocador temporário do quadro: quem quiser guardá-las precisa copiar.
Evento :: union {
	Evento_Diagnosticos,
	Evento_Completar,
	Evento_Hover,
	Evento_Definicao,
	Evento_Mensagem,
	Evento_Caiu,
}

Evento_Diagnosticos :: struct {
	uri:   string,
	itens: []Diagnostico,
}

Evento_Completar :: struct {
	contexto:   int,
	itens:      []Item_Completar,
	incompleta: bool, // digitar mais exige um novo pedido
}

Evento_Hover :: struct {
	contexto: int,
	texto:    string,
}

Evento_Definicao :: struct {
	contexto: int,
	uri:      string,
	posicao:  Posicao,
	achou:    bool,
}

Evento_Mensagem :: struct {
	texto: string,
}

Evento_Caiu :: struct {
	protocolo_ruim: bool,
}

iniciar_cliente :: proc(comando: []string, pasta_raiz: string, acordar: proc "c" ()) -> (cliente: ^Cliente, erro: os.Error) {
	cliente = new(Cliente)
	cliente.comando = slice.clone(comando)
	for &parte in cliente.comando {
		parte = strings.clone(parte)
	}
	cliente.pasta_raiz = strings.clone(pasta_raiz)
	cliente.acordar = acordar
	cliente.proximo_id = 1
	if erro = conectar(cliente); erro != nil {
		destruir_cliente(cliente)
		return nil, erro
	}
	return cliente, nil
}

// Sobe o processo e manda o initialize; usado também para reiniciar.
conectar :: proc(cliente: ^Cliente) -> os.Error {
	cliente.servidor = iniciar_processo(cliente.comando, cliente.pasta_raiz, cliente.acordar) or_return
	cliente.estado = .Iniciando
	clear(&cliente.pendentes)

	parametros := criar_escritor()
	abrir_objeto(&parametros)
	campo_inteiro(&parametros, "processId", os.get_pid())
	campo_texto(&parametros, "rootUri", uri_de_caminho(cliente.pasta_raiz))
	chave(&parametros, "capabilities")
	escrever_bruto(&parametros, CAPACIDADES_CLIENTE)
	fechar_objeto(&parametros)
	pedir(cliente, "initialize", texto_json(&parametros), .Inicializar, 0)
	return nil
}

destruir_cliente :: proc(cliente: ^Cliente) {
	for parte in cliente.comando {
		delete(parte)
	}
	delete(cliente.comando)
	delete(cliente.pasta_raiz)
	delete(cliente.pendentes)
	for mensagem in cliente.adiadas {
		delete(mensagem)
	}
	delete(cliente.adiadas)
	delete(cliente.gatilhos)
	free(cliente)
}

// Encerramento educado (shutdown + exit); se o servidor não colaborar, é morto.
encerrar_cliente :: proc(cliente: ^Cliente) {
	if cliente.servidor != nil {
		if cliente.estado == .Pronto {
			id := pedir(cliente, "shutdown", "null", .Encerrar, 0)
			esperar_resposta(cliente, id, ESPERA_RESPOSTA_ENCERRAR)
			notificar(cliente, "exit", "null")
		}
		encerrar_processo(cliente.servidor)
		cliente.servidor = nil
	}
	destruir_cliente(cliente)
}

// Depois de uma queda: derruba o que sobrou do processo antigo e sobe outro.
reiniciar_cliente :: proc(cliente: ^Cliente) -> os.Error {
	if cliente.servidor != nil {
		encerrar_processo(cliente.servidor)
		cliente.servidor = nil
	}
	for mensagem in cliente.adiadas {
		delete(mensagem)
	}
	clear(&cliente.adiadas)
	cliente.reinicios += 1
	return conectar(cliente)
}

tem_pedidos_pendentes :: proc(cliente: ^Cliente) -> bool {
	return len(cliente.pendentes) > 0
}

// ---------------------------------------------------------------------------
// Documentos

abrir_documento :: proc(cliente: ^Cliente, uri, linguagem: string, versao: int, texto: string) {
	parametros := criar_escritor(len(texto) + len(uri) + 128)
	abrir_objeto(&parametros)
	chave(&parametros, "textDocument")
	abrir_objeto(&parametros)
	campo_texto(&parametros, "uri", uri)
	campo_texto(&parametros, "languageId", linguagem)
	campo_inteiro(&parametros, "version", versao)
	campo_texto(&parametros, "text", texto)
	fechar_objeto(&parametros)
	fechar_objeto(&parametros)
	notificar(cliente, "textDocument/didOpen", texto_json(&parametros))
}

fechar_documento :: proc(cliente: ^Cliente, uri: string) {
	parametros := criar_escritor()
	abrir_objeto(&parametros)
	escrever_documento(&parametros, uri)
	fechar_objeto(&parametros)
	notificar(cliente, "textDocument/didClose", texto_json(&parametros))
}

// `texto` só vai se o servidor pediu (includeText).
salvar_documento :: proc(cliente: ^Cliente, uri: string, texto: string) {
	parametros := criar_escritor(len(texto) + len(uri) + 64)
	abrir_objeto(&parametros)
	escrever_documento(&parametros, uri)
	if cliente.salvar_com_texto {
		campo_texto(&parametros, "text", texto)
	}
	fechar_objeto(&parametros)
	notificar(cliente, "textDocument/didSave", texto_json(&parametros))
}

Mudanca :: struct {
	intervalo: Intervalo,
	texto:     string,
}

// Envia as mudanças, na ordem em que aconteceram (cada uma relativa ao texto
// depois da anterior, como o LSP pede).
alterar_documento :: proc(cliente: ^Cliente, uri: string, versao: int, mudancas: []Mudanca) {
	parametros := criar_escritor()
	abrir_objeto(&parametros)
	escrever_documento_versionado(&parametros, uri, versao)
	chave(&parametros, "contentChanges")
	abrir_lista(&parametros)
	for mudanca in mudancas {
		abrir_objeto(&parametros)
		chave(&parametros, "range")
		abrir_objeto(&parametros)
		chave(&parametros, "start")
		escrever_posicao(&parametros, mudanca.intervalo.start)
		chave(&parametros, "end")
		escrever_posicao(&parametros, mudanca.intervalo.end)
		fechar_objeto(&parametros)
		campo_texto(&parametros, "text", mudanca.texto)
		fechar_objeto(&parametros)
	}
	fechar_lista(&parametros)
	fechar_objeto(&parametros)
	notificar(cliente, "textDocument/didChange", texto_json(&parametros))
}

substituir_documento :: proc(cliente: ^Cliente, uri: string, versao: int, texto: string) {
	parametros := criar_escritor(len(texto) + len(uri) + 128)
	abrir_objeto(&parametros)
	escrever_documento_versionado(&parametros, uri, versao)
	chave(&parametros, "contentChanges")
	abrir_lista(&parametros)
	abrir_objeto(&parametros)
	campo_texto(&parametros, "text", texto)
	fechar_objeto(&parametros)
	fechar_lista(&parametros)
	fechar_objeto(&parametros)
	notificar(cliente, "textDocument/didChange", texto_json(&parametros))
}

// ---------------------------------------------------------------------------
// Pedidos

pedir_completar :: proc(cliente: ^Cliente, uri: string, posicao: Posicao, contexto: int) {
	pedir(cliente, "textDocument/completion", parametros_posicao(uri, posicao), .Completar, contexto)
}

pedir_hover :: proc(cliente: ^Cliente, uri: string, posicao: Posicao, contexto: int) {
	pedir(cliente, "textDocument/hover", parametros_posicao(uri, posicao), .Hover, contexto)
}

pedir_definicao :: proc(cliente: ^Cliente, uri: string, posicao: Posicao, contexto: int) {
	pedir(cliente, "textDocument/definition", parametros_posicao(uri, posicao), .Definicao, contexto)
}

@(private)
parametros_posicao :: proc(uri: string, posicao: Posicao) -> string {
	parametros := criar_escritor()
	abrir_objeto(&parametros)
	escrever_documento(&parametros, uri)
	chave(&parametros, "position")
	escrever_posicao(&parametros, posicao)
	fechar_objeto(&parametros)
	return texto_json(&parametros)
}

@(private)
escrever_documento :: proc(escritor: ^Escritor_Json, uri: string) {
	chave(escritor, "textDocument")
	abrir_objeto(escritor)
	campo_texto(escritor, "uri", uri)
	fechar_objeto(escritor)
}

@(private)
escrever_documento_versionado :: proc(escritor: ^Escritor_Json, uri: string, versao: int) {
	chave(escritor, "textDocument")
	abrir_objeto(escritor)
	campo_texto(escritor, "uri", uri)
	campo_inteiro(escritor, "version", versao)
	fechar_objeto(escritor)
}

@(private)
escrever_posicao :: proc(escritor: ^Escritor_Json, posicao: Posicao) {
	abrir_objeto(escritor)
	campo_inteiro(escritor, "line", posicao.line)
	campo_inteiro(escritor, "character", posicao.character)
	fechar_objeto(escritor)
}

// ---------------------------------------------------------------------------
// Recebimento

// Trata tudo o que chegou desde o último quadro e devolve os eventos para a interface.
processar :: proc(cliente: ^Cliente, eventos: ^[dynamic]Evento) {
	if cliente.servidor == nil {
		return
	}
	recebidas := make([dynamic][]u8, context.temp_allocator)
	terminou, protocolo_ruim := receber(cliente.servidor, &recebidas)
	for corpo in recebidas {
		tratar_mensagem(cliente, corpo, eventos)
		delete(corpo, alocador_mensagens())
	}
	verificar_prazos(cliente, eventos)
	if terminou && cliente.estado != .Morto {
		cliente.estado = .Morto
		cliente.caiu_em = time.tick_now()
		append(eventos, Evento_Caiu{protocolo_ruim})
	}
}

@(private)
tratar_mensagem :: proc(cliente: ^Cliente, corpo: []u8, eventos: ^[dynamic]Evento) {
	valor, erro := json.parse(corpo, .JSON, true, context.temp_allocator)
	if erro != nil {
		// Descartada: o enquadramento é independente, então as próximas seguem válidas.
		registrar_aviso(cliente, erro, corpo)
		return
	}
	mensagem := valor.(json.Object) or_else nil
	metodo := texto_de(mensagem["method"])
	id, tem_id := mensagem["id"].(json.Integer)

	switch {
	case metodo != "" && tem_id:
		responder_pedido_do_servidor(cliente, id, metodo, mensagem["params"])
	case metodo != "":
		tratar_notificacao(cliente, metodo, mensagem["params"], eventos)
	case tem_id:
		pedido, conhecido := cliente.pendentes[id]
		if !conhecido {
			return // resposta que chegou depois do prazo
		}
		delete_key(&cliente.pendentes, id)
		tratar_resposta(cliente, pedido, mensagem["result"], eventos)
	}
}

// Trecho do corpo que vai para o registro, que basta para reconhecer a mensagem.
TAMANHO_TRECHO_ILEGIVEL :: 200

@(private)
registrar_aviso :: proc(cliente: ^Cliente, erro: json.Error, corpo: []u8) {
	registrador := context.logger
	if registrador.procedure == nil || .Warning < registrador.lowest_level {
		return
	}
	nome_erro, _ := reflect.enum_name_from_value(erro)
	texto := strings.concatenate({
		"lsp ", cliente.comando[0], ": mensagem ilegível descartada (", nome_erro, "): ",
		string(corpo[:min(len(corpo), TAMANHO_TRECHO_ILEGIVEL)]),
	}, context.temp_allocator)
	registrador.procedure(registrador.data, .Warning, texto, registrador.options)
}

@(private)
tratar_notificacao :: proc(cliente: ^Cliente, metodo: string, parametros: json.Value, eventos: ^[dynamic]Evento) {
	objeto := parametros.(json.Object) or_else nil
	switch metodo {
	case "textDocument/publishDiagnostics":
		itens := make([dynamic]Diagnostico, context.temp_allocator)
		for item in lista_de(objeto["diagnostics"]) {
			campos := item.(json.Object) or_else nil
			append(&itens, Diagnostico{
				intervalo  = intervalo_de(campos["range"]),
				severidade = int(inteiro_de(campos["severity"], 1)),
				mensagem   = texto_de(campos["message"]),
			})
		}
		append(eventos, Evento_Diagnosticos{texto_de(objeto["uri"]), itens[:]})
	case "window/showMessage":
		// Só erros e avisos (tipos 1 e 2) aparecem; o resto é ruído.
		if inteiro_de(objeto["type"], 4) <= 2 {
			append(eventos, Evento_Mensagem{texto_de(objeto["message"])})
		}
	}
}

// O servidor pode fazer pedidos ao editor; sem resposta, alguns travam.
@(private)
responder_pedido_do_servidor :: proc(cliente: ^Cliente, id: i64, metodo: string, parametros: json.Value) {
	if metodo == "workspace/configuration" {
		// Uma configuração nula por item pedido: o servidor usa os padrões dele.
		objeto := parametros.(json.Object) or_else nil
		nulos := criar_escritor()
		abrir_lista(&nulos)
		for _ in lista_de(objeto["items"]) {
			escrever_nulo(&nulos)
		}
		fechar_lista(&nulos)
		responder(cliente, id, texto_json(&nulos))
		return
	}
	responder(cliente, id, "null")
}

@(private)
tratar_resposta :: proc(cliente: ^Cliente, pedido: Pedido, resultado: json.Value, eventos: ^[dynamic]Evento) {
	switch pedido.tipo {
	case .Inicializar:
		ler_capacidades(cliente, resultado)
		notificar_agora(cliente, "initialized", "{}")
		for mensagem in cliente.adiadas {
			enviar(cliente.servidor, mensagem)
			delete(mensagem)
		}
		clear(&cliente.adiadas)
		cliente.estado = .Pronto
	case .Completar:
		append(eventos, Evento_Completar{pedido.contexto, itens_completar(resultado), lista_incompleta(resultado)})
	case .Hover:
		append(eventos, Evento_Hover{pedido.contexto, texto_hover(resultado)})
	case .Definicao:
		evento := definicao_de(resultado)
		evento.contexto = pedido.contexto
		append(eventos, evento)
	case .Encerrar:
	}
}

@(private)
ler_capacidades :: proc(cliente: ^Cliente, resultado: json.Value) {
	capacidades := (resultado.(json.Object) or_else nil)["capabilities"].(json.Object) or_else nil
	cliente.utf16 = texto_de(capacidades["positionEncoding"]) != "utf-8"

	switch sincronizacao in capacidades["textDocumentSync"] {
	case json.Integer:
		cliente.sincronizacao = Sincronizacao(clamp(sincronizacao, 0, 2))
	case json.Object:
		cliente.sincronizacao = Sincronizacao(clamp(inteiro_de(sincronizacao["change"], 0), 0, 2))
		#partial switch salvar in sincronizacao["save"] {
		case json.Object:
			cliente.salvar_com_texto = salvar["includeText"].(json.Boolean) or_else false
		}
	case json.Null, json.Float, json.Boolean, json.String, json.Array:
	}

	completar := capacidades["completionProvider"].(json.Object) or_else nil
	gatilhos := strings.builder_make()
	for gatilho in lista_de(completar["triggerCharacters"]) {
		strings.write_string(&gatilhos, texto_de(gatilho))
	}
	delete(cliente.gatilhos)
	cliente.gatilhos = strings.to_string(gatilhos)
}

@(private)
verificar_prazos :: proc(cliente: ^Cliente, eventos: ^[dynamic]Evento) {
	vencidos := make([dynamic]i64, context.temp_allocator)
	for id, pedido in cliente.pendentes {
		limite := pedido.tipo == .Inicializar ? TEMPO_LIMITE_INICIALIZAR : TEMPO_LIMITE_PEDIDO
		if time.tick_since(pedido.enviado_em) > limite {
			append(&vencidos, id)
		}
	}
	for id in vencidos {
		pedido := cliente.pendentes[id]
		delete_key(&cliente.pendentes, id)
		if pedido.tipo == .Inicializar {
			// Sem initialize não há conversa possível: trata como queda.
			cliente.estado = .Morto
			cliente.caiu_em = time.tick_now()
			append(eventos, Evento_Caiu{})
		} else {
			append(eventos, Evento_Mensagem{"o servidor de linguagem não respondeu a tempo"})
		}
	}
}

@(private)
itens_completar :: proc(resultado: json.Value) -> []Item_Completar {
	lista := lista_de(resultado)
	if objeto, eh_objeto := resultado.(json.Object); eh_objeto {
		lista = lista_de(objeto["items"])
	}
	itens := make([]Item_Completar, len(lista), context.temp_allocator)
	for valor, i in lista {
		campos := valor.(json.Object) or_else nil
		item := &itens[i]
		item.rotulo = texto_de(campos["label"])
		item.texto = texto_ou(campos["insertText"], item.rotulo)
		item.filtro = texto_ou(campos["filterText"], item.rotulo)
		item.ordem = texto_ou(campos["sortText"], item.rotulo)
		item.detalhe = texto_de(campos["detail"])
		if edicao, tem := campos["textEdit"].(json.Object); tem {
			item.tem_edicao = true
			item.texto = texto_de(edicao["newText"])
			// InsertReplaceEdit traz "insert" e "replace"; TextEdit traz "range".
			item.intervalo = intervalo_de(edicao["range"] if "range" in edicao else edicao["insert"])
		}
	}
	// heap_sort: o slice.sort_by genérico acrescentaria ~60 KB ao binário.
	sort.heap_sort_proc(itens, comparar_itens)
	return itens
}

@(private)
lista_incompleta :: proc(resultado: json.Value) -> bool {
	objeto := resultado.(json.Object) or_else nil
	return objeto["isIncomplete"].(json.Boolean) or_else false
}

@(private)
comparar_itens :: proc(a, b: Item_Completar) -> int {
	if ordem := strings.compare(a.ordem, b.ordem); ordem != 0 {
		return ordem
	}
	return strings.compare(a.rotulo, b.rotulo)
}

@(private)
texto_hover :: proc(resultado: json.Value) -> string {
	objeto := resultado.(json.Object) or_else nil
	construtor := strings.builder_make(context.temp_allocator)
	acrescentar_conteudo(&construtor, objeto["contents"])
	return strings.trim_space(strings.to_string(construtor))
}

// MarkupContent, MarkedString ou lista de MarkedString. As cercas de código do
// markdown são removidas: o texto é mostrado sem formatação.
@(private)
acrescentar_conteudo :: proc(construtor: ^strings.Builder, conteudo: json.Value) {
	#partial switch valor in conteudo {
	case json.String:
		acrescentar_sem_cercas(construtor, valor)
	case json.Object:
		acrescentar_sem_cercas(construtor, texto_de(valor["value"]))
	case json.Array:
		for item in valor {
			acrescentar_conteudo(construtor, item)
			strings.write_byte(construtor, '\n')
		}
	}
}

@(private)
acrescentar_sem_cercas :: proc(construtor: ^strings.Builder, texto: string) {
	resto := texto
	for linha in strings.split_lines_iterator(&resto) {
		if strings.has_prefix(strings.trim_space(linha), "```") {
			continue
		}
		strings.write_string(construtor, linha)
		strings.write_byte(construtor, '\n')
	}
}

// Location, Location[] ou LocationLink[]; usa o primeiro.
@(private)
definicao_de :: proc(resultado: json.Value) -> Evento_Definicao {
	primeiro := resultado
	if lista, eh_lista := resultado.(json.Array); eh_lista {
		if len(lista) == 0 {
			return {}
		}
		primeiro = lista[0]
	}
	campos, eh_objeto := primeiro.(json.Object)
	if !eh_objeto {
		return {}
	}
	if "targetUri" in campos {
		return {uri = texto_de(campos["targetUri"]), posicao = intervalo_de(campos["targetSelectionRange"]).start, achou = true}
	}
	return {uri = texto_de(campos["uri"]), posicao = intervalo_de(campos["range"]).start, achou = true}
}

// ---------------------------------------------------------------------------
// Envio

// `parametros` e `resultado` abaixo são JSON já escrito.

@(private)
pedir :: proc(cliente: ^Cliente, metodo: string, parametros: string, tipo: Tipo_Pedido, contexto: int) -> i64 {
	id := cliente.proximo_id
	cliente.proximo_id += 1
	cliente.pendentes[id] = {tipo, time.tick_now(), contexto}
	corpo := montar_mensagem(id, metodo, "params", parametros)
	// O initialize é a única mensagem permitida antes da resposta dele.
	if tipo == .Inicializar || cliente.estado == .Pronto {
		enviar(cliente.servidor, corpo)
	} else {
		append(&cliente.adiadas, slice.clone(corpo))
	}
	return id
}

@(private)
notificar :: proc(cliente: ^Cliente, metodo: string, parametros: string) {
	corpo := montar_mensagem(nil, metodo, "params", parametros)
	if cliente.estado == .Pronto {
		enviar(cliente.servidor, corpo)
	} else {
		append(&cliente.adiadas, slice.clone(corpo))
	}
}

// Para o "initialized", que sai antes de o cliente ser marcado como pronto.
@(private)
notificar_agora :: proc(cliente: ^Cliente, metodo: string, parametros: string) {
	enviar(cliente.servidor, montar_mensagem(nil, metodo, "params", parametros))
}

@(private)
responder :: proc(cliente: ^Cliente, id: i64, resultado: string) {
	enviar(cliente.servidor, montar_mensagem(id, "", "result", resultado))
}

// Pedido (id e método), notificação (só método) ou resposta (só id).
@(private)
montar_mensagem :: proc(id: Maybe(i64), metodo: string, nome_conteudo: string, conteudo: string) -> []u8 {
	mensagem := criar_escritor(len(conteudo) + len(metodo) + 64)
	abrir_objeto(&mensagem)
	campo_texto(&mensagem, "jsonrpc", "2.0")
	if valor, tem_id := id.?; tem_id {
		campo_inteiro(&mensagem, "id", int(valor))
	}
	if metodo != "" {
		campo_texto(&mensagem, "method", metodo)
	}
	chave(&mensagem, nome_conteudo)
	escrever_bruto(&mensagem, conteudo)
	fechar_objeto(&mensagem)
	return transmute([]u8)texto_json(&mensagem)
}

@(private)
esperar_resposta :: proc(cliente: ^Cliente, id: i64, limite: time.Duration) {
	inicio := time.tick_now()
	eventos := make([dynamic]Evento, context.temp_allocator)
	for (id in cliente.pendentes) && time.tick_since(inicio) < limite {
		processar(cliente, &eventos)
		time.sleep(5 * time.Millisecond)
	}
}

// ---------------------------------------------------------------------------
// Leitura de valores JSON sem pânico: o que faltar vira o valor vazio.

@(private)
texto_de :: proc(valor: json.Value) -> string {
	return valor.(json.String) or_else ""
}

@(private)
texto_ou :: proc(valor: json.Value, padrao: string) -> string {
	return valor.(json.String) or_else padrao
}

@(private)
inteiro_de :: proc(valor: json.Value, padrao: i64) -> i64 {
	return valor.(json.Integer) or_else padrao
}

@(private)
lista_de :: proc(valor: json.Value) -> json.Array {
	return valor.(json.Array) or_else nil
}

@(private)
posicao_de :: proc(valor: json.Value) -> Posicao {
	campos := valor.(json.Object) or_else nil
	return {int(inteiro_de(campos["line"], 0)), int(inteiro_de(campos["character"], 0))}
}

@(private)
intervalo_de :: proc(valor: json.Value) -> Intervalo {
	campos := valor.(json.Object) or_else nil
	return {posicao_de(campos["start"]), posicao_de(campos["end"])}
}
