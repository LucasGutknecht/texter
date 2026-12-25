package editor

import "core:strings"
import "core:testing"

ALCANCE_TESTE :: 100

// Nos textos, "|" marca o cursor e não faz parte do documento.
@(test)
testar_par_encostado_no_cursor :: proc(t: ^testing.T) {
	conferir_par(t, "f|(a, b)", {1, 6})
	conferir_par(t, "f(a, b)|", {6, 1})
	conferir_par(t, "f(|a, b)", {1, 6})
	conferir_par(t, "f(a, b|)", {6, 1})
	conferir_par(t, "a[b|[c]]", {3, 5})
	conferir_par(t, "a[b[c]]|", {6, 1})
	conferir_par(t, "f(a[b]|)", {6, 1}) // o ")" da direita vem antes do "]" da esquerda
}

@(test)
testar_par_atravessa_linhas :: proc(t: ^testing.T) {
	conferir_par(t, "p :: proc() |{\n\tif a {\n\t}\n}\n", {12, 25})
	conferir_par(t, "p :: proc() {\n\tif a {\n\t}\n}|\n", {25, 12})
}

@(test)
testar_par_ignora_literal_e_comentario :: proc(t: ^testing.T) {
	conferir_par(t, `f|(")", ')') // )`, {1, 10})
	conferir_par(t, "f|(/* )\n) */ a)", {1, 13})
	conferir_par(t, "f(`(\n(`, a)|", {10, 1})
	conferir_sem_par(t, `f("|(a)")`)
	conferir_sem_par(t, "// |(a)")
}

@(test)
testar_sem_par :: proc(t: ^testing.T) {
	conferir_sem_par(t, "|")
	conferir_sem_par(t, "a| + b")
	conferir_sem_par(t, "f|(a")
	conferir_sem_par(t, "a)|")
	conferir_sem_par(t, "f|(a]")
}

@(test)
testar_par_sem_linguagem :: proc(t: ^testing.T) {
	documento := documento_com_cursor(`texto |("a)`, nil)
	defer destruir_documento(&documento)
	par, achou := par_no_cursor(&documento, ALCANCE_TESTE)
	testing.expect(t, achou)
	testing.expect_value(t, par, [2]int{6, 9})
}

@(test)
testar_par_alem_do_alcance :: proc(t: ^testing.T) {
	documento := documento_com_cursor("|{\n\n\n}", linguagem_da_extensao("odin"))
	defer destruir_documento(&documento)
	_, achou := par_no_cursor(&documento, 2)
	testing.expect(t, !achou)
	_, achou = par_no_cursor(&documento, 3)
	testing.expect(t, achou)
}

// Digitar deixa a lacuna no meio da linha; o par tem de valer dos dois lados dela.
@(test)
testar_par_depois_de_editar :: proc(t: ^testing.T) {
	documento := documento_com_cursor("f(a|\n)", linguagem_da_extensao("odin"))
	defer destruir_documento(&documento)
	substituir_intervalo(&documento, 3, 3, transmute([]u8)string("[0]"))
	calcular_estados(&documento, total_linhas(&documento.indice) - 1, ALCANCE_TESTE)
	colocar_cursor(&documento, 1)
	par, achou := par_no_cursor(&documento, ALCANCE_TESTE)
	testing.expect(t, achou)
	testing.expect_value(t, par, [2]int{1, 7})
}

conferir_par :: proc(t: ^testing.T, marcado: string, esperado: [2]int, local := #caller_location) {
	documento := documento_com_cursor(marcado, linguagem_da_extensao("odin"))
	defer destruir_documento(&documento)
	par, achou := par_no_cursor(&documento, ALCANCE_TESTE)
	testing.expect(t, achou, marcado, loc = local)
	testing.expect_value(t, par, esperado, loc = local)
}

conferir_sem_par :: proc(t: ^testing.T, marcado: string, local := #caller_location) {
	documento := documento_com_cursor(marcado, linguagem_da_extensao("odin"))
	defer destruir_documento(&documento)
	_, achou := par_no_cursor(&documento, ALCANCE_TESTE)
	testing.expect(t, !achou, marcado, loc = local)
}

documento_com_cursor :: proc(marcado: string, linguagem: ^Linguagem) -> Documento {
	cursor := strings.index_byte(marcado, '|')
	texto := strings.concatenate({marcado[:cursor], marcado[cursor + 1:]}, context.temp_allocator)
	documento, _ := criar_documento(transmute([]u8)texto)
	definir_linguagem(&documento, linguagem)
	calcular_estados(&documento, total_linhas(&documento.indice) - 1, ALCANCE_TESTE)
	colocar_cursor(&documento, cursor)
	return documento
}
