package interface

import rl "vendor:raylib"

// A tecla de acento (^ ~ ´ ` ¨) espera a próxima letra. O macOS entrega o acento
// pendente à view do GLFW, mas o raylib não o repassa: sem mostrá-lo, a tecla
// parece não funcionar.

TAMANHO_ACENTO :: 32 // em bytes; um método de entrada pode ter mais que um acento pendente
// O próximo caractere digitado, ou 0 se não há mais.
proximo_caractere :: proc() -> rune {
	return acento_solto_para_ascii(rl.GetCharPressed())
}

// No ABNT2 do macOS, acento e espaço dão os símbolos tipográficos ˆ e ˜, que
// não servem em código nem em caminhos.
@(private)
acento_solto_para_ascii :: proc(caractere: rune) -> rune {
	switch caractere {
	case 'ˆ': return '^'
	case '˜': return '~'
	}
	return caractere
}
