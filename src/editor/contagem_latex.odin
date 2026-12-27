package editor

import "core:strings"

TODOS_OS_ARGUMENTOS :: max(int)

@(private)
trecho_latex :: proc(documento: ^Documento, posicao: int) -> Trecho_Formatado {
	switch byte_em(&documento.buffer, posicao) {
	case '%':
		return {fim_da_linha_em(documento, posicao), .Separador}
	case '$':
		cifrao := tem_na_posicao(documento, posicao, "$$") ? "$$" : "$"
		return {fim_no_paragrafo(documento, cifrao, posicao + len(cifrao)), .Separador}
	case '~', '&':
		return {posicao + 1, .Separador}
	case '\\':
		return trecho_de_comando(documento, posicao + 1)
	}
	return {posicao + 1, .Texto}
}

// `inicio` é a posição depois da barra invertida.
@(private)
trecho_de_comando :: proc(documento: ^Documento, inicio: int) -> Trecho_Formatado {
	fim := inicio
	for fim < tamanho_texto(documento) && eh_letra_ascii(byte_em(&documento.buffer, fim)) {
		fim += 1
	}
	nome := copiar_trecho(documento, inicio, fim)
	if nome == "" {
		return trecho_de_simbolo(documento, inicio)
	}
	if len(nome) == 1 {
		return {fim, .Colado} // acento, como em \c{c}
	}
	if tem_na_posicao(documento, fim, "*") {
		fim += 1
	}
	switch nome {
	case "begin":
		return trecho_de_ambiente(documento, fim)
	case "end":
		ambiente, fim_nome := ler_grupo(documento, fim)
		return {ambiente == "document" ? tamanho_texto(documento) : fim_nome, .Separador}
	case "verb", "lstinline", "url":
		return trecho_de_codigo(documento, fim)
	case "item":
		return {fim, .Separador} // a opção de \item[Termo] é texto
	}
	return {pular_argumentos(documento, fim, argumentos_sem_texto(nome)), .Separador}
}

// Um comando sem letras, como \( e \%. `posicao` é a do símbolo.
@(private)
trecho_de_simbolo :: proc(documento: ^Documento, posicao: int) -> Trecho_Formatado {
	if posicao == tamanho_texto(documento) {
		return {posicao, .Colado}
	}
	switch byte_em(&documento.buffer, posicao) {
	case '(':
		return {fim_no_paragrafo(documento, "\\)", posicao + 1), .Separador}
	case '[':
		return {fim_no_paragrafo(documento, "\\]", posicao + 1), .Separador}
	case '\\':
		return {pular_argumentos(documento, posicao + 1, 0), .Separador} // \\[1cm]
	case ' ', '\t', '\r', '\n':
		return {posicao + 1, .Separador}
	}
	return {posicao + 1, .Colado}
}

// `posicao` é a do nome do ambiente, em \begin{nome}.
@(private)
trecho_de_ambiente :: proc(documento: ^Documento, posicao: int) -> Trecho_Formatado {
	ambiente, fim_nome := ler_grupo(documento, posicao)
	if ambiente == "document" {
		return {fim_nome, .Preambulo}
	}
	if !tem_texto(ambiente) {
		fecha := strings.concatenate({"\\end{", ambiente, "}"}, context.temp_allocator)
		return {fim_depois_de(documento, fecha, fim_nome, tamanho_texto(documento)), .Separador}
	}
	return {pular_argumentos(documento, fim_nome, TODOS_OS_ARGUMENTOS), .Separador}
}

// Não têm texto as fórmulas, o código, os desenhos e a bibliografia, que com o
// BibTeX nem estaria no arquivo.
@(private)
tem_texto :: proc(ambiente: string) -> bool {
	switch strings.trim_suffix(ambiente, "*") { // equation* é como equation
	case "align", "alignat", "displaymath", "eqnarray", "equation", "flalign", "gather", "math", "multline",
	     "comment", "filecontents", "lstlisting", "minted", "verbatim", "Verbatim",
	     "thebibliography", "tikzpicture":
		return false
	}
	return true
}

// Em \verb|código| e \url{endereço}, o caractere depois do nome diz onde o texto
// acaba, e nada dentro dele é comando nem comentário. O nome fica colado à
// primeira palavra e não soma outra.
@(private)
trecho_de_codigo :: proc(documento: ^Documento, posicao: int) -> Trecho_Formatado {
	inicio := pular_argumentos(documento, posicao, 0)
	fim := fim_da_linha_em(documento, inicio)
	if inicio == fim {
		return {inicio, .Separador}
	}
	delimitador := [1]u8{byte_em(&documento.buffer, inicio)}
	fecha := delimitador[0] == '{' ? "}" : string(delimitador[:])
	return {fim_depois_de(documento, fecha, inicio + 1, fim), .Texto}
}

// Quantos dos primeiros argumentos entre chaves não são texto.
@(private)
argumentos_sem_texto :: proc(comando: string) -> int {
	switch comando {
	case "colorbox", "foreignlanguage", "href", "hyperlink", "hypertarget", "parbox", "raisebox",
	     "rotatebox", "scalebox", "textcolor":
		return 1
	case "fcolorbox", "multicolumn", "multirow", "resizebox":
		return 2
	case "addcontentsline", "addtocounter", "addtolength", "bibitem", "bibliography",
	     "bibliographystyle", "cline", "cmidrule", "color", "definecolor", "documentclass", "fontsize",
	     "hspace", "hypersetup", "include", "includegraphics", "index", "input", "label",
	     "lstinputlisting", "lstset", "newcommand", "pagenumbering", "pagestyle", "pdfbookmark",
	     "renewcommand", "rule", "selectlanguage", "setcounter", "setlength", "thispagestyle",
	     "usepackage", "vspace":
		return TODOS_OS_ARGUMENTOS
	case "hyperref":
		return 0 // \hyperref[rótulo]{texto}
	}
	// As famílias de \cite (\citep, \footcite) e de \ref (\eqref, \autoref).
	if strings.contains(comando, "cite") || strings.has_suffix(comando, "ref") {
		return TODOS_OS_ARGUMENTOS
	}
	return 0
}

// Onde acabam os argumentos colados num comando: as opções, entre colchetes, e
// até `grupos` grupos entre chaves.
@(private)
pular_argumentos :: proc(documento: ^Documento, inicio, grupos: int) -> int {
	posicao := inicio
	restantes := grupos
	for {
		fecha := "]"
		if restantes > 0 && tem_na_posicao(documento, posicao, "{") {
			fecha = "}"
			restantes -= 1
		} else if !tem_na_posicao(documento, posicao, "[") {
			return posicao
		}
		fim := fim_no_paragrafo(documento, fecha, posicao + 1)
		if fim == posicao + 1 {
			return posicao // ainda não foi fechado
		}
		posicao = fim
	}
}

// O que está entre as chaves que abrem em `posicao`; vazio se não há.
@(private)
ler_grupo :: proc(documento: ^Documento, posicao: int) -> (conteudo: string, fim: int) {
	inicio := posicao + 1
	if !tem_na_posicao(documento, posicao, "{") {
		return "", posicao
	}
	fim = fim_no_paragrafo(documento, "}", inicio)
	if fim == inicio {
		return "", posicao // ainda não foi fechado
	}
	return copiar_trecho(documento, inicio, fim - 1), fim
}

// Onde acaba o que `fecha` encerra, sem olhar dentro das chaves. Como no LaTeX, não
// passa de uma linha em branco: se nada fecha antes dela, devolve `inicio`, e um
// "$" ainda sem par não esconde o resto do texto.
@(private)
fim_no_paragrafo :: proc(documento: ^Documento, fecha: string, inicio: int) -> int {
	chaves := 0
	for i := inicio; i < tamanho_texto(documento); i += 1 {
		// Mesmo quando nada fecha: com muitas chaves sem par, cada busca lê o
		// parágrafo até o fim, e a rodada não acabaria.
		documento.contagem.orcamento -= 1
		if chaves == 0 && tem_na_posicao(documento, i, fecha) {
			return i + len(fecha)
		}
		switch byte_em(&documento.buffer, i) {
		case '\\':
			i += 1 // "\$" e "\}" não fecham nada
		case '{':
			chaves += 1
		case '}':
			chaves -= 1
		case '\n':
			if linha_em_branco_em(documento, i + 1) {
				return inicio
			}
		}
	}
	return inicio
}

@(private)
linha_em_branco_em :: proc(documento: ^Documento, inicio: int) -> bool {
	linha := linha_de_posicao(&documento.indice, inicio)
	for i in inicio ..< fim_visivel_linha(documento, linha) {
		if !eh_espaco(byte_em(&documento.buffer, i)) {
			return false
		}
	}
	return true
}

@(private)
copiar_trecho :: proc(documento: ^Documento, inicio, fim: int) -> string {
	texto, _ := clonar_intervalo(&documento.buffer, inicio, fim, context.temp_allocator)
	return string(texto)
}
