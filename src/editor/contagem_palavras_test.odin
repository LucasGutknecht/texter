package editor

import "core:math/rand"
import "core:strings"
import "core:testing"

@(private = "file")
Caso_Contagem :: struct {
	texto:    string,
	palavras: int,
}

@(test)
testar_palavras_markdown :: proc(t: ^testing.T) {
	conferir_casos(t, .Markdown, {
		{"", 0},
		{"um dois\ntrês\t\u00a0quatro", 4},
		{"guarda-chuva d'água 3,14 R$ 10", 5},
		{"antes — depois … 🙂 fim", 3},
		{"## Título\n\n- item\n* outro\n\n***\n", 3},
		{"| a | b |\n|---|:-:|\n| c | d |", 4},
		{"**negrito**, _itálico_ e `código aqui`", 5},
		{"[texto do link](https://exemplo.com/a-b)", 3},

		// O marcador de um item de lista não é palavra.
		{"1. um\n2) dois\n> 10. dez", 3},
		{"- [x] feito\n- [ ] a fazer\n1. [X] também", 4},
		{"3.14 é pi", 3},

		{"<p align=\"center\">Olá<br>mundo</p>", 2},
		{"veja <https://exemplo.com/a>", 2},
		{"use `<div class=\"a\">` aqui", 4},
		{"se x <y e a < b > c", 7},
		{"um <!-- nota\nescondida --> dois", 2},
		{"um <!-- sem fim\ndois", 1},

		{"antes\n```js\nvar a = 1\n```\ndepois", 2},
		{"~~~\n```\nx\n~~~\ndepois", 1},
		{"````\n```\nx\n```\n````\ndepois", 1},
		{"- item\n  ```\n  x y\n  ```\n  mais", 2},
		{"um\n```\nsem fim", 1},
		{"```um``` dois", 2},

		// O cabeçalho YAML só existe no começo do arquivo.
		{"---\ntipo: nota\n---\num dois", 2},
		{"---\num dois", 2},
		{"um\n---\ndois\n---\ntrês", 3},
		{"---\r\ntipo: nota\r\n---\r\num\r\n```\r\na b\r\n```\r\ndois", 2},
	})
}

@(test)
testar_palavras_latex :: proc(t: ^testing.T) {
	conferir_casos(t, .Latex, {
		{"", 0},
		{"\\", 0},
		{"\\section*[curto]{Um título} e texto", 4},
		{"\\textbf{negrito}, \\emph{ênfase} e \\LARGE", 3},
		{"texto\\footnote{Uma nota.} mais", 4},
		{"informa\\c{c}\\~ao \\'agua pa\\-la\\-vra", 3},
		{"Figura~2 a\\\\b", 4},
		{"10\\% de R\\$ 5", 4},
		{"um % dois três\nquatro", 2},

		{"\\documentclass{article}\n\\title{Fora}\n\\begin{document}\num dois\n\\end{document}\nfora", 2},

		{"seja $x + y$ e $$z = 1$$ fim", 3},
		{"um \\(a b\\) dois \\[c\nd\\] três", 3},
		{"$\\text{se $x$} \\$ y$ fim", 1},
		{"\\begin{equation*}\nx = 1\n\\end{equation*}\nfim", 1},
		{"\\begin{align}\n\\begin{aligned}x\\end{aligned}\n\\end{align} fim", 1},
		{"\\begin{lstlisting}[language=C]\nint x; % $\n\\end{lstlisting}\nfim", 1},
		{"um\n\\begin{equation}\nx = 1", 1},

		{"\\begin{tabular}{l|c}\num & dois \\\\[1cm]\ntrês&quatro\n\\end{tabular}", 4},
		{"\\begin{itemize}[a=b]\n\\item um\n\\item[Dois] três\n\\end{itemize}", 3},
		{"segundo \\cite[p.~10]{silva2020}, \\citeonline{a} e \\eqref{b}", 2},
		{"\\includegraphics[width=\n1cm]{a.png}\\label{b}", 0},
		{"\\multicolumn{2}{c}{Total geral}", 2},
		{"\\newcommand{\\R}[1]{\\mathbb{#1}} fim", 1},
		{"\\hyperref[sec:a]{esta seção}", 2},
		{"\\href{http://a.b/c}{o site} e \\url{http://a.b/%20c~d} fim", 5},
		{"use \\verb|$a % b| e \\lstinline[a=b]{int x}", 6},

		// O que não fecha antes de uma linha em branco conta como texto.
		{"custa $ 10\n \t\noutro parágrafo", 4},
		{"\\cite{incompleta\r\n\r\noutro", 2},
	})
}

@(test)
testar_contagem_aos_poucos :: proc(t: ^testing.T) {
	documento, _ := criar_documento(transmute([]u8)string("um dois três quatro cinco"))
	defer destruir_documento(&documento)
	testing.expect(t, contar_palavras(&documento, 1), "sem formato, não há o que contar")
	testing.expect_value(t, documento.contagem.total, nil)

	definir_formato(&documento, .Markdown)
	testing.expect(t, !contar_palavras(&documento, 8))
	testing.expect_value(t, documento.contagem.total, nil)
	for !contar_palavras(&documento, 8) {}
	testing.expect_value(t, documento.contagem.total, 5)

	substituir_intervalo(&documento, 0, 0, transmute([]u8)string("zero "))
	testing.expect(t, !contar_palavras(&documento, 8))
	testing.expect_value(t, documento.contagem.total, 5) // o anterior, até acabar
	for !contar_palavras(&documento, 8) {}
	testing.expect_value(t, documento.contagem.total, 6)
	desfazer(&documento)
	contar_palavras(&documento, max(int) / 2)
	testing.expect_value(t, documento.contagem.total, 5)
}

// Cada \label sem par lê o parágrafo até o fim: se isso não gastasse o orçamento,
// um arquivo malformado de 256 KB travaria a janela por segundos a cada tecla.
@(test)
testar_orcamento_com_chaves_sem_par :: proc(t: ^testing.T) {
	texto := strings.repeat("\\label{", 1_000, context.temp_allocator)
	documento, _ := criar_documento(transmute([]u8)texto)
	defer destruir_documento(&documento)
	definir_formato(&documento, .Latex)
	testing.expect(t, !contar_palavras(&documento, len(texto)), "a busca sem resultado deveria gastar o orçamento")
}

// Contar de pouco em pouco, com a lacuna em qualquer lugar e depois de edições,
// dá o mesmo que contar de uma vez um documento novo.
@(test)
testar_fuzz_contagem :: proc(t: ^testing.T) {
	RODADAS :: 4_000
	PEDACOS_MARKDOWN := [?]string{
		"palavra ", "é", "—", "\xff", " ", "\n", "\n\n", "\r\n", "```", "```\n", "~~~~\n", "---\n", "`",
		"<b>", "<", ">", "<!--", "-->", "1. ", "- [x] ", "> ",
	}
	PEDACOS_LATEX := [?]string{
		"palavra ", "é", "\xff", " ", "\n", "\n\n", "\r\n", "\\", "$", "$$", "{", "}", "[", "]", "%", "~", "|",
		"\\(", "\\)", "\\c", "\\cite{a}", "\\item", "\\section", "\\multirow", "\\verb|", "\\begin{", "\\end{",
		"\\begin{math}", "\\end{math}", "\\begin{document}", "\\end{document}",
	}
	gerador := rand.create(0xC0A7A)
	context.random_generator = rand.default_random_generator(&gerador)

	for rodada in 0 ..< RODADAS {
		formato: Formato_Texto = rodada % 2 == 0 ? .Markdown : .Latex
		pedacos := formato == .Markdown ? PEDACOS_MARKDOWN[:] : PEDACOS_LATEX[:]
		construtor := strings.builder_make(context.temp_allocator)
		for _ in 0 ..< rand.int_max(30) {
			strings.write_string(&construtor, rand.choice(pedacos))
		}
		documento, _ := criar_documento(construtor.buf[:], context.temp_allocator)
		definir_formato(&documento, formato)
		contar_palavras(&documento, rand.int_max(40))

		inicio := rand.int_max(len(construtor.buf) + 1)
		fim := min(inicio + rand.int_max(8), len(construtor.buf))
		substituir_intervalo(&documento, inicio, fim, transmute([]u8)rand.choice(pedacos))
		mover_lacuna(&documento.buffer, rand.int_max(tamanho_texto(&documento) + 1))
		for {
			antes := documento.contagem.posicao
			if contar_palavras(&documento, 1) {
				break
			}
			if documento.contagem.posicao <= antes {
				testing.fail_now(t, "a contagem parou no meio do texto")
			}
		}
		texto := texto_do_documento(&documento)
		esperadas := contar_de_uma_vez(formato, texto)
		testing.expectf(t, documento.contagem.total == esperadas, "rodada %d: %q: %v, esperado %d", rodada, texto, documento.contagem.total, esperadas)
		free_all(context.temp_allocator)
	}
}

@(private = "file")
conferir_casos :: proc(t: ^testing.T, formato: Formato_Texto, casos: []Caso_Contagem, local := #caller_location) {
	for caso in casos {
		obtidas := contar_de_uma_vez(formato, caso.texto)
		testing.expectf(t, obtidas == caso.palavras, "%q: %d, esperado %d", caso.texto, obtidas, caso.palavras, loc = local)
	}
}

@(private = "file")
contar_de_uma_vez :: proc(formato: Formato_Texto, texto: string) -> int {
	documento, _ := criar_documento(transmute([]u8)texto)
	defer destruir_documento(&documento)
	definir_formato(&documento, formato)
	for !contar_palavras(&documento, len(texto)) {}
	return documento.contagem.total.? or_else -1
}
