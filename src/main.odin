package main

import "core:os"

import "interface"

main :: proc() {
	os.exit(interface.executar(os.args[1:]))
}
