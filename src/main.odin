package main

import "core:os"

import "interface"

main :: proc() {
	argumentos := os.args
	if len(argumentos) > 0 {
		argumentos = argumentos[1:]
	}
	os.exit(interface.executar(argumentos))
}
