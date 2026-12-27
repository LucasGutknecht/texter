package editor

import "core:strings"

RECUO_MARKDOWN :: " \t>" // o que pode vir antes de uma cerca ou de um item de lista
TAMANHO_MINIMO_CERCA :: 3 // ``` ou ~~~
CERCA_CABECALHO :: "---" // do YAML que pode abrir o arquivo; no resto dele, é só um traço
ALGARISMOS :: "0123456789"

// Só trata a marcação que tem letras ou algarismos: o resto, como "**", "#" e
// "|---|", já não forma palavras.
@(private)
trecho_markdown :: proc(documento: ^Documento, posicao: int) -> Trecho_Formatado {
	if posicao == 0 || byte_em(&documento.buffer, posicao - 1) == '\n' {
		if fim := fim_da_marcacao_inicial(documento, posicao); fim > posicao {
			return {fim, .Separador}
		}
	}
	switch byte_em(&documento.buffer, posicao) {
	case '`':
		// Código no meio da frase: em `<div>`, o div é texto, e não uma tag.
		return {fim_depois_de(documento, "`", posicao + 1, fim_da_linha_em(documento, posicao)), .Texto}
	case '<':
		return trecho_html(documento, posicao)
	}
	return {posicao + 1, .Texto}
}

@(private)
trecho_html :: proc(documento: ^Documento, posicao: int) -> Trecho_Formatado {
	if tem_na_posicao(documento, posicao, "<!--") {
		return {fim_depois_de(documento, "-->", posicao, tamanho_texto(documento)), .Separador}
	}
	if fim, eh_tag := fim_da_tag(documento, posicao); eh_tag {
		return {fim, .Separador}
	}
	return {posicao + 1, .Texto}
}

// Uma tag fecha na mesma linha, sem outro "<" no meio: em "a <b e c < d" não há
// nenhuma. Já <https://...> é um endereço, que aparece no texto.
@(private)
fim_da_tag :: proc(documento: ^Documento, inicio: int) -> (fim: int, eh_tag: bool) {
	nome := inicio + 1
	limite := fim_da_linha_em(documento, inicio)
	if nome == limite || tem_na_posicao(documento, nome, "http") {
		return
	}
	if primeiro := byte_em(&documento.buffer, nome); primeiro != '/' && !eh_letra_ascii(primeiro) {
		return
	}
	for i in nome ..< limite {
		switch byte_em(&documento.buffer, i) {
		case '<': return
		case '>': return i + 1, true
		}
	}
	return
}

// Onde acaba o que não é texto no começo da linha: um bloco inteiro ou o
// marcador de um item de lista.
@(private)
fim_da_marcacao_inicial :: proc(documento: ^Documento, inicio: int) -> int {
	linha := linha_de_posicao(&documento.indice, inicio)
	rascunho := make([dynamic]u8, context.temp_allocator)
	texto := string(texto_linha(documento, linha, &rascunho))
	cerca, resto := separar_cerca(texto)
	if linha == 0 && cerca == CERCA_CABECALHO && resto == "" {
		if fim, fechou := fim_do_bloco(documento, cerca, linha + 1); fechou {
			return fim
		}
	}
	// Com outra crase na linha, é código que abre e fecha nela mesma.
	if cerca != "" && cerca[0] != '-' && !strings.contains(resto, "`") {
		return fim_do_bloco(documento, cerca, linha + 1)
	}
	return inicio + tamanho_do_marcador(texto)
}

// O fim da linha que fecha o bloco; se nenhuma fecha, ele vai até o fim do texto.
@(private)
fim_do_bloco :: proc(documento: ^Documento, cerca: string, primeira_linha: int) -> (fim: int, fechou: bool) #optional_ok {
	rascunho := make([dynamic]u8, context.temp_allocator)
	for linha in primeira_linha ..< total_linhas(&documento.indice) {
		outra, resto := separar_cerca(string(texto_linha(documento, linha, &rascunho)))
		if resto == "" && strings.has_prefix(outra, cerca) {
			return fim_linha(&documento.indice, linha, tamanho_texto(documento)), true
		}
	}
	return tamanho_texto(documento), false
}

// Os caracteres iguais que abrem ou fecham um bloco, e o que vem depois deles.
@(private)
separar_cerca :: proc(linha: string) -> (cerca, resto: string) {
	conteudo := strings.trim_left(linha, RECUO_MARKDOWN)
	if conteudo == "" || !contem("`~-", conteudo[0]) {
		return "", conteudo
	}
	tamanho := len(conteudo) - len(strings.trim_left(conteudo, conteudo[:1]))
	if tamanho < TAMANHO_MINIMO_CERCA {
		return "", conteudo
	}
	return conteudo[:tamanho], strings.trim_space(conteudo[tamanho:])
}

// Em "2. item" e "- [x] item", o número e o x não são palavras.
@(private)
tamanho_do_marcador :: proc(linha: string) -> int {
	conteudo := strings.trim_left(linha, RECUO_MARKDOWN)
	sem_numero := strings.trim_left(conteudo, ALGARISMOS)
	marcadores := len(sem_numero) < len(conteudo) ? ".)" : "-*+"
	if len(sem_numero) < 2 || !contem(marcadores, sem_numero[0]) || sem_numero[1] != ' ' {
		return 0
	}
	item := strings.trim_prefix(strings.trim_prefix(sem_numero[2:], "[x] "), "[X] ")
	return len(linha) - len(item)
}
