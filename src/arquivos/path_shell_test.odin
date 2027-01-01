package arquivos

import "core:testing"

@(test)
testar_extrair_path :: proc(t: ^testing.T) {
	caminhos, ok := extrair_path("bem-vindo\n\n" + MARCA_PATH + "/a b:/bin\naté logo\n")
	testing.expect(t, ok)
	testing.expect_value(t, caminhos, "/a b:/bin")

	_, ok = extrair_path("sem marca\n")
	testing.expect(t, !ok)
	_, ok = extrair_path(MARCA_PATH + "\n")
	testing.expect(t, !ok)
}

when ODIN_OS != .Windows {
	@(test)
	testar_executar_shell :: proc(t: ^testing.T) {
		saida, erro := executar_shell({"/bin/sh", "-c", COMANDO_PATH})
		testing.expect_value(t, erro, nil)
		_, ok := extrair_path(saida)
		testing.expect(t, ok)

		_, erro = executar_shell({"/bin/sh", "-c", "exit 1"})
		testing.expect(t, erro != nil)
	}
}
