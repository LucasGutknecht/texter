package interface

import "base:intrinsics"
import objc "core:sys/darwin/ObjectiveC"
import "core:strings"
import "core:sys/posix"
import rl "vendor:raylib"
import "../arquivos"

ignorar_sigpipe :: proc() {
	posix.signal(.SIGPIPE, auto_cast posix.SIG_IGN)
}

@(private)
data_local :: proc(segundos: i64) -> arquivos.Data_Hora {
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

@(private)
nome_do_usuario :: proc(nomes: ^Cache_Nomes, uid: u32) -> string {
	if nome, achou := procurar_nome(nomes.usuarios[:], uid); achou {
		return nome
	}
	nome := numero_como_texto(uid)
	if registro := posix.getpwuid(posix.uid_t(uid)); registro != nil {
		nome = strings.clone_from_cstring(registro.pw_name, context.temp_allocator)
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
	if registro := posix.getgrgid(posix.gid_t(gid)); registro != nil {
		nome = strings.clone_from_cstring(registro.gr_name, context.temp_allocator)
	}
	append(&nomes.grupos, Nome_Do_Id{gid, nome})
	return nome
}

foreign import glfw_do_raylib "system:Cocoa.framework"

@(default_calling_convention = "c")
foreign glfw_do_raylib {
	glfwPostEmptyEvent :: proc() ---
}

// Chamado pela thread de leitura do LSP: tira a interface da espera por eventos.
acordar_interface :: proc "c" () {
	glfwPostEmptyEvent()
}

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
