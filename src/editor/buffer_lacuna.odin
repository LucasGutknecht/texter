package editor

import "base:runtime"

// Buffer de lacuna: os bytes do texto ficam em `dados`, com um trecho livre
// (a lacuna) em [inicio_lacuna, fim_lacuna). Edições perto da lacuna custam
// O(tamanho da edição); mover a lacuna custa O(distância).
Buffer_Lacuna :: struct {
	dados:         []u8,
	inicio_lacuna: int,
	fim_lacuna:    int,
	alocador:      runtime.Allocator,
}

LACUNA_MINIMA :: 4096

// Folga inicial da lacuna para um texto desse tamanho.
folga_lacuna :: proc(tamanho: int) -> int {
	return max(LACUNA_MINIMA, tamanho / 8)
}

criar_buffer :: proc(conteudo: []u8, alocador := context.allocator) -> (buffer: Buffer_Lacuna, erro: runtime.Allocator_Error) {
	dados := make([]u8, len(conteudo) + folga_lacuna(len(conteudo)), alocador) or_return
	copy(dados, conteudo)
	return adotar_buffer(dados, len(conteudo), alocador), nil
}

// Assume a posse de `dados` (alocado com `alocador`): o texto ocupa
// dados[:tamanho] e o resto vira a lacuna. Evita copiar um arquivo recém-lido.
adotar_buffer :: proc(dados: []u8, tamanho: int, alocador := context.allocator) -> Buffer_Lacuna {
	assert(0 <= tamanho && tamanho <= len(dados))
	return {dados = dados, inicio_lacuna = tamanho, fim_lacuna = len(dados), alocador = alocador}
}

destruir_buffer :: proc(buffer: ^Buffer_Lacuna) {
	delete(buffer.dados, buffer.alocador)
	buffer^ = {}
}

tamanho_buffer :: proc(buffer: ^Buffer_Lacuna) -> int {
	return len(buffer.dados) - (buffer.fim_lacuna - buffer.inicio_lacuna)
}

// As duas partes contíguas do texto, sem cópia: o texto é `antes` seguido de `depois`.
metades :: proc(buffer: ^Buffer_Lacuna) -> (antes, depois: []u8) {
	return buffer.dados[:buffer.inicio_lacuna], buffer.dados[buffer.fim_lacuna:]
}

byte_em :: proc(buffer: ^Buffer_Lacuna, posicao: int) -> u8 {
	if posicao < buffer.inicio_lacuna {
		return buffer.dados[posicao]
	}
	return buffer.dados[posicao + (buffer.fim_lacuna - buffer.inicio_lacuna)]
}

inserir :: proc(buffer: ^Buffer_Lacuna, posicao: int, texto: []u8) -> runtime.Allocator_Error {
	assert(0 <= posicao && posicao <= tamanho_buffer(buffer), "posição de inserção fora do texto")
	if len(texto) == 0 {
		return nil
	}
	garantir_lacuna(buffer, len(texto)) or_return
	mover_lacuna(buffer, posicao)
	copy(buffer.dados[buffer.inicio_lacuna:], texto)
	buffer.inicio_lacuna += len(texto)
	return nil
}

apagar :: proc(buffer: ^Buffer_Lacuna, posicao, quantidade: int) {
	assert(0 <= posicao && quantidade >= 0 && posicao + quantidade <= tamanho_buffer(buffer), "trecho apagado fora do texto")
	mover_lacuna(buffer, posicao)
	buffer.fim_lacuna += quantidade
}

// Copia [inicio, fim) para `destino`, que precisa ter pelo menos fim - inicio bytes.
copiar_intervalo :: proc(buffer: ^Buffer_Lacuna, inicio, fim: int, destino: []u8) {
	assert(0 <= inicio && inicio <= fim && fim <= tamanho_buffer(buffer), "intervalo fora do texto")
	assert(len(destino) >= fim - inicio)
	antes, depois := metades(buffer)
	copiados := 0
	if inicio < len(antes) {
		copiados = copy(destino, antes[inicio:min(fim, len(antes))])
	}
	if fim > len(antes) {
		copy(destino[copiados:], depois[max(inicio, len(antes)) - len(antes):fim - len(antes)])
	}
}

clonar_intervalo :: proc(buffer: ^Buffer_Lacuna, inicio, fim: int, alocador := context.allocator) -> (texto: []u8, erro: runtime.Allocator_Error) {
	texto = make([]u8, fim - inicio, alocador) or_return
	copiar_intervalo(buffer, inicio, fim, texto)
	return
}

@(private)
mover_lacuna :: proc(buffer: ^Buffer_Lacuna, posicao: int) {
	tamanho_lacuna := buffer.fim_lacuna - buffer.inicio_lacuna
	if posicao < buffer.inicio_lacuna {
		copy(buffer.dados[posicao + tamanho_lacuna:], buffer.dados[posicao:buffer.inicio_lacuna])
	} else if posicao > buffer.inicio_lacuna {
		copy(buffer.dados[buffer.inicio_lacuna:], buffer.dados[buffer.fim_lacuna:posicao + tamanho_lacuna])
	}
	buffer.inicio_lacuna = posicao
	buffer.fim_lacuna = posicao + tamanho_lacuna
}

@(private)
garantir_lacuna :: proc(buffer: ^Buffer_Lacuna, necessario: int) -> runtime.Allocator_Error {
	if buffer.fim_lacuna - buffer.inicio_lacuna >= necessario {
		return nil
	}
	tamanho := tamanho_buffer(buffer)
	nova_capacidade := max(len(buffer.dados) * 2, tamanho + necessario + LACUNA_MINIMA)
	novos := make([]u8, nova_capacidade, buffer.alocador) or_return
	sufixo := len(buffer.dados) - buffer.fim_lacuna
	copy(novos, buffer.dados[:buffer.inicio_lacuna])
	copy(novos[nova_capacidade - sufixo:], buffer.dados[buffer.fim_lacuna:])
	delete(buffer.dados, buffer.alocador)
	buffer.dados = novos
	buffer.fim_lacuna = nova_capacidade - sufixo
	return nil
}
