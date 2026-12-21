package editor

import "base:runtime"
import "core:bytes"

// Posição (em bytes) do início de cada linha; inicios[0] é sempre 0.
// u32 basta porque arquivos acima de TAMANHO_MAXIMO_ARQUIVO não são abertos,
// e ocupa metade da memória de int num arquivo com milhões de linhas.
Indice_Linhas :: struct {
	inicios: [dynamic]u32,
}

TAMANHO_MAXIMO_ARQUIVO :: 1 << 30

criar_indice :: proc(buffer: ^Buffer_Lacuna, alocador := context.allocator) -> (indice: Indice_Linhas, erro: runtime.Allocator_Error) {
	indice.inicios = make([dynamic]u32, 0, 1024, alocador) or_return
	append(&indice.inicios, 0) or_return
	antes, depois := metades(buffer)
	acumular_inicios(&indice.inicios, antes, 0) or_return
	acumular_inicios(&indice.inicios, depois, len(antes)) or_return
	return
}

destruir_indice :: proc(indice: ^Indice_Linhas) {
	delete(indice.inicios)
}

total_linhas :: proc(indice: ^Indice_Linhas) -> int {
	return len(indice.inicios)
}

inicio_linha :: proc(indice: ^Indice_Linhas, linha: int) -> int {
	return int(indice.inicios[linha])
}

// Fim da linha, sem o '\n'.
fim_linha :: proc(indice: ^Indice_Linhas, linha: int, tamanho_texto: int) -> int {
	if linha + 1 < len(indice.inicios) {
		return int(indice.inicios[linha + 1]) - 1
	}
	return tamanho_texto
}

linha_de_posicao :: proc(indice: ^Indice_Linhas, posicao: int) -> int {
	baixo, alto := 0, len(indice.inicios)
	for alto - baixo > 1 {
		meio := (baixo + alto) / 2
		if int(indice.inicios[meio]) <= posicao {
			baixo = meio
		} else {
			alto = meio
		}
	}
	return baixo
}

// Atualiza o índice depois que `texto` foi inserido em `posicao`.
indice_apos_insercao :: proc(indice: ^Indice_Linhas, posicao: int, texto: []u8) -> runtime.Allocator_Error {
	linha := linha_de_posicao(indice, posicao)
	deslocar_inicios(indice.inicios[linha + 1:], i64(len(texto)))

	novos := make([dynamic]u32, 0, 0, context.temp_allocator) or_return
	acumular_inicios(&novos, texto, posicao) or_return
	if len(novos) > 0 {
		inject_at(&indice.inicios, linha + 1, ..novos[:]) or_return
	}
	return nil
}

// Atualiza o índice depois que [posicao, posicao + quantidade) foi apagado.
indice_apos_remocao :: proc(indice: ^Indice_Linhas, posicao, quantidade: int) {
	// Uma linha some quando o '\n' que a abre estava no trecho apagado,
	// ou seja, quando posicao < inicio <= posicao + quantidade.
	primeira := linha_de_posicao(indice, posicao) + 1
	ultima := primeira
	for ultima < len(indice.inicios) && int(indice.inicios[ultima]) <= posicao + quantidade {
		ultima += 1
	}
	remove_range(&indice.inicios, primeira, ultima)
	deslocar_inicios(indice.inicios[primeira:], -i64(quantidade))
}

@(private)
acumular_inicios :: proc(inicios: ^[dynamic]u32, texto: []u8, deslocamento: int) -> runtime.Allocator_Error {
	inicio := 0
	for {
		i := bytes.index_byte(texto[inicio:], '\n')
		if i < 0 {
			return nil
		}
		inicio += i + 1
		append(inicios, u32(deslocamento + inicio)) or_return
	}
}

@(private)
deslocar_inicios :: proc(inicios: []u32, delta: i64) {
	delta_u32 := u32(delta & 0xFFFF_FFFF) // soma modular: equivale a subtrair quando delta < 0
	for &inicio in inicios {
		inicio += delta_u32
	}
}
