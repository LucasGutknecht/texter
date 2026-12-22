package arquivos

import "core:strconv"
import "core:strings"
import "core:unicode/utf8"

// Uma linha no formato do `ls -lh`, já com os nomes de dono e grupo e a data
// local resolvidos por quem chama.
Linha_Ls :: struct {
	entrada:     Entrada_Pasta,
	dono, grupo: string,
	data:        Data_Hora,
	recente:     bool, // dos últimos 6 meses: mostra a hora em vez do ano
}

Data_Hora :: struct {
	ano, mes, dia, hora, minuto: int, // mes de 1 a 12
}

// Largura de cada coluna alinhada, a maior entre as linhas da listagem.
Larguras_Ls :: struct {
	links, dono, grupo, tamanho: int,
}

LARGURA_MINIMA_TAMANHO :: 5 // como o ls -h, que reserva espaço para "1023K"
SEIS_MESES_EM_SEGUNDOS :: 182 * 24 * 60 * 60
UNIDADES_TAMANHO := "KMGTP"
MESES := [12]string{"Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"}

eh_recente :: proc(modificado_em, agora: i64) -> bool {
	return modificado_em <= agora && agora - modificado_em < SEIS_MESES_EM_SEGUNDOS
}

medir_linha_ls :: proc(larguras: ^Larguras_Ls, linha: Linha_Ls) {
	espaco: [32]u8
	larguras.links = max(larguras.links, len(strconv.write_uint(espaco[:], linha.entrada.links, 10)))
	larguras.dono = max(larguras.dono, utf8.rune_count_in_string(linha.dono))
	larguras.grupo = max(larguras.grupo, utf8.rune_count_in_string(linha.grupo))
	larguras.tamanho = max(larguras.tamanho, len(formatar_tamanho(linha.entrada.tamanho, espaco[:])))
}

// Escreve "drwxr-xr-x  11 dono  grupo   352B Dec 21 16:36 nome" (sem quebra) e
// devolve onde o nome começa na linha, em bytes.
escrever_linha_ls :: proc(construtor: ^strings.Builder, linha: Linha_Ls, larguras: Larguras_Ls) -> (inicio_nome: int) {
	inicio := strings.builder_len(construtor^)
	espaco: [32]u8
	strings.write_string(construtor, formatar_modo(linha.entrada.modo, espaco[:]))
	strings.write_byte(construtor, ' ')
	alinhar_direita(construtor, strconv.write_uint(espaco[:], linha.entrada.links, 10), larguras.links + 1)
	strings.write_byte(construtor, ' ')
	alinhar_esquerda(construtor, linha.dono, larguras.dono + 2)
	alinhar_esquerda(construtor, linha.grupo, larguras.grupo + 1)
	alinhar_direita(construtor, formatar_tamanho(linha.entrada.tamanho, espaco[:]), max(larguras.tamanho, LARGURA_MINIMA_TAMANHO) + 1)
	strings.write_byte(construtor, ' ')
	escrever_data(construtor, linha.data, linha.recente)
	strings.write_byte(construtor, ' ')
	inicio_nome = strings.builder_len(construtor^) - inicio
	strings.write_string(construtor, linha.entrada.nome)
	if linha.entrada.alvo_link != "" {
		strings.write_string(construtor, " -> ")
		strings.write_string(construtor, linha.entrada.alvo_link)
	}
	return
}

// Tipo e permissões como o ls: "drwxr-xr-x", "-rwsr-xr-x", "lrwxrwxrwx".
formatar_modo :: proc(modo: u32, espaco: []u8) -> string {
	TIPO_MASCARA :: 0o170000
	texto := espaco[:10]
	switch modo & TIPO_MASCARA {
	case 0o040000: texto[0] = 'd'
	case 0o120000: texto[0] = 'l'
	case 0o020000: texto[0] = 'c'
	case 0o060000: texto[0] = 'b'
	case 0o010000: texto[0] = 'p'
	case 0o140000: texto[0] = 's'
	case:          texto[0] = '-'
	}
	LETRAS := "rwxrwxrwx"
	for i in 0 ..< 9 {
		texto[1 + i] = modo & (1 << uint(8 - i)) != 0 ? LETRAS[i] : '-'
	}
	marcar_execucao_especial(texto, 3, modo & 0o4000 != 0, 's')
	marcar_execucao_especial(texto, 6, modo & 0o2000 != 0, 's')
	marcar_execucao_especial(texto, 9, modo & 0o1000 != 0, 't')
	return string(texto)
}

// setuid, setgid e sticky trocam o x: minúscula com execução, maiúscula sem.
@(private)
marcar_execucao_especial :: proc(texto: []u8, posicao: int, ativo: bool, letra: u8) {
	if !ativo {
		return
	}
	texto[posicao] = texto[posicao] == 'x' ? letra : letra - ('a' - 'A')
}

// Como o `ls -h`: "352B", "1.4K", "12M". Abaixo de 10, uma casa decimal.
formatar_tamanho :: proc(tamanho: i64, espaco: []u8) -> string {
	numero_espaco: [32]u8
	numero: string
	sufixo: u8 = 'B'
	valor := f64(tamanho)
	for unidade := 0; valor >= 1024 && unidade < len(UNIDADES_TAMANHO); unidade += 1 {
		valor /= 1024
		sufixo = UNIDADES_TAMANHO[unidade]
	}
	switch {
	case sufixo == 'B':
		numero = strconv.write_int(numero_espaco[:], tamanho, 10)
	case valor >= 9.95:
		numero = strconv.write_int(numero_espaco[:], i64(valor + 0.5), 10)
	case:
		// write_float põe o sinal "+" na frente mesmo em positivos.
		numero = strings.trim_prefix(strconv.write_float(numero_espaco[:], valor, 'f', 1, 64), "+")
	}
	construtor := strings.builder_from_bytes(espaco)
	strings.write_string(&construtor, numero)
	strings.write_byte(&construtor, sufixo)
	return strings.to_string(construtor)
}

// "Dec 21 16:36" nos últimos 6 meses; "Dec 21  2025" antes disso.
@(private)
escrever_data :: proc(construtor: ^strings.Builder, data: Data_Hora, recente: bool) {
	strings.write_string(construtor, MESES[clamp(data.mes, 1, 12) - 1])
	strings.write_byte(construtor, ' ')
	escrever_com_dois_digitos(construtor, data.dia, ' ')
	strings.write_byte(construtor, ' ')
	if recente {
		escrever_com_dois_digitos(construtor, data.hora, '0')
		strings.write_byte(construtor, ':')
		escrever_com_dois_digitos(construtor, data.minuto, '0')
	} else {
		espaco: [24]u8
		alinhar_direita(construtor, strconv.write_int(espaco[:], i64(data.ano), 10), 5)
	}
}

@(private)
escrever_com_dois_digitos :: proc(construtor: ^strings.Builder, numero: int, preenchimento: u8) {
	if numero < 10 {
		strings.write_byte(construtor, preenchimento)
	}
	strings.write_int(construtor, numero)
}

@(private)
alinhar_direita :: proc(construtor: ^strings.Builder, texto: string, largura: int) {
	for _ in utf8.rune_count_in_string(texto) ..< largura {
		strings.write_byte(construtor, ' ')
	}
	strings.write_string(construtor, texto)
}

@(private)
alinhar_esquerda :: proc(construtor: ^strings.Builder, texto: string, largura: int) {
	strings.write_string(construtor, texto)
	for _ in utf8.rune_count_in_string(texto) ..< largura {
		strings.write_byte(construtor, ' ')
	}
}
