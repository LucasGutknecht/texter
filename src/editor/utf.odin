package editor

import "core:unicode/utf8"

// O LSP conta colunas em unidades UTF-16 (a menos que o servidor aceite UTF-8).
// Bytes inválidos contam como um caractere, como o U+FFFD que os substitui.

coluna_utf16 :: proc(texto_linha: []u8, coluna_byte: int) -> int {
	unidades := 0
	for i := 0; i < min(coluna_byte, len(texto_linha)); {
		caractere, tamanho := utf8.decode_rune_in_bytes(texto_linha[i:])
		unidades += caractere > 0xFFFF ? 2 : 1
		i += tamanho
	}
	return unidades
}

coluna_byte_de_utf16 :: proc(texto_linha: []u8, coluna: int) -> int {
	unidades := 0
	i := 0
	for i < len(texto_linha) && unidades < coluna {
		caractere, tamanho := utf8.decode_rune_in_bytes(texto_linha[i:])
		unidades += caractere > 0xFFFF ? 2 : 1
		i += tamanho
	}
	return i
}
