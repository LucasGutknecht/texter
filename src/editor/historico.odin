package editor

import "base:runtime"

// Cada operação troca `removido` por `inserido` em `posicao`. Os bytes das duas
// pontas ficam juntos, em sequência, numa única arena (`textos`), para não
// haver uma alocação por tecla digitada.
Operacao :: struct {
	id:               u64,
	posicao:          int,
	inicio_texto:     int, // em textos: removido, seguido de inserido
	tamanho_removido: int,
	tamanho_inserido: int,
	cursor_antes:     Cursor,
	tipo:             Tipo_Operacao,
	inicia_grupo:     bool,
}

Tipo_Operacao :: enum u8 {
	Digitacao, // inserção sem remoção
	Apagamento, // remoção sem inserção
	Substituicao,
}

// operacoes[:aplicadas] estão no texto; o resto pode ser refeito.
// Os ids crescem sempre; `estado_atual` identifica o texto atual e permite
// saber se ele é o mesmo que foi salvo.
Historico :: struct {
	operacoes:    [dynamic]Operacao,
	textos:       [dynamic]u8,
	aplicadas:    int,
	proximo_id:   u64,
	id_base:      u64, // estado anterior à primeira operação guardada
	marca_salva:  u64,
	grupo_aberto: bool,
	limite_bytes: int,
}

LIMITE_PADRAO_HISTORICO :: 64 << 20
TAMANHO_MAXIMO_CARACTERE :: 4 // UTF-8; também cobre o "\r\n"
// Ao passar do limite, descarta grupos antigos até esta fração do limite,
// para a compactação da arena não acontecer a cada tecla.
FRACAO_APOS_DESCARTE :: 0.75

criar_historico :: proc(alocador := context.allocator) -> Historico {
	return {
		operacoes = make([dynamic]Operacao, alocador),
		textos = make([dynamic]u8, alocador),
		proximo_id = 1,
		limite_bytes = LIMITE_PADRAO_HISTORICO,
	}
}

destruir_historico :: proc(historico: ^Historico) {
	delete(historico.operacoes)
	delete(historico.textos)
}

estado_atual :: proc(historico: ^Historico) -> u64 {
	if historico.aplicadas == 0 {
		return historico.id_base
	}
	return historico.operacoes[historico.aplicadas - 1].id
}

// Fecha o grupo também: desfazer a próxima digitação deve voltar exatamente
// ao texto salvo, e não a antes dele.
marcar_salvo :: proc(historico: ^Historico) {
	historico.marca_salva = estado_atual(historico)
	fechar_grupo(historico)
}

esta_salvo :: proc(historico: ^Historico) -> bool {
	return estado_atual(historico) == historico.marca_salva
}

// A próxima operação começa um novo passo de desfazer.
fechar_grupo :: proc(historico: ^Historico) {
	historico.grupo_aberto = false
}

pode_desfazer :: proc(historico: ^Historico) -> bool {
	return historico.aplicadas > 0
}

pode_refazer :: proc(historico: ^Historico) -> bool {
	return historico.aplicadas < len(historico.operacoes)
}

// Registra a troca de [inicio, fim) do buffer por `inserido`. Deve ser chamada
// antes de o buffer mudar, porque copia dele os bytes removidos.
registrar_operacao :: proc(historico: ^Historico, buffer: ^Buffer_Lacuna, inicio, fim: int, inserido: []u8, cursor: Cursor) -> runtime.Allocator_Error {
	descartar_refazer(historico)

	tipo := tipo_da_operacao(fim - inicio, len(inserido))
	operacao := Operacao{
		id               = historico.proximo_id,
		posicao          = inicio,
		inicio_texto     = len(historico.textos),
		tamanho_removido = fim - inicio,
		tamanho_inserido = len(inserido),
		cursor_antes     = cursor,
		tipo             = tipo,
		inicia_grupo     = !continua_grupo(historico, tipo, inicio, fim),
	}

	resize(&historico.textos, len(historico.textos) + operacao.tamanho_removido + operacao.tamanho_inserido) or_return
	copiar_intervalo(buffer, inicio, fim, historico.textos[operacao.inicio_texto:])
	copy(historico.textos[operacao.inicio_texto + operacao.tamanho_removido:], inserido)
	append(&historico.operacoes, operacao) or_return

	historico.proximo_id += 1
	historico.aplicadas = len(historico.operacoes)
	historico.grupo_aberto = tipo != .Substituicao
	limitar_memoria(historico)
	return nil
}

texto_removido :: proc(historico: ^Historico, operacao: Operacao) -> []u8 {
	return historico.textos[operacao.inicio_texto:][:operacao.tamanho_removido]
}

texto_inserido :: proc(historico: ^Historico, operacao: Operacao) -> []u8 {
	return historico.textos[operacao.inicio_texto + operacao.tamanho_removido:][:operacao.tamanho_inserido]
}

// Intervalo [inicio, fim) de operações do grupo a desfazer; vazio se não houver.
grupo_para_desfazer :: proc(historico: ^Historico) -> (inicio, fim: int) {
	fim = historico.aplicadas
	inicio = fim
	for inicio > 0 {
		inicio -= 1
		if historico.operacoes[inicio].inicia_grupo {
			break
		}
	}
	return
}

grupo_para_refazer :: proc(historico: ^Historico) -> (inicio, fim: int) {
	inicio = historico.aplicadas
	fim = inicio
	for fim < len(historico.operacoes) {
		fim += 1
		if fim == len(historico.operacoes) || historico.operacoes[fim].inicia_grupo {
			break
		}
	}
	return
}

// Só um caractere por vez (até TAMANHO_MAXIMO_CARACTERE bytes) conta como
// digitação ou apagamento; colar, apagar seleção etc. viram passos próprios.
@(private)
tipo_da_operacao :: proc(removidos, inseridos: int) -> Tipo_Operacao {
	if removidos == 0 && inseridos <= TAMANHO_MAXIMO_CARACTERE {
		return .Digitacao
	}
	if inseridos == 0 && removidos <= TAMANHO_MAXIMO_CARACTERE {
		return .Apagamento
	}
	return .Substituicao
}

// Digitação continua o grupo se for logo depois da anterior; apagamento, se
// encostar na anterior (Backspace para trás ou Delete para frente).
@(private)
continua_grupo :: proc(historico: ^Historico, tipo: Tipo_Operacao, inicio, fim: int) -> bool {
	if !historico.grupo_aberto || len(historico.operacoes) == 0 {
		return false
	}
	anterior := historico.operacoes[len(historico.operacoes) - 1]
	if anterior.tipo != tipo {
		return false
	}
	switch tipo {
	case .Digitacao:
		return inicio == anterior.posicao + anterior.tamanho_inserido
	case .Apagamento:
		return fim == anterior.posicao || inicio == anterior.posicao
	case .Substituicao:
		return false
	}
	return false
}

@(private)
descartar_refazer :: proc(historico: ^Historico) {
	if historico.aplicadas == len(historico.operacoes) {
		return
	}
	// As operações são gravadas na arena em ordem, então o que vem depois da
	// última operação aplicada pertence só ao refazer.
	fim_textos := 0
	if historico.aplicadas > 0 {
		ultima := historico.operacoes[historico.aplicadas - 1]
		fim_textos = ultima.inicio_texto + ultima.tamanho_removido + ultima.tamanho_inserido
	}
	resize(&historico.operacoes, historico.aplicadas)
	resize(&historico.textos, fim_textos)
	historico.grupo_aberto = false
}

// Descarta os grupos mais antigos até caber no limite; o grupo mais recente
// fica sempre, mesmo que sozinho passe do limite.
@(private)
limitar_memoria :: proc(historico: ^Historico) {
	if len(historico.textos) <= historico.limite_bytes {
		return
	}
	alvo := int(f64(historico.limite_bytes) * FRACAO_APOS_DESCARTE)
	ultimo_grupo, _ := grupo_para_desfazer(historico)

	descartadas := 0
	for descartadas < ultimo_grupo {
		proximo := descartadas + 1
		for proximo < ultimo_grupo && !historico.operacoes[proximo].inicia_grupo {
			proximo += 1
		}
		descartadas = proximo
		if len(historico.textos) - historico.operacoes[descartadas].inicio_texto <= alvo {
			break
		}
	}
	if descartadas == 0 {
		return
	}

	bytes_descartados := historico.operacoes[descartadas].inicio_texto
	historico.id_base = historico.operacoes[descartadas - 1].id
	remove_range(&historico.operacoes, 0, descartadas)
	remove_range(&historico.textos, 0, bytes_descartados)
	for &operacao in historico.operacoes {
		operacao.inicio_texto -= bytes_descartados
	}
	historico.aplicadas -= descartadas
}
