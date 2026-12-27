package editor

import "core:unicode"
import "core:unicode/utf8"

// Conta as palavras do que se lê num arquivo Markdown ou LaTeX, sem a marcação.
// Palavra é uma sequência sem espaços com pelo menos uma letra ou algarismo:
// "guarda-chuva" é uma só, e um travessão solto não é nenhuma.

Formato_Texto :: enum u8 {
	Nenhum, // sem contagem
	Markdown,
	Latex,
}

Tipo_Trecho :: enum u8 {
	Texto, // conta como está escrito
	Colado, // não conta nem separa: o acento de \'agua fica dentro da palavra
	Separador, // não conta, e a palavra de antes acaba nele
	Preambulo, // nem ele nem o que veio antes conta
}

// Um pedaço do arquivo, que começa onde o anterior acabou.
Trecho_Formatado :: struct {
	fim:  int,
	tipo: Tipo_Trecho,
}

// Uma edição pode mudar o sentido de tudo o que vem depois (abrir um bloco de
// código, por exemplo): por isso, cada uma faz a contagem recomeçar.
Contagem_Palavras :: struct {
	formato:    Formato_Texto,
	posicao:    int, // até onde o texto já foi lido
	parcial:    int, // palavras até `posicao`
	na_palavra: bool, // a palavra que passa por `posicao` já está em `parcial`
	orcamento:  int, // bytes que ainda podem ser lidos nesta rodada
	total:      Maybe(int), // da última contagem que chegou ao fim
}

// `extensao` sem o ponto: "md", "tex".
formato_da_extensao :: proc(extensao: string) -> Formato_Texto {
	switch extensao {
	case "md":  return .Markdown
	case "tex": return .Latex
	}
	return .Nenhum
}

definir_formato :: proc(documento: ^Documento, formato: Formato_Texto) {
	documento.contagem = {formato = formato}
}

// Continua a contagem, lendo cerca de `orcamento_bytes`. Devolve true quando
// chegou ao fim do texto; false pede outra rodada no próximo quadro.
contar_palavras :: proc(documento: ^Documento, orcamento_bytes: int) -> (completa: bool) {
	contagem := &documento.contagem
	if contagem.formato == .Nenhum {
		return true
	}
	contagem.orcamento = orcamento_bytes
	for contagem.posicao < tamanho_texto(documento) {
		if contagem.orcamento <= 0 {
			return false
		}
		trecho := contagem.formato == .Latex ? trecho_latex(documento, contagem.posicao) : trecho_markdown(documento, contagem.posicao)
		contagem.orcamento -= trecho.fim - contagem.posicao
		somar_trecho(documento, trecho)
	}
	contagem.total = contagem.parcial
	return true
}

@(private)
recomecar_contagem :: proc(contagem: ^Contagem_Palavras) {
	contagem.posicao = 0
	contagem.parcial = 0
	contagem.na_palavra = false
}

@(private)
somar_trecho :: proc(documento: ^Documento, trecho: Trecho_Formatado) {
	contagem := &documento.contagem
	switch trecho.tipo {
	case .Texto:
		for contagem.posicao < trecho.fim {
			somar_caractere(documento)
		}
		return
	case .Colado:
	case .Separador:
		contagem.na_palavra = false
	case .Preambulo:
		contagem.na_palavra = false
		contagem.parcial = 0
	}
	contagem.posicao = trecho.fim
}

@(private)
somar_caractere :: proc(documento: ^Documento) {
	contagem := &documento.contagem
	caractere, largura := rune(byte_em(&documento.buffer, contagem.posicao)), 1
	if caractere >= utf8.RUNE_SELF {
		caractere, largura = caractere_em(documento, contagem.posicao)
	}
	contagem.posicao += largura
	if unicode.is_space(caractere) {
		contagem.na_palavra = false
	} else if !contagem.na_palavra && eh_letra_ou_algarismo(caractere) {
		contagem.na_palavra = true
		contagem.parcial += 1
	}
}

// Fora do ASCII, é símbolo o que está nestas faixas: a pontuação do Latin-1, × e ÷,
// de travessões a setas e desenhos, a pontuação do chinês e do japonês, os
// seletores de variação e os emojis. As tabelas do core:unicode são mais exatas,
// mas somariam 33 KB ao binário.
FAIXAS_DE_SIMBOLOS :: [?][2]rune{
	{0x80, 0xBF}, {0xD7, 0xD7}, {0xF7, 0xF7}, {0x2000, 0x2BFF}, {0x3000, 0x303F}, {0xFE00, 0xFE0F}, {0x1F000, 0x1FBFF},
}

@(private)
eh_letra_ou_algarismo :: proc(caractere: rune) -> bool {
	if caractere < utf8.RUNE_SELF {
		return eh_letra_ascii(u8(caractere)) || eh_digito(u8(caractere))
	}
	for faixa in FAIXAS_DE_SIMBOLOS {
		if faixa[0] <= caractere && caractere <= faixa[1] {
			return false
		}
	}
	return true
}

@(private)
eh_letra_ascii :: proc(valor: u8) -> bool {
	return ('a' <= valor && valor <= 'z') || ('A' <= valor && valor <= 'Z')
}

@(private)
tem_na_posicao :: proc(documento: ^Documento, posicao: int, esperado: string) -> bool {
	if posicao + len(esperado) > tamanho_texto(documento) {
		return false
	}
	for i in 0 ..< len(esperado) {
		if byte_em(&documento.buffer, posicao + i) != esperado[i] {
			return false
		}
	}
	return true
}

// Onde acaba a primeira ocorrência de `fecha` em [inicio, limite); se não há, o
// próprio limite.
@(private)
fim_depois_de :: proc(documento: ^Documento, fecha: string, inicio, limite: int) -> (fim: int, achou: bool) #optional_ok {
	posicao, encontrou := buscar_no_intervalo(documento, {padrao = transmute([]u8)fecha}, inicio, limite)
	return encontrou ? posicao + len(fecha) : limite, encontrou
}

@(private)
fim_da_linha_em :: proc(documento: ^Documento, posicao: int) -> int {
	return fim_linha(&documento.indice, linha_de_posicao(&documento.indice, posicao), tamanho_texto(documento))
}
