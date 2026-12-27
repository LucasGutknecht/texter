package interface

import "core:testing"
import rl "vendor:raylib"
import "../editor"

// A linha começa na posição 100 do texto e, com 8 colunas, dobra em "um dois " e "tres".
@(test)
testar_trecho_em_linha_dobrada :: proc(t: ^testing.T) {
	Trecho_Esperado :: struct {
		inicio, fim: int,
		toca:        [2]bool,
		x, largura:  [2]f32,
	}
	texto := transmute([]u8)string("um dois tres")
	fonte := Fonte{largura = 10, altura_linha = 20}
	esperados := [?]Trecho_Esperado{
		{103, 110, {true, true}, {30, 0}, {50, 20}},
		{103, 108, {true, false}, {30, 0}, {50, 0}}, // termina na dobra
		{108, 108, {false, true}, {0, 0}, {0, 0}}, // o cursor na dobra
		{112, 112, {false, true}, {0, 40}, {0, 0}}, // o cursor no fim da linha
		{113, 113, {false, false}, {0, 0}, {0, 0}}, // o cursor na linha de baixo
		{90, 100, {false, false}, {0, 0}, {0, 0}}, // a linha de cima
		{90, 120, {true, true}, {0, 0}, {80, 40}},
	}
	for esperado in esperados {
		divisao := editor.dividir_em_fileiras(texto, 8)
		for fileira in editor.proxima_fileira(&divisao) {
			i := fileira.numero
			visivel := Fileira_Visivel{fileira = fileira, inicio_linha = 100, texto = texto, y = f32(i) * 20}
			retangulo, toca := retangulo_do_trecho(&fonte, visivel, esperado.inicio, esperado.fim)
			testing.expect_value(t, toca, esperado.toca[i])
			if toca {
				testing.expect_value(t, retangulo, rl.Rectangle{esperado.x[i], f32(i) * 20, esperado.largura[i], 20})
			}
		}
	}
}

// Só .md e .tex têm contagem, e "salvar como" troca de um tipo para o outro.
@(test)
testar_contagem_na_barra :: proc(t: ^testing.T) {
	app: Aplicacao
	defer destruir_app_de_teste(&app)
	abrir_texto_selecionado(&app, "um dois", 0, 3)
	aba := aba_atual(&app)
	espaco: [64]u8
	for caso in ([?][2]string{{"/a.txt", ""}, {"/a.md", "   2 palavras"}, {"/a.txt", ""}, {"/a.tex", "   2 palavras"}}) {
		definir_caminho(&app, aba, caso[0])
		editor.contar_palavras(&aba.documento, ORCAMENTO_BYTES_CONTAGEM)
		testing.expect_value(t, texto_da_contagem(&aba.documento, espaco[:]), caso[1])
	}
	digitar(&app, nil)
	editor.contar_palavras(&aba.documento, ORCAMENTO_BYTES_CONTAGEM)
	testing.expect_value(t, texto_da_contagem(&aba.documento, espaco[:]), "   1 palavra")
}
