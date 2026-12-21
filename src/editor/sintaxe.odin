package editor

// Tokenizador de linha, configurado por tabela para linguagens da família do C.
// Só o que atravessa linhas vai no estado: profundidade de comentário de bloco
// e string de várias linhas.

Tipo_Token :: enum u8 {
	Texto,
	Palavra_Chave,
	Tipo,
	Texto_Literal,
	Numero,
	Comentario,
	Diretiva,
	Chamada,
}

Token :: struct {
	inicio, fim: int, // bytes da linha
	tipo:        Tipo_Token,
}

Linguagem :: struct {
	nome:                       string,
	extensoes:                  []string,
	comentario_linha:           string,
	comentario_bloco:           [2]string, // vazio se a linguagem não tem
	comentario_aninhado:        bool,
	delimitador_multilinha:     string, // ` no Odin/Go/JS, """ no Python
	aspas:                      string, // delimitadores de string de uma linha
	prefixos_diretiva:          string, // # e @ no Odin, # no C
	palavras_chave:             []string,
	tipos:                      []string,
}

// Estado no início de uma linha: bits baixos = profundidade do comentário de
// bloco; ESTADO_MULTILINHA = dentro de string de várias linhas.
ESTADO_INICIAL :: u32(0)
ESTADO_MULTILINHA :: u32(1 << 31)
MASCARA_PROFUNDIDADE :: u32(0xFFFF)

// `extensao` sem o ponto: "odin", "py".
linguagem_da_extensao :: proc(extensao: string) -> ^Linguagem {
	for &linguagem in LINGUAGENS {
		for candidata in linguagem.extensoes {
			if candidata == extensao {
				return &linguagem
			}
		}
	}
	return nil
}

// Quebra a linha em tokens (só os que têm cor; o resto é Texto) e devolve o
// estado com que a próxima linha começa.
tokenizar_linha :: proc(linguagem: ^Linguagem, texto: []u8, estado_inicial: u32, tokens: ^[dynamic]Token) -> (estado_final: u32) {
	estado := estado_inicial
	i := 0
	for i < len(texto) {
		inicio := i
		switch {
		case estado & ESTADO_MULTILINHA != 0:
			fim, fechou := ate_delimitador(texto, i, linguagem.delimitador_multilinha)
			i = fim
			if fechou {
				estado &~= ESTADO_MULTILINHA
			}
			append(tokens, Token{inicio, i, .Texto_Literal})

		case estado & MASCARA_PROFUNDIDADE != 0:
			i, estado = consumir_comentario_bloco(linguagem, texto, i, estado)
			append(tokens, Token{inicio, i, .Comentario})

		case comeca_com(texto, i, linguagem.comentario_linha):
			i = len(texto)
			append(tokens, Token{inicio, i, .Comentario})

		case comeca_com(texto, i, linguagem.comentario_bloco[0]):
			i, estado = consumir_comentario_bloco(linguagem, texto, i + len(linguagem.comentario_bloco[0]), estado + 1)
			append(tokens, Token{inicio, i, .Comentario})

		case comeca_com(texto, i, linguagem.delimitador_multilinha):
			fim, fechou := ate_delimitador(texto, i + len(linguagem.delimitador_multilinha), linguagem.delimitador_multilinha)
			i = fim
			if !fechou {
				estado |= ESTADO_MULTILINHA
			}
			append(tokens, Token{inicio, i, .Texto_Literal})

		case contem(linguagem.aspas, texto[i]):
			i = fim_string(texto, i)
			append(tokens, Token{inicio, i, .Texto_Literal})

		case eh_digito(texto[i]):
			i = fim_numero(texto, i)
			append(tokens, Token{inicio, i, .Numero})

		case contem(linguagem.prefixos_diretiva, texto[i]):
			i = fim_identificador(texto, i + 1)
			append(tokens, Token{inicio, i, .Diretiva})

		case eh_inicio_identificador(texto[i]):
			i = fim_identificador(texto, i)
			tipo := classificar_identificador(linguagem, string(texto[inicio:i]), texto, i)
			if tipo != .Texto {
				append(tokens, Token{inicio, i, tipo})
			}

		case:
			i += 1
		}
	}
	return estado
}

@(private)
classificar_identificador :: proc(linguagem: ^Linguagem, palavra: string, texto: []u8, fim: int) -> Tipo_Token {
	for chave in linguagem.palavras_chave {
		if chave == palavra do return .Palavra_Chave
	}
	for tipo in linguagem.tipos {
		if tipo == palavra do return .Tipo
	}
	if fim < len(texto) && texto[fim] == '(' {
		return .Chamada
	}
	return .Texto
}

@(private)
consumir_comentario_bloco :: proc(linguagem: ^Linguagem, texto: []u8, inicio: int, estado: u32) -> (fim: int, novo_estado: u32) {
	abre, fecha := linguagem.comentario_bloco[0], linguagem.comentario_bloco[1]
	profundidade := estado & MASCARA_PROFUNDIDADE
	i := inicio
	for i < len(texto) && profundidade > 0 {
		switch {
		case comeca_com(texto, i, fecha):
			profundidade -= 1
			i += len(fecha)
		case linguagem.comentario_aninhado && comeca_com(texto, i, abre):
			profundidade = min(profundidade + 1, MASCARA_PROFUNDIDADE)
			i += len(abre)
		case:
			i += 1
		}
	}
	return i, (estado &~ MASCARA_PROFUNDIDADE) | profundidade
}

@(private)
ate_delimitador :: proc(texto: []u8, inicio: int, delimitador: string) -> (fim: int, fechou: bool) {
	for i := inicio; i < len(texto); i += 1 {
		if comeca_com(texto, i, delimitador) {
			return i + len(delimitador), true
		}
	}
	return len(texto), false
}

// String de uma linha, com escapes; sem a aspa final, vai até o fim da linha.
@(private)
fim_string :: proc(texto: []u8, inicio: int) -> int {
	aspa := texto[inicio]
	for i := inicio + 1; i < len(texto); i += 1 {
		switch texto[i] {
		case '\\':
			i += 1
		case aspa:
			return i + 1
		}
	}
	return len(texto)
}

@(private)
fim_numero :: proc(texto: []u8, inicio: int) -> int {
	i := inicio
	for i < len(texto) && (eh_inicio_identificador(texto[i]) || eh_digito(texto[i]) || texto[i] == '.') {
		if texto[i] == '.' && i + 1 < len(texto) && texto[i + 1] == '.' {
			break // intervalo: 0..<10
		}
		i += 1
	}
	return i
}

@(private)
fim_identificador :: proc(texto: []u8, inicio: int) -> int {
	i := inicio
	for i < len(texto) && (eh_inicio_identificador(texto[i]) || eh_digito(texto[i])) {
		i += 1
	}
	return i
}

@(private)
comeca_com :: proc(texto: []u8, posicao: int, prefixo: string) -> bool {
	return len(prefixo) > 0 && len(texto) - posicao >= len(prefixo) && string(texto[posicao:][:len(prefixo)]) == prefixo
}

@(private)
contem :: proc(conjunto: string, valor: u8) -> bool {
	for candidato in transmute([]u8)conjunto {
		if candidato == valor do return true
	}
	return false
}

@(private)
eh_digito :: proc(valor: u8) -> bool {
	return '0' <= valor && valor <= '9'
}

@(private)
eh_inicio_identificador :: proc(valor: u8) -> bool {
	return ('a' <= valor && valor <= 'z') || ('A' <= valor && valor <= 'Z') || valor == '_' || valor >= 0x80
}

LINGUAGENS := [?]Linguagem{
	{
		nome = "Odin",
		extensoes = {"odin"},
		comentario_linha = "//",
		comentario_bloco = {"/*", "*/"},
		comentario_aninhado = true,
		delimitador_multilinha = "`",
		aspas = "\"'",
		prefixos_diretiva = "#@",
		palavras_chave = {
			"package", "import", "foreign", "proc", "struct", "enum", "union", "bit_set", "bit_field",
			"distinct", "map", "dynamic", "matrix", "if", "else", "when", "for", "in", "not_in",
			"switch", "case", "fallthrough", "break", "continue", "return", "defer", "do", "using",
			"or_else", "or_return", "or_break", "or_continue", "cast", "auto_cast", "transmute",
			"context", "nil", "true", "false", "where", "size_of", "align_of", "offset_of", "type_of",
		},
		tipos = {
			"int", "uint", "i8", "i16", "i32", "i64", "i128", "u8", "u16", "u32", "u64", "u128",
			"uintptr", "f16", "f32", "f64", "bool", "b8", "b16", "b32", "b64", "rune", "string",
			"cstring", "rawptr", "any", "typeid", "byte", "complex64", "complex128",
		},
	},
	{
		nome = "C",
		extensoes = {"c", "h", "cpp", "hpp", "cc", "m"},
		comentario_linha = "//",
		comentario_bloco = {"/*", "*/"},
		aspas = "\"'",
		prefixos_diretiva = "#",
		palavras_chave = {
			"if", "else", "for", "while", "do", "switch", "case", "default", "break", "continue",
			"return", "goto", "struct", "union", "enum", "typedef", "static", "extern", "const",
			"volatile", "inline", "sizeof", "class", "namespace", "template", "public", "private",
			"protected", "virtual", "new", "delete", "true", "false", "nullptr", "NULL",
		},
		tipos = {"void", "char", "short", "int", "long", "float", "double", "signed", "unsigned", "bool", "size_t", "auto"},
	},
	{
		nome = "Go",
		extensoes = {"go"},
		comentario_linha = "//",
		comentario_bloco = {"/*", "*/"},
		delimitador_multilinha = "`",
		aspas = "\"'",
		palavras_chave = {
			"package", "import", "func", "type", "struct", "interface", "map", "chan", "var", "const",
			"if", "else", "for", "range", "switch", "case", "default", "select", "break", "continue",
			"return", "go", "defer", "goto", "fallthrough", "nil", "true", "false",
		},
		tipos = {"int", "int8", "int16", "int32", "int64", "uint", "uint8", "uint16", "uint32", "uint64", "float32", "float64", "string", "bool", "byte", "rune", "error", "any"},
	},
	{
		nome = "JavaScript",
		extensoes = {"js", "mjs", "ts", "tsx", "jsx"},
		comentario_linha = "//",
		comentario_bloco = {"/*", "*/"},
		delimitador_multilinha = "`",
		aspas = "\"'",
		prefixos_diretiva = "@",
		palavras_chave = {
			"function", "return", "if", "else", "for", "while", "do", "switch", "case", "default",
			"break", "continue", "const", "let", "var", "new", "class", "extends", "import", "export",
			"from", "async", "await", "try", "catch", "finally", "throw", "typeof", "instanceof",
			"this", "null", "undefined", "true", "false", "interface", "type", "of", "in",
		},
		tipos = {"string", "number", "boolean", "any", "void", "unknown", "never", "object"},
	},
	{
		nome = "Python",
		extensoes = {"py"},
		comentario_linha = "#",
		delimitador_multilinha = "\"\"\"",
		aspas = "\"'",
		prefixos_diretiva = "@",
		palavras_chave = {
			"def", "class", "return", "if", "elif", "else", "for", "while", "in", "not", "and", "or",
			"is", "import", "from", "as", "with", "try", "except", "finally", "raise", "pass",
			"break", "continue", "lambda", "yield", "async", "await", "None", "True", "False", "self",
		},
		tipos = {"int", "float", "str", "bool", "list", "dict", "set", "tuple", "bytes"},
	},
	{
		nome = "PHP",
		extensoes = {"php"},
		comentario_linha = "//",
		comentario_bloco = {"/*", "*/"},
		aspas = "\"'",
		prefixos_diretiva = "$",
		palavras_chave = {
			"function", "return", "if", "else", "elseif", "for", "foreach", "while", "switch", "case",
			"default", "break", "continue", "class", "new", "public", "private", "protected", "static",
			"use", "namespace", "try", "catch", "throw", "as", "echo", "null", "true", "false", "fn",
			"declare", "final", "readonly", "match",
		},
		tipos = {"int", "float", "string", "bool", "array", "void", "mixed", "self"},
	},
}
