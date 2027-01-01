package arquivos

import "core:os"
import "core:strconv"
import "core:strings"

NOME_ARQUIVO_TAGS :: "tags"

// Onde o Finder e o Launchpad não põem no PATH, mas o Homebrew instala.
PASTAS_EXTRAS_PROGRAMAS := [?]string{"/opt/homebrew/bin", "/usr/local/bin"}

// Um lugar num arquivo, como o grep -n e o ag --vimgrep mostram: linha e
// coluna contam de 1; coluna 0 quando não se sabe.
Local :: struct {
	caminho:       string,
	linha, coluna: int,
}

Tag :: struct {
	arquivo:  string, // relativo à pasta do arquivo tags
	endereco: string, // número da linha ou padrão /^...$/
}

// Lê "caminho:linha:coluna:texto" ou "caminho:linha:texto".
ler_local :: proc(texto: string) -> (local: Local, ok: bool) {
	inicio_caminho := 0
	when ODIN_OS == .Windows {
		if len(texto) >= 2 && texto[1] == ':' {
			inicio_caminho = 2
		}
	}
	fim_caminho := strings.index_byte(texto[inicio_caminho:], ':') + inicio_caminho
	if fim_caminho <= inicio_caminho {
		return {}, false
	}
	local.caminho = texto[:fim_caminho]
	resto := texto[fim_caminho + 1:]
	local.linha, resto = ler_numero_e_dois_pontos(resto)
	if local.linha <= 0 {
		return {}, false
	}
	local.coluna, _ = ler_numero_e_dois_pontos(resto)
	return local, true
}

// O número no começo do texto, se vier seguido de ":"; senão 0.
@(private)
ler_numero_e_dois_pontos :: proc(texto: string) -> (numero: int, resto: string) {
	fim := strings.index_byte(texto, ':')
	if fim <= 0 {
		return 0, texto
	}
	valor, ok := strconv.parse_int(texto[:fim], 10)
	if !ok {
		return 0, texto
	}
	return valor, texto[fim + 1:]
}

// As tags com esse nome, no formato do ctags: "nome\tarquivo\tendereço;\"\t...".
procurar_tags :: proc(conteudo: []u8, nome: string, achadas: ^[dynamic]Tag) {
	clear(achadas)
	resto := string(conteudo)
	for linha in strings.split_lines_iterator(&resto) {
		if !strings.has_prefix(linha, nome) || len(linha) <= len(nome) || linha[len(nome)] != '\t' {
			continue
		}
		campos := linha[len(nome) + 1:]
		fim_arquivo := strings.index_byte(campos, '\t')
		if fim_arquivo <= 0 {
			continue
		}
		endereco := campos[fim_arquivo + 1:]
		// Depois do endereço, ";\"" abre os campos extras do Universal Ctags.
		if fim := strings.index(endereco, ";\""); fim >= 0 {
			endereco = endereco[:fim]
		}
		append(achadas, Tag{campos[:fim_arquivo], strings.trim_right(endereco, "\t")})
	}
}

// A linha (de 1) que o endereço da tag indica no conteúdo do arquivo, e o
// texto dela; 0 se o padrão não está mais lá (o arquivo mudou depois do ctags).
linha_do_endereco :: proc(conteudo: []u8, endereco: string) -> (numero: int, texto: string) {
	numero_pedido, eh_numero := strconv.parse_int(endereco, 10)
	padrao, ancorado_no_fim := padrao_da_tag(endereco)
	resto := string(conteudo)
	for linha in strings.split_lines_iterator(&resto) {
		numero += 1
		texto = strings.trim_right(linha, "\r")
		achou := eh_numero ? numero == numero_pedido : (ancorado_no_fim ? texto == padrao : strings.has_prefix(texto, padrao))
		if achou {
			return
		}
	}
	return 0, ""
}

// "/^proc foo :: proc() {$/" vira "proc foo :: proc() {", sem os escapes do ctags.
@(private)
padrao_da_tag :: proc(endereco: string) -> (padrao: string, ancorado_no_fim: bool) {
	padrao = endereco
	if len(padrao) >= 2 && (padrao[0] == '/' || padrao[0] == '?') && padrao[len(padrao) - 1] == padrao[0] {
		padrao = padrao[1:len(padrao) - 1]
	}
	padrao = strings.trim_prefix(padrao, "^")
	if strings.has_suffix(padrao, "$") && !strings.has_suffix(padrao, "\\$") {
		padrao = padrao[:len(padrao) - 1]
		ancorado_no_fim = true
	}
	sem_escapes := strings.builder_make(context.temp_allocator)
	for i := 0; i < len(padrao); i += 1 {
		if padrao[i] == '\\' && i + 1 < len(padrao) {
			i += 1
		}
		strings.write_byte(&sem_escapes, padrao[i])
	}
	return strings.to_string(sem_escapes), ancorado_no_fim
}

// O arquivo tags mais próximo, subindo a partir da pasta.
achar_arquivo_tags :: proc(pasta: string) -> (caminho: string, ok: bool) {
	for atual := pasta; atual != ""; atual = os.dir(atual) {
		candidato, _ := os.join_path({atual, NOME_ARQUIVO_TAGS}, context.temp_allocator)
		if os.is_file(candidato) {
			return candidato, true
		}
		if os.dir(atual) == atual {
			break
		}
	}
	return "", false
}

// O caminho do programa: no PATH ou numa das pastas do Homebrew.
achar_programa :: proc(nome: string) -> (caminho: string, ok: bool) {
	pastas := make([dynamic]string, context.temp_allocator)
	caminhos := os.get_env("PATH", context.temp_allocator)
	SEPARADOR_PATH :: ";" when ODIN_OS == .Windows else ":"
	for pasta in strings.split_iterator(&caminhos, SEPARADOR_PATH) {
		append(&pastas, pasta)
	}
	when ODIN_OS != .Windows {
		append(&pastas, ..PASTAS_EXTRAS_PROGRAMAS[:])
	}
	for pasta in pastas {
		candidato, _ := os.join_path({pasta, nome}, context.temp_allocator)
		if os.is_file(candidato) {
			return candidato, true
		}
		when ODIN_OS == .Windows {
			if !strings.has_suffix(nome, ".exe") {
				executavel, _ := os.join_path({pasta, strings.concatenate({nome, ".exe"}, context.temp_allocator)}, context.temp_allocator)
				if os.is_file(executavel) {
					return executavel, true
				}
			}
		}
	}
	return "", false
}
