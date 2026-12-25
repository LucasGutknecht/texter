package arquivos

import "core:os"
import "core:testing"

@(test)
testar_preferencias_ida_e_volta :: proc(t: ^testing.T) {
	pasta := criar_pasta_teste(t)
	defer os.remove_all(pasta)
	// A pasta "nova" ainda não existe: gravar precisa criá-la.
	caminho, _ := os.join_path({pasta, "nova", NOME_PREFERENCIAS}, context.temp_allocator)

	preferencias, erro := ler_preferencias(caminho)
	testing.expect_value(t, erro, nil)
	testing.expect_value(t, preferencias, PREFERENCIAS_PADRAO)

	for ligado in ([2]bool{false, true}) {
		testing.expect_value(t, gravar_preferencias(caminho, {completar_automatico = ligado}), nil)
		preferencias, erro = ler_preferencias(caminho)
		testing.expect_value(t, erro, nil)
		testing.expect_value(t, preferencias.completar_automatico, ligado)
	}
}

@(test)
testar_interpretar_preferencias :: proc(t: ^testing.T) {
	testing.expect_value(t, interpretar_preferencias(""), PREFERENCIAS_PADRAO)
	testing.expect_value(t, interpretar_preferencias("completar_automatico=talvez\n"), PREFERENCIAS_PADRAO)
	testing.expect_value(t, interpretar_preferencias("outra=1\r\n completar_automatico = nao \r\n").completar_automatico, false)
}
