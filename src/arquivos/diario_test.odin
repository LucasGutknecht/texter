package arquivos

import "core:os"
import "core:testing"
import "core:time"

@(test)
testar_diario_ida_e_volta :: proc(t: ^testing.T) {
	pasta := criar_pasta_teste(t)
	defer os.remove_all(pasta)

	cabecalho := Cabecalho_Diario{"/tmp/x/arquivo.odin", {tamanho = 42, modificado_em = time.unix(1_700_000_000, 123)}}
	diario, erro := criar_diario(pasta, cabecalho, 1)
	testing.expect_value(t, erro, nil)
	anexar_diario(&diario, transmute([]u8)string("registros"))
	caminho := juntar(pasta, os.base(diario.caminho))
	fechar_diario(&diario)

	lido, registros, dados, erro_leitura := ler_diario(caminho)
	defer delete(dados)
	testing.expect_value(t, erro_leitura, nil)
	testing.expect_value(t, lido.caminho_base, cabecalho.caminho_base)
	testing.expect_value(t, lido.info_base.tamanho, 42)
	testing.expect_value(t, lido.info_base.modificado_em, cabecalho.info_base.modificado_em)
	testing.expect_value(t, string(registros), "registros")

	estado, _ := os.stat(caminho, context.temp_allocator)
	when ODIN_OS != .Windows {
		testing.expect_value(t, estado.mode, PERMISSOES_DIARIO)
	} else {
		testing.expect_value(t, estado.type, os.File_Type.Regular)
	}
}

@(test)
testar_sync_do_diario :: proc(t: ^testing.T) {
	pasta := criar_pasta_teste(t)
	defer os.remove_all(pasta)

	diario, _ := criar_diario(pasta, {}, 1)
	anexar_diario(&diario, transmute([]u8)string("registros"))
	testing.expect(t, diario.sem_sync)
	testing.expect_value(t, sincronizar_diario(&diario), nil)
	testing.expect(t, !diario.sem_sync)

	anexar_diario(&diario, transmute([]u8)string("registros"))
	descartar_diario(&diario)
	testing.expect_value(t, sincronizar_diario(&diario), nil)
}

@(test)
testar_orfaos_ignoram_processo_vivo :: proc(t: ^testing.T) {
	pasta := criar_pasta_teste(t)
	defer os.remove_all(pasta)

	diario, _ := criar_diario(pasta, {}, 1) // deste processo: vivo
	defer descartar_diario(&diario)
	// PID 999999 não existe no macOS (o limite é 99998).
	testing.expect_value(t, os.write_entire_file(juntar(pasta, "1-999999-1.diario"), ASSINATURA_DIARIO), nil)

	orfaos, _ := listar_diarios_orfaos(pasta, context.temp_allocator)
	testing.expect_value(t, len(orfaos), 1)
	if len(orfaos) == 1 {
		testing.expect_value(t, os.base(orfaos[0]), "1-999999-1.diario")
	}
}

@(test)
testar_diario_invalido :: proc(t: ^testing.T) {
	pasta := criar_pasta_teste(t)
	defer os.remove_all(pasta)
	caminho := juntar(pasta, "1-999999-1.diario")
	testing.expect_value(t, os.write_entire_file(caminho, "lixo"), nil)

	_, _, _, erro := ler_diario(caminho)
	testing.expect_value(t, erro, Erro(Erro_Arquivo.Diario_Invalido))
}
