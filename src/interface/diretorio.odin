package interface

import "core:os"
import "core:strings"
import "core:time"
when ODIN_OS != .Windows {
	import "core:sys/posix"
} else {
	import win32 "core:sys/windows"
}

import "../arquivos"
import "../editor"

// Visão de pasta como o dired do Emacs: uma aba somente leitura com a
// listagem no formato do `ls -lh`, e as teclas agem sobre a entrada sob o
// cursor. A linha 0 é o cabeçalho; depois vêm ".", ".." e a listagem.

RECUO_DIRETORIO :: "  "
LINHAS_ANTES_DA_LISTAGEM :: 3 // cabeçalho, "." e ".."

OPCOES_APAGAR := [?]Opcao_Confirmacao{
	{.S, "S apagar para sempre", .Apagar_Entrada},
	{.ESCAPE, "Esc cancelar", .Cancelar},
}

// A pasta numa aba; se uma aba já a mostra, vai para ela e relê. `destacar` é
// o nome em que o cursor fica, se estiver na pasta.
abrir_diretorio :: proc(app: ^Aplicacao, pasta, destacar: string) {
	absoluto, erro := os.get_absolute_path(pasta, context.temp_allocator)
	if erro != nil {
		avisar(app, "não foi possível abrir a pasta ", pasta, ": ", os.error_string(erro))
		return
	}
	for aba, i in app.abas {
		if aba.diretorio == absoluto {
			app.atual = i
			mostrar_diretorio(app, aba, absoluto, destacar)
			return
		}
	}
	aba := aba_vazia_reaproveitavel(app)
	if aba == nil {
		aba = nova_aba(app)
	}
	mostrar_diretorio(app, aba, absoluto, destacar)
}

eh_diretorio :: proc(aba: ^Aba) -> bool {
	return aba.diretorio != ""
}

// A pasta que a aba mostra, ou a do arquivo dela, ou a de trabalho.
pasta_da_aba :: proc(aba: ^Aba) -> string {
	if eh_diretorio(aba) {
		return aba.diretorio
	}
	if aba.caminho != "" {
		return os.dir(aba.caminho)
	}
	pasta, _ := os.get_working_directory(context.temp_allocator)
	return pasta
}

// Relê a pasta da aba e põe o cursor em `destacar` ou, sem ele, na mesma linha.
recarregar_diretorio :: proc(app: ^Aplicacao, aba: ^Aba, destacar := "") {
	if !eh_diretorio(aba) {
		return
	}
	mostrar_diretorio(app, aba, strings.clone(aba.diretorio, context.temp_allocator), destacar)
}

// Teclas do dired. Devolve true se a aba atual é uma pasta: aí nada mais trata
// a digitação.
processar_teclas_diretorio :: proc(app: ^Aplicacao, modificadores: Modificadores) -> bool {
	aba := aba_atual(app)
	if !eh_diretorio(aba) {
		return false
	}
	if modificadores.comando || modificadores.controle {
		descartar_caracteres_digitados()
		return true
	}
	for caractere := proximo_caractere(); caractere != 0; caractere = proximo_caractere() {
		switch caractere {
		case '^': subir_diretorio(app, aba)
		case 'g': recarregar_diretorio(app, aba)
		case '+': abrir_barra(app, .Criar_Pasta)
		case 'N': abrir_barra(app, .Novo_Arquivo)
		case 'R': pedir_operacao(app, aba, .Renomear)
		case 'C': pedir_operacao(app, aba, .Copiar)
		case 'D': pedir_para_apagar(app, aba)
		case '/': abrir_barra(app, .Filtrar_Pasta)
		}
	}
	switch {
	case acionada(.ENTER) || acionada(.KP_ENTER):
		abrir_entrada(app, aba)
	case acionada(.BACKSPACE):
		subir_diretorio(app, aba)
	}
	return true
}

// Conclui a barra num modo de operação de pasta, com o caminho digitado.
executar_operacao_pasta :: proc(app: ^Aplicacao, modo: Modo_Entrada, caminho: string) {
	aba := aba_atual(app)
	switch modo {
	case .Criar_Pasta:
		if erro := os.make_directory(caminho); erro != nil {
			avisar(app, "não foi possível criar a pasta ", caminho, ": ", os.error_string(erro))
			return
		}
		recarregar_diretorio(app, aba, os.base(caminho))
	case .Novo_Arquivo:
		criar_arquivo_vazio(app, aba, caminho)
	case .Renomear, .Copiar:
		mover_ou_copiar(app, aba, modo, caminho)
	case .Nenhum, .Abrir, .Buscar, .Substituir, .Salvar_Como, .Filtrar_Pasta:
	}
}

executar_apagar :: proc(app: ^Aplicacao, aba: ^Aba) {
	alvo := app.caminho_pendente
	if erro := arquivos.apagar_caminho(alvo); erro != nil {
		avisar(app, "não foi possível apagar ", alvo, ": ", os.error_string(erro))
	} else {
		avisar(app, "apagado: ", alvo)
	}
	recarregar_diretorio(app, aba)
}

// Mostra só as entradas cujo nome contém o termo; vazio mostra todas.
filtrar_diretorio :: proc(app: ^Aplicacao, aba: ^Aba, termo: string) {
	if !eh_diretorio(aba) {
		return
	}
	clear(&aba.filtro)
	append(&aba.filtro, termo)
	arquivos.filtrar_por_nome(aba.listagem.entradas, termo, &aba.visiveis)
	if montar_documento(app, aba) {
		colocar_cursor_na_linha(app, aba, LINHAS_ANTES_DA_LISTAGEM)
	}
}

// Ao trocar de pasta o filtro é esquecido; ao reler a mesma, continua valendo.
@(private)
mostrar_diretorio :: proc(app: ^Aplicacao, aba: ^Aba, pasta, destacar: string) {
	listagem, erro := arquivos.listar_pasta(pasta)
	if erro != nil {
		avisar(app, "não foi possível listar ", pasta, ": ", os.error_string(erro))
		return
	}
	linha_anterior := editor.linha_de_posicao(&aba.documento.indice, aba.documento.cursor.posicao)
	mesma_pasta := aba.diretorio == pasta
	arquivos.destruir_listagem(&aba.listagem)
	aba.listagem = listagem
	delete(aba.diretorio)
	aba.diretorio = strings.clone(pasta)
	if !mesma_pasta {
		clear(&aba.filtro)
	}
	arquivos.filtrar_por_nome(aba.listagem.entradas, string(aba.filtro[:]), &aba.visiveis)
	if !montar_documento(app, aba) {
		return
	}

	linha := mesma_pasta ? linha_anterior : LINHAS_ANTES_DA_LISTAGEM
	if indice, achou := indice_do_nome(aba, destacar); achou {
		linha = LINHAS_ANTES_DA_LISTAGEM + indice
	}
	colocar_cursor_na_linha(app, aba, linha)
}

// Troca o documento da aba pela listagem das entradas visíveis.
@(private)
montar_documento :: proc(app: ^Aplicacao, aba: ^Aba) -> bool {
	texto, coluna_nome := montar_listagem(aba)
	documento, erro := editor.criar_documento(texto)
	if erro != nil {
		// O documento antigo fica, mas já não corresponde às entradas: nenhuma
		// operação pode agir sobre elas.
		clear(&aba.visiveis)
		avisar(app, "memória insuficiente para mostrar a pasta")
		return false
	}
	documento.somente_leitura = true
	editor.destruir_documento(&aba.documento)
	aba.documento = documento
	aba.coluna_nome = coluna_nome
	return true
}

// O texto da aba e a coluna, em bytes, em que os nomes começam.
@(private)
montar_listagem :: proc(aba: ^Aba) -> (texto: []u8, coluna_nome: int) {
	pasta := aba.diretorio
	linhas := make([dynamic]arquivos.Linha_Ls, context.temp_allocator)
	nomes := Cache_Nomes{
		usuarios = make([dynamic]Nome_Do_Id, context.temp_allocator),
		grupos = make([dynamic]Nome_Do_Id, context.temp_allocator),
	}
	agora := time.to_unix_seconds(time.now())
	ponto, _ := arquivos.ler_entrada(pasta, ".")
	ponto_ponto, _ := arquivos.ler_entrada(strings.concatenate({pasta, "/.."}, context.temp_allocator), "..")
	append(&linhas, linha_ls(ponto, &nomes, agora), linha_ls(ponto_ponto, &nomes, agora))
	for indice in aba.visiveis {
		append(&linhas, linha_ls(aba.listagem.entradas[indice], &nomes, agora))
	}

	larguras: arquivos.Larguras_Ls
	for linha in linhas {
		arquivos.medir_linha_ls(&larguras, linha)
	}
	construtor := strings.builder_make(context.temp_allocator)
	strings.write_string(&construtor, RECUO_DIRETORIO)
	strings.write_string(&construtor, pasta)
	strings.write_string(&construtor, ":")
	if len(aba.filtro) > 0 {
		strings.write_string(&construtor, "  (filtro: ")
		strings.write_string(&construtor, string(aba.filtro[:]))
		strings.write_string(&construtor, ", ")
		strings.write_int(&construtor, len(aba.visiveis))
		strings.write_string(&construtor, " de ")
		strings.write_int(&construtor, len(aba.listagem.entradas))
		strings.write_string(&construtor, ")")
	}
	for linha in linhas {
		strings.write_byte(&construtor, '\n')
		strings.write_string(&construtor, RECUO_DIRETORIO)
		coluna_nome = len(RECUO_DIRETORIO) + arquivos.escrever_linha_ls(&construtor, linha, larguras)
	}
	return construtor.buf[:], coluna_nome
}

// Nomes de usuário e de grupo já consultados: o getpwuid pode ir ao serviço
// de diretório do sistema, e uma pasta costuma ter um só dono; para tão
// poucos ids, uma lista basta.
@(private)
Cache_Nomes :: struct {
	usuarios, grupos: [dynamic]Nome_Do_Id,
}

@(private)
Nome_Do_Id :: struct {
	id:   u32,
	nome: string,
}

@(private)
linha_ls :: proc(entrada: arquivos.Entrada_Pasta, nomes: ^Cache_Nomes, agora: i64) -> arquivos.Linha_Ls {
	return {
		entrada = entrada,
		dono = nome_do_usuario(nomes, entrada.dono),
		grupo = nome_do_grupo(nomes, entrada.grupo),
		data = data_local(entrada.modificado_em),
		recente = arquivos.eh_recente(entrada.modificado_em, agora),
	}
}

@(private)
nome_do_usuario :: proc(nomes: ^Cache_Nomes, uid: u32) -> string {
	if nome, achou := procurar_nome(nomes.usuarios[:], uid); achou {
		return nome
	}
	nome := numero_como_texto(uid)
	when ODIN_OS != .Windows {
		if registro := posix.getpwuid(posix.uid_t(uid)); registro != nil {
			nome = strings.clone_from_cstring(registro.pw_name, context.temp_allocator)
		}
	} else {
		nome = "-" // o identificador POSIX não existe no Windows
	}
	append(&nomes.usuarios, Nome_Do_Id{uid, nome})
	return nome
}

@(private)
nome_do_grupo :: proc(nomes: ^Cache_Nomes, gid: u32) -> string {
	if nome, achou := procurar_nome(nomes.grupos[:], gid); achou {
		return nome
	}
	nome := numero_como_texto(gid)
	when ODIN_OS != .Windows {
		if registro := posix.getgrgid(posix.gid_t(gid)); registro != nil {
			nome = strings.clone_from_cstring(registro.gr_name, context.temp_allocator)
		}
	} else {
		nome = "-" // o identificador POSIX não existe no Windows
	}
	append(&nomes.grupos, Nome_Do_Id{gid, nome})
	return nome
}

@(private)
procurar_nome :: proc(conhecidos: []Nome_Do_Id, id: u32) -> (string, bool) {
	for conhecido in conhecidos {
		if conhecido.id == id {
			return conhecido.nome, true
		}
	}
	return "", false
}

// Sem nome no sistema, o ls mostra o número.
@(private)
numero_como_texto :: proc(numero: u32) -> string {
	construtor := strings.builder_make(context.temp_allocator)
	strings.write_uint(&construtor, uint(numero))
	return strings.to_string(construtor)
}

@(private)
data_local :: proc(segundos: i64) -> arquivos.Data_Hora {
	when ODIN_OS == .Windows {
		// FILETIME tem unidades de 100 ns desde 1601, em UTC.
		valor := u64(segundos + 11644473600) * 10000000
		arquivo := win32.FILETIME{u32(valor & 0xffffffff), u32(valor >> 32)}
		utc, local: win32.SYSTEMTIME
		if !win32.FileTimeToSystemTime(&arquivo, &utc) ||
		   !win32.SystemTimeToTzSpecificLocalTime(nil, &utc, &local) {
			return {}
		}
		return {int(local.year), int(local.month), int(local.day), int(local.hour), int(local.minute)}
	} else {
		instante := posix.time_t(segundos)
		partes: posix.tm
		posix.localtime_r(&instante, &partes)
		return {
			ano = int(partes.tm_year) + 1900,
			mes = int(partes.tm_mon) + 1,
			dia = int(partes.tm_mday),
			hora = int(partes.tm_hour),
			minuto = int(partes.tm_min),
		}
	}
}

// A posição do nome entre as entradas visíveis.
@(private)
indice_do_nome :: proc(aba: ^Aba, nome: string) -> (int, bool) {
	if nome == "" {
		return 0, false
	}
	for indice, i in aba.visiveis {
		if aba.listagem.entradas[indice].nome == nome {
			return i, true
		}
	}
	return 0, false
}

// Uma linha para cima ou para baixo, sem sair das entradas.
mover_no_diretorio :: proc(app: ^Aplicacao, aba: ^Aba, passo: int) {
	if !eh_diretorio(aba) {
		return
	}
	linha := editor.linha_de_posicao(&aba.documento.indice, aba.documento.cursor.posicao)
	colocar_cursor_na_linha(app, aba, linha + passo)
}

// Na coluna do nome, como o dired.
@(private)
colocar_cursor_na_linha :: proc(app: ^Aplicacao, aba: ^Aba, linha: int) {
	documento := &aba.documento
	linha_valida := clamp(linha, 1, editor.total_linhas(&documento.indice) - 1)
	inicio := editor.inicio_linha(&documento.indice, linha_valida)
	editor.colocar_cursor(documento, min(inicio + aba.coluna_nome, editor.fim_visivel_linha(documento, linha_valida)))
	if aba == aba_atual(app) {
		revelar_cursor(app)
	}
}

// O nome sob o cursor; ok = false no cabeçalho.
@(private)
entrada_sob_cursor :: proc(aba: ^Aba) -> (nome: string, eh_pasta, ok: bool) {
	return entrada_na_linha(aba, editor.linha_de_posicao(&aba.documento.indice, aba.documento.cursor.posicao))
}

// Cabeçalho apagado e nomes de pasta coloridos, no lugar do realce de sintaxe.
tokens_do_diretorio :: proc(aba: ^Aba, linha: int, texto: []u8, tokens: ^[dynamic]editor.Token) {
	clear(tokens)
	if linha == 0 {
		append(tokens, editor.Token{0, len(texto), .Comentario})
		return
	}
	nome, eh_pasta, ok := entrada_na_linha(aba, linha)
	if ok && eh_pasta && aba.coluna_nome < len(texto) {
		append(tokens, editor.Token{aba.coluna_nome, min(aba.coluna_nome + len(nome), len(texto)), .Chamada})
	}
}

@(private)
entrada_na_linha :: proc(aba: ^Aba, linha: int) -> (nome: string, eh_pasta, ok: bool) {
	switch linha {
	case 0:
		return "", false, false
	case 1:
		return ".", true, true
	case 2:
		return "..", true, true
	}
	indice := linha - LINHAS_ANTES_DA_LISTAGEM
	if indice >= len(aba.visiveis) {
		return "", false, false
	}
	entrada := aba.listagem.entradas[aba.visiveis[indice]]
	return entrada.nome, entrada.eh_pasta, true
}

@(private)
caminho_na_pasta :: proc(aba: ^Aba, nome: string) -> string {
	caminho, _ := os.join_path({aba.diretorio, nome}, context.temp_allocator)
	return caminho
}

@(private)
abrir_entrada :: proc(app: ^Aplicacao, aba: ^Aba) {
	nome, eh_pasta, ok := entrada_sob_cursor(aba)
	switch {
	case !ok:
	case nome == ".":
		recarregar_diretorio(app, aba)
	case nome == "..":
		subir_diretorio(app, aba)
	case eh_pasta:
		mostrar_diretorio(app, aba, caminho_na_pasta(aba, nome), "")
	case:
		abrir_aba(app, caminho_na_pasta(aba, nome))
	}
}

@(private)
subir_diretorio :: proc(app: ^Aplicacao, aba: ^Aba) {
	if aba.diretorio == "/" || os.dir(aba.diretorio) == aba.diretorio {
		return
	}
	atual := strings.clone(aba.diretorio, context.temp_allocator)
	mostrar_diretorio(app, aba, os.dir(atual), os.base(atual))
}

// A entrada sob o cursor, que não pode ser "." nem "..".
@(private)
entrada_para_operar :: proc(app: ^Aplicacao, aba: ^Aba) -> (caminho: string, ok: bool) {
	nome, _, tem := entrada_sob_cursor(aba)
	if !tem || nome == "." || nome == ".." {
		avisar(app, "ponha o cursor sobre um arquivo ou pasta")
		return "", false
	}
	return caminho_na_pasta(aba, nome), true
}

// Renomear e copiar pedem o destino na barra, que começa com o caminho atual.
@(private)
pedir_operacao :: proc(app: ^Aplicacao, aba: ^Aba, modo: Modo_Entrada) {
	origem, ok := entrada_para_operar(app, aba)
	if !ok {
		return
	}
	delete(app.caminho_pendente)
	app.caminho_pendente = strings.clone(origem)
	abrir_barra(app, modo)
}

@(private)
pedir_para_apagar :: proc(app: ^Aplicacao, aba: ^Aba) {
	alvo, ok := entrada_para_operar(app, aba)
	if !ok {
		return
	}
	delete(app.caminho_pendente)
	app.caminho_pendente = strings.clone(alvo)
	tipo := os.is_dir(alvo) ? "apagar a pasta e tudo dentro dela? " : "apagar? "
	pergunta := juntar_em(app.texto_pergunta[:], tipo, os.base(alvo))
	perguntar(app, pergunta, OPCOES_APAGAR[:], aba)
}

@(private)
criar_arquivo_vazio :: proc(app: ^Aplicacao, aba: ^Aba, caminho: string) {
	arquivo, erro := os.open(caminho, {.Write, .Create, .Excl}, arquivos.PERMISSOES_ARQUIVO_NOVO)
	if erro != nil {
		avisar(app, "não foi possível criar ", caminho, ": ", os.error_string(erro))
		return
	}
	os.close(arquivo)
	recarregar_diretorio(app, aba, os.base(caminho))
	abrir_aba(app, caminho)
}

// Nunca sobrescreve: se o destino já existe, avisa e não faz nada.
@(private)
mover_ou_copiar :: proc(app: ^Aplicacao, aba: ^Aba, modo: Modo_Entrada, digitado: string) {
	origem := strings.clone(app.caminho_pendente, context.temp_allocator)
	destino := arquivos.destino_dentro_da_pasta(origem, digitado, context.temp_allocator)
	if arquivos.existe(destino) {
		avisar(app, "já existe: ", destino)
		return
	}
	erro: os.Error
	if modo == .Renomear {
		erro = os.rename(origem, destino)
	} else if os.is_dir(origem) {
		avisar(app, "só arquivos podem ser copiados, não pastas")
		return
	} else {
		erro = os.copy_file(destino, origem)
	}
	if erro != nil {
		avisar(app, modo == .Renomear ? "não foi possível renomear: " : "não foi possível copiar: ", os.error_string(erro))
		return
	}
	if modo == .Renomear {
		acompanhar_renomeado(app, origem, destino)
	}
	destacar := os.dir(destino) == aba.diretorio ? os.base(destino) : ""
	recarregar_diretorio(app, aba, destacar)
}

// Uma aba com o arquivo renomeado passa a gravar no caminho novo.
@(private)
acompanhar_renomeado :: proc(app: ^Aplicacao, origem, destino: string) {
	absoluto, erro := arquivos.caminho_absoluto(destino, context.temp_allocator)
	if erro != nil {
		return
	}
	for outra in app.abas {
		if outra.caminho == origem {
			definir_caminho(app, outra, absoluto)
		}
	}
}
