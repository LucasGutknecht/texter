package interface

when ODIN_OS == .Darwin {
	import "base:intrinsics"
	import objc "core:sys/darwin/ObjectiveC"
}
import rl "vendor:raylib"

// A tecla de acento (^ ~ ´ ` ¨) espera a próxima letra. O macOS entrega o acento
// pendente à view do GLFW, mas o raylib não o repassa: sem mostrá-lo, a tecla
// parece não funcionar.

TAMANHO_ACENTO :: 32 // em bytes; um método de entrada pode ter mais que um acento pendente
when ODIN_OS == .Darwin {
	NSUTF8StringEncoding :: uint(4)

	Intervalo_Cocoa :: struct {
		posicao, tamanho: uint,
	}

	Inserir_Texto :: proc "c" (view: objc.id, seletor: objc.SEL, texto: objc.id, trecho: Intervalo_Cocoa)

	@(private = "file")
	inserir_texto_do_glfw: Inserir_Texto

	// O GLFW não limpa o acento pendente quando a letra chega. Precisa da janela já aberta.
	corrigir_acento_pendente :: proc() {
		seletor := intrinsics.objc_find_selector("insertText:replacementRange:")
		metodo := objc.class_getInstanceMethod(objc.object_getClass(view_do_glfw()), seletor)
		inserir_texto_do_glfw = auto_cast objc.method_setImplementation(metodo, auto_cast inserir_e_limpar_acento)
	}

	@(private = "file")
	inserir_e_limpar_acento :: proc "c" (view: objc.id, seletor: objc.SEL, texto: objc.id, trecho: Intervalo_Cocoa) {
		inserir_texto_do_glfw(view, seletor, texto, trecho)
		intrinsics.objc_send(nil, view, "unmarkText")
	}

	// Vazio se não há acento pendente ou se ele não cabe em `espaco`.
	acento_pendente :: proc(espaco: []u8) -> string {
		view := view_do_glfw()
		if !intrinsics.objc_send(bool, view, "hasMarkedText") {
			return ""
		}
		campo := objc.class_getInstanceVariable(objc.object_getClass(view), "markedText")
		if campo == nil {
			return ""
		}
		texto := intrinsics.objc_send(objc.id, objc.object_getIvar(view, campo), "string")
		if !intrinsics.objc_send(bool, texto, "getCString:maxLength:encoding:", raw_data(espaco), uint(len(espaco)), NSUTF8StringEncoding) {
			return ""
		}
		return string(cstring(raw_data(espaco)))
	}

	@(private = "file")
	view_do_glfw :: proc() -> objc.id {
		return intrinsics.objc_send(objc.id, objc.id(rl.GetWindowHandle()), "contentView")
	}
} else {
	// O Windows entrega os caracteres compostos pelo GLFW.
	corrigir_acento_pendente :: proc() {}
	acento_pendente :: proc(espaco: []u8) -> string {
		return ""
	}
}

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
