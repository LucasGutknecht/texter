package editor

import "core:log"
import "core:strings"
import "core:testing"
import "core:time"

// Só roda com -define:DESEMPENHO=true (e -o:speed, para medir o binário real):
// odin test src/editor -o:speed -define:DESEMPENHO=true
DESEMPENHO :: #config(DESEMPENHO, false)

LINHAS_ARQUIVO_GRANDE :: 1_000_000
LIMITE_ABERTURA :: 300 * time.Millisecond
LIMITE_EDICAO :: 1 * time.Millisecond // por tecla, no meio do arquivo
LIMITE_LINHAS_TELA :: 1 * time.Millisecond // ler as linhas de uma tela inteira
LIMITE_SUBSTITUIR_TODAS :: 1 * time.Second // uma ocorrência por linha
LIMITE_DOBRAR_LINHA_GIGANTE :: 5 * time.Millisecond // 1 MB numa linha só; cada tecla refaz a dobra algumas vezes
LIMITE_CONTAR_PALAVRAS :: 3 * time.Millisecond // o que se lê por quadro (ORCAMENTO_BYTES_CONTAGEM, na interface)
BYTES_CONTADOS_POR_QUADRO :: 128 << 10
EDICOES_MEDIDAS :: 2_000
DOBRAS_MEDIDAS :: 20

@(test)
testar_desempenho_arquivo_grande :: proc(t: ^testing.T) {
	when !DESEMPENHO {
		return
	}
	conteudo := gerar_texto_grande(LINHAS_ARQUIVO_GRANDE)
	defer delete(conteudo)

	inicio := time.tick_now()
	documento, _ := criar_documento(transmute([]u8)conteudo)
	defer destruir_documento(&documento)
	abertura := time.tick_since(inicio)
	log.infof("abrir %d MB, %d linhas: %v", len(conteudo) >> 20, total_linhas(&documento.indice), abertura)
	testing.expect(t, abertura < LIMITE_ABERTURA, "abertura acima do limite")

	// Digitação no meio do arquivo: o pior caso do índice, que desloca meio milhão de inícios.
	meio := len(conteudo) / 2
	inicio = time.tick_now()
	for i in 0 ..< EDICOES_MEDIDAS {
		substituir_intervalo(&documento, meio + i, meio + i, {'x'})
	}
	for i := EDICOES_MEDIDAS - 1; i >= 0; i -= 1 {
		substituir_intervalo(&documento, meio + i, meio + i + 1, nil)
	}
	por_edicao := time.tick_since(inicio) / (2 * EDICOES_MEDIDAS)
	log.infof("edição no meio: %v por tecla", por_edicao)
	testing.expect(t, por_edicao < LIMITE_EDICAO, "edição acima do limite")

	// Uma linha nova no meio (o '\n' insere um início no índice).
	inicio = time.tick_now()
	substituir_intervalo(&documento, meio, meio, {'\n'})
	log.infof("enter no meio: %v", time.tick_since(inicio))

	rascunho := make([dynamic]u8)
	defer delete(rascunho)
	inicio = time.tick_now()
	primeira := linha_de_posicao(&documento.indice, meio)
	soma := 0
	for linha in primeira ..< primeira + 80 {
		soma += len(texto_linha(&documento, linha, &rascunho))
	}
	tela := time.tick_since(inicio)
	log.infof("ler 80 linhas: %v (%d bytes)", tela, soma)
	testing.expect(t, tela < LIMITE_LINHAS_TELA, "leitura de tela acima do limite")

	inicio = time.tick_now()
	trocadas, _ := substituir_ocorrencias(&documento, {padrao = transmute([]u8)string("ajuste")}, transmute([]u8)string("desconto"))
	troca := time.tick_since(inicio)
	log.infof("substituir %d ocorrências: %v", trocadas, troca)
	testing.expect(t, troca < LIMITE_SUBSTITUIR_TODAS, "substituição acima do limite")
}

@(test)
testar_desempenho_linha_gigante :: proc(t: ^testing.T) {
	when !DESEMPENHO {
		return
	}
	linha := strings.repeat(`{"nome": "João", "valor": 10.5}, `, 30_000)
	defer delete(linha)

	fileiras: int
	inicio := time.tick_now()
	for _ in 0 ..< DOBRAS_MEDIDAS {
		fileiras = contar_fileiras(transmute([]u8)linha, 120)
	}
	por_dobra := time.tick_since(inicio) / DOBRAS_MEDIDAS
	log.infof("dobrar uma linha de %d KB em %d fileiras: %v", len(linha) >> 10, fileiras, por_dobra)
	testing.expect(t, por_dobra < LIMITE_DOBRAR_LINHA_GIGANTE, "dobra acima do limite")
}

@(test)
testar_desempenho_contagem :: proc(t: ^testing.T) {
	when !DESEMPENHO {
		return
	}
	trecho := "1. Um item de lista com `código`, *ênfase* e acentuação.\n\n\\section{Título} Segundo \\cite{autor}, $x$ é $y$ \\% de z.\n"
	texto := strings.repeat(trecho, 100_000)
	defer delete(texto)
	for formato in ([?]Formato_Texto{.Markdown, .Latex}) {
		documento, _ := criar_documento(transmute([]u8)texto)
		defer destruir_documento(&documento)
		definir_formato(&documento, formato)
		quadros := 1
		inicio := time.tick_now()
		for !contar_palavras(&documento, BYTES_CONTADOS_POR_QUADRO) {
			quadros += 1
			free_all(context.temp_allocator)
		}
		por_quadro := time.tick_since(inicio) / time.Duration(quadros)
		log.infof("contar as palavras de %d MB em %v: %v por quadro", len(texto) >> 20, formato, por_quadro)
		testing.expect(t, por_quadro < LIMITE_CONTAR_PALAVRAS, "contagem acima do limite")
	}
}

gerar_texto_grande :: proc(linhas: int) -> string {
	construtor := strings.builder_make()
	for i in 0 ..< linhas {
		strings.write_string(&construtor, "\tresultado := calcular_total(itens[")
		strings.write_int(&construtor, i)
		strings.write_string(&construtor, "], ajuste) // comentário\n")
	}
	return strings.to_string(construtor)
}
