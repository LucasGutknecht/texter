package interface

import win32 "core:sys/windows"
import "../arquivos"

ignorar_sigpipe :: proc() {}

@(private)
data_local :: proc(segundos: i64) -> arquivos.Data_Hora {
	// FILETIME tem unidades de 100 ns desde 1601, em UTC.
	valor := u64(segundos + 11644473600) * 10000000
	arquivo := win32.FILETIME{u32(valor & 0xffffffff), u32(valor >> 32)}
	utc, local: win32.SYSTEMTIME
	if !win32.FileTimeToSystemTime(&arquivo, &utc) ||
	   !win32.SystemTimeToTzSpecificLocalTime(nil, &utc, &local) {
		return {}
	}
	return {int(local.year), int(local.month), int(local.day), int(local.hour), int(local.minute)}
}

@(private)
nome_do_usuario :: proc(nomes: ^Cache_Nomes, uid: u32) -> string {
	if nome, achou := procurar_nome(nomes.usuarios[:], uid); achou {
		return nome
	}
	nome := numero_como_texto(uid)
	nome = "-" // o identificador POSIX não existe no Windows
	append(&nomes.usuarios, Nome_Do_Id{uid, nome})
	return nome
}

@(private)
nome_do_grupo :: proc(nomes: ^Cache_Nomes, gid: u32) -> string {
	if nome, achou := procurar_nome(nomes.grupos[:], gid); achou {
		return nome
	}
	nome := numero_como_texto(gid)
	nome = "-" // o identificador POSIX não existe no Windows
	append(&nomes.grupos, Nome_Do_Id{gid, nome})
	return nome
}

when ODIN_TEST {
	// Nos testes sem janela, não há fila de eventos para acordar.
	acordar_interface :: proc "c" () {}
} else {
	// O GLFW está ligado estaticamente com o raylib, assim como no macOS.
	foreign import glfw_do_raylib "system:Kernel32.lib"

	@(default_calling_convention = "c")
	foreign glfw_do_raylib {
		glfwPostEmptyEvent :: proc() ---
	}

	acordar_interface :: proc "c" () {
		glfwPostEmptyEvent()
	}
}

// O Windows entrega os caracteres compostos pelo GLFW.
corrigir_acento_pendente :: proc() {}
acento_pendente :: proc(espaco: []u8) -> string {
	return ""
}
