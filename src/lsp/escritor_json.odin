package lsp

import "core:strconv"
import "core:strings"
import "core:unicode/utf8"

// Escrita de JSON sem reflexão: as mensagens que o editor manda têm forma
// fixa, e json.marshal traria o pacote reflect para o binário (e um custo de
// reflexão a cada tecla, no didChange).
Escritor_Json :: struct {
	saida:        strings.Builder,
	tem_item:     [PROFUNDIDADE_MAXIMA_JSON]bool, // o nível já tem item: o próximo leva vírgula
	profundidade: int,
	apos_chave:   bool,
}

PROFUNDIDADE_MAXIMA_JSON :: 16

criar_escritor :: proc(capacidade := 256, alocador := context.temp_allocator) -> Escritor_Json {
	return {saida = strings.builder_make(0, capacidade, alocador)}
}

texto_json :: proc(escritor: ^Escritor_Json) -> string {
	assert(escritor.profundidade == 0, "JSON com objeto ou lista sem fechar")
	return strings.to_string(escritor.saida)
}

abrir_objeto :: proc(escritor: ^Escritor_Json) {
	abrir(escritor, '{')
}

fechar_objeto :: proc(escritor: ^Escritor_Json) {
	fechar(escritor, '}')
}

abrir_lista :: proc(escritor: ^Escritor_Json) {
	abrir(escritor, '[')
}

fechar_lista :: proc(escritor: ^Escritor_Json) {
	fechar(escritor, ']')
}

chave :: proc(escritor: ^Escritor_Json, nome: string) {
	separar(escritor)
	escrever_aspas(&escritor.saida, nome)
	strings.write_byte(&escritor.saida, ':')
	escritor.apos_chave = true
}

escrever_texto :: proc(escritor: ^Escritor_Json, texto: string) {
	separar(escritor)
	escrever_aspas(&escritor.saida, texto)
}

escrever_inteiro :: proc(escritor: ^Escritor_Json, valor: int) {
	separar(escritor)
	espaco: [32]u8
	strings.write_string(&escritor.saida, strconv.write_int(espaco[:], i64(valor), 10))
}

escrever_nulo :: proc(escritor: ^Escritor_Json) {
	escrever_bruto(escritor, "null")
}

// JSON já pronto (constante ou vindo de outro escritor).
escrever_bruto :: proc(escritor: ^Escritor_Json, json_pronto: string) {
	separar(escritor)
	strings.write_string(&escritor.saida, json_pronto)
}

campo_texto :: proc(escritor: ^Escritor_Json, nome, valor: string) {
	chave(escritor, nome)
	escrever_texto(escritor, valor)
}

campo_inteiro :: proc(escritor: ^Escritor_Json, nome: string, valor: int) {
	chave(escritor, nome)
	escrever_inteiro(escritor, valor)
}

@(private = "file")
abrir :: proc(escritor: ^Escritor_Json, delimitador: u8) {
	separar(escritor)
	strings.write_byte(&escritor.saida, delimitador)
	escritor.profundidade += 1
	assert(escritor.profundidade < PROFUNDIDADE_MAXIMA_JSON, "JSON aninhado além do previsto")
	escritor.tem_item[escritor.profundidade] = false
}

@(private = "file")
fechar :: proc(escritor: ^Escritor_Json, delimitador: u8) {
	assert(escritor.profundidade > 0 && !escritor.apos_chave, "JSON fechado fora de ordem")
	strings.write_byte(&escritor.saida, delimitador)
	escritor.profundidade -= 1
}

@(private = "file")
separar :: proc(escritor: ^Escritor_Json) {
	if escritor.apos_chave {
		escritor.apos_chave = false
		return
	}
	if escritor.profundidade == 0 {
		return
	}
	if escritor.tem_item[escritor.profundidade] {
		strings.write_byte(&escritor.saida, ',')
	}
	escritor.tem_item[escritor.profundidade] = true
}

// O texto do editor pode ter bytes inválidos (são preservados no arquivo), mas
// JSON exige UTF-8 válido: cada byte inválido sai como U+FFFD, que conta uma
// unidade UTF-16, como o byte inválido conta em coluna_utf16.
@(private = "file")
escrever_aspas :: proc(saida: ^strings.Builder, texto: string) {
	HEXADECIMAL := "0123456789abcdef"
	strings.write_byte(saida, '"')
	inicio_trecho := 0
	for i := 0; i < len(texto); {
		valor := texto[i]
		if valor >= 0x20 && valor < utf8.RUNE_SELF && valor != '"' && valor != '\\' {
			i += 1
			continue
		}
		tamanho := 1
		if valor >= utf8.RUNE_SELF {
			caractere: rune
			caractere, tamanho = utf8.decode_rune_in_string(texto[i:])
			if caractere != utf8.RUNE_ERROR || tamanho > 1 {
				i += tamanho // UTF-8 válido passa direto
				continue
			}
		}
		strings.write_string(saida, texto[inicio_trecho:i])
		switch valor {
		case '"':  strings.write_string(saida, `\"`)
		case '\\': strings.write_string(saida, `\\`)
		case '\n': strings.write_string(saida, `\n`)
		case '\r': strings.write_string(saida, `\r`)
		case '\t': strings.write_string(saida, `\t`)
		case:
			if valor >= utf8.RUNE_SELF {
				strings.write_string(saida, `\ufffd`)
			} else {
				strings.write_string(saida, `\u00`)
				strings.write_byte(saida, HEXADECIMAL[valor >> 4])
				strings.write_byte(saida, HEXADECIMAL[valor & 0xF])
			}
		}
		i += tamanho
		inicio_trecho = i
	}
	strings.write_string(saida, texto[inicio_trecho:])
	strings.write_byte(saida, '"')
}
