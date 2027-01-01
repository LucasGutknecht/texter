package lsp

import "core:os"
import win32 "core:sys/windows"

@(private)
limitar_heranca_pipes :: proc(pontas: []^os.File) -> bool {
	for arquivo in pontas {
		if !win32.SetHandleInformation(win32.HANDLE(os.fd(arquivo)), win32.HANDLE_FLAG_INHERIT, 0) {
			return false
		}
	}
	return true
}
