package lsp

import "core:strconv"
import "core:strings"

PREFIXO_URI :: "file://"

// Caminho absoluto -> URI file://, com percent-encoding de tudo que não é
// caractere seguro em caminho.
uri_de_caminho :: proc(caminho: string, alocador := context.temp_allocator) -> string {
	caminho := caminho
	hexadecimal := "0123456789ABCDEF"
	construtor := strings.builder_make(alocador)
	strings.write_string(&construtor, PREFIXO_URI)
	drive := false
	when ODIN_OS == .Windows {
		drive = len(caminho) >= 2 && caminho[1] == ':'
		if strings.has_prefix(caminho, `\\`) || strings.has_prefix(caminho, "//") {
			caminho = caminho[2:] // autoridade UNC já sucede file://
		}
		if drive {
			strings.write_byte(&construtor, '/')
		}
	}
	for valor, i in transmute([]u8)caminho {
		valor := valor
		when ODIN_OS == .Windows {
			if valor == '\\' {
				valor = '/'
			}
			if drive && i == 1 {
				strings.write_byte(&construtor, ':')
				continue
			}
		}
		if eh_seguro_em_uri(valor) {
			strings.write_byte(&construtor, valor)
			continue
		}
		strings.write_byte(&construtor, '%')
		strings.write_byte(&construtor, hexadecimal[valor >> 4])
		strings.write_byte(&construtor, hexadecimal[valor & 0xF])
	}
	return strings.to_string(construtor)
}

// URI file:// -> caminho; `ok` é false para outros esquemas ou escapes inválidos.
caminho_de_uri :: proc(uri: string, alocador := context.temp_allocator) -> (caminho: string, ok: bool) {
	if !strings.has_prefix(uri, PREFIXO_URI) {
		return "", false
	}
	codificado := uri[len(PREFIXO_URI):]
	construtor := strings.builder_make(alocador)
	for i := 0; i < len(codificado); i += 1 {
		if codificado[i] != '%' {
			strings.write_byte(&construtor, codificado[i])
			continue
		}
		if i + 2 >= len(codificado) {
			return "", false
		}
		valor, valido := strconv.parse_uint(codificado[i + 1:i + 3], 16)
		if !valido {
			return "", false
		}
		strings.write_byte(&construtor, u8(valor))
		i += 2
	}
	caminho = strings.to_string(construtor)
	when ODIN_OS == .Windows {
		if len(caminho) >= 3 && caminho[0] == '/' && caminho[2] == ':' {
			caminho = caminho[1:]
		} else if len(caminho) > 0 && caminho[0] != '/' {
			caminho = strings.concatenate({"//", caminho}, alocador)
		}
	}
	return caminho, true
}

@(private)
eh_seguro_em_uri :: proc(valor: u8) -> bool {
	switch valor {
	case 'a' ..= 'z', 'A' ..= 'Z', '0' ..= '9', '-', '.', '_', '~', '/':
		return true
	}
	return false
}
