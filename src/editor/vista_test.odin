package editor

import "core:math"
import "core:math/rand"
import "core:testing"

// Com 10 colunas: "um dois |tres |quatro", "cinco".
TEXTO_DOBRADO :: "um dois tres quatro\ncinco"

@(test)
testar_setas_em_linha_dobrada :: proc(t: ^testing.T) {
	documento, _ := criar_documento(transmute([]u8)string(TEXTO_DOBRADO))
	defer destruir_documento(&documento)
	vista := Vista{documento = &documento, colunas = 10, fileiras = 3}

	colocar_cursor(&documento, 5)
	// Na fileira "tres ", a coluna 5 já é o começo da de baixo: o cursor para antes do espaço.
	for esperada in ([?]int{12, 18, 25}) {
		mover_cursor(vista, .Baixo)
		testing.expect_value(t, documento.cursor.posicao, esperada)
	}
	for esperada in ([?]int{18, 12, 5, 0}) {
		mover_cursor(vista, .Cima)
		testing.expect_value(t, documento.cursor.posicao, esperada)
	}

	// Três fileiras abaixo da primeira, ainda na coluna 5.
	mover_cursor(vista, .Pagina_Baixo)
	testing.expect_value(t, documento.cursor.posicao, 25)
}

// Início e fim valem para a linha do texto, e não para a fileira.
@(test)
testar_inicio_e_fim_de_linha_dobrada :: proc(t: ^testing.T) {
	documento, _ := criar_documento(transmute([]u8)string(TEXTO_DOBRADO))
	defer destruir_documento(&documento)
	vista := Vista{documento = &documento, colunas = 10, fileiras = 3}

	colocar_cursor(&documento, 10)
	mover_cursor(vista, .Fim_Linha)
	testing.expect_value(t, documento.cursor.posicao, 19)
	mover_cursor(vista, .Inicio_Linha)
	testing.expect_value(t, documento.cursor.posicao, 0)
}

@(test)
testar_origem_que_nao_existe_mais :: proc(t: ^testing.T) {
	documento, _ := criar_documento(transmute([]u8)string(TEXTO_DOBRADO))
	defer destruir_documento(&documento)

	// A janela alargou: a linha 0 tinha 3 fileiras e agora tem uma.
	larga := Vista{documento = &documento, colunas = 80, fileiras = 3}
	testing.expect_value(t, deslocar_vertical(larga, {0, 2.5}, 0), Posicao_Vertical{0, 0})
	// O texto encolheu: a linha 40 sumiu.
	testing.expect_value(t, deslocar_vertical(larga, {40, 1}, 0), Posicao_Vertical{1, 0})
	testing.expect_value(t, deslocar_vertical(larga, {40, 1}, -1), Posicao_Vertical{0, 0})
}

// Comparado com um modelo simples: a lista de todas as fileiras do texto.
@(test)
testar_fuzz_deslocar_vertical :: proc(t: ^testing.T) {
	RODADAS :: 5_000
	pedacos := [?]string{"\n", "\n\n", "\r\n", "curta\n", "palavra ", "outrapalavralonga", "\t"}
	gerador := rand.create(0xA17E5A)
	context.random_generator = rand.default_random_generator(&gerador)

	for _ in 0 ..< RODADAS {
		texto := make([dynamic]u8, context.temp_allocator)
		for _ in 0 ..< rand.int_max(40) {
			append(&texto, rand.choice(pedacos[:]))
		}
		documento, _ := criar_documento(texto[:], context.temp_allocator)
		vista := Vista{documento = &documento, colunas = 1 + rand.int_max(20), fileiras = 1}
		todas := make([dynamic]Posicao_Vertical, context.temp_allocator)
		for linha in 0 ..< total_linhas(&documento.indice) {
			for fileira in 0 ..< int(fileiras_da_linha(vista, linha)) {
				append(&todas, Posicao_Vertical{linha, f32(fileira)})
			}
		}

		// Frações de 1/4 são exatas em f32: dá para comparar sem tolerância.
		partida := f32(rand.int_max(4 * len(todas) - 3)) / 4
		distancia := f32(rand.int_max(400) - 200) / 4
		chegada := clamp(partida + distancia, 0, f32(len(todas) - 1))
		obtida := deslocar_vertical(vista, no_modelo(todas[:], partida), distancia)
		testing.expect_value(t, obtida, no_modelo(todas[:], chegada))
		free_all(context.temp_allocator)
	}
}

@(private = "file")
no_modelo :: proc(todas: []Posicao_Vertical, distancia: f32) -> Posicao_Vertical {
	inteira := math.floor(distancia)
	posicao := todas[int(inteira)]
	posicao.fileiras += distancia - inteira
	return posicao
}
