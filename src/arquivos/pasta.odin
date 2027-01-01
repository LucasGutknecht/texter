package arquivos

import "base:runtime"
import "core:c/libc"
import "core:os"
import "core:strings"

Entrada_Pasta :: struct {
	nome:          string, // nome e alvo_link apontam para dentro de Listagem_Pasta.textos
	alvo_link:     string, // vazio se não é link
	eh_pasta:      bool, // também um link para pasta
	modo:          u32, // st_mode: tipo e permissões
	links:         u64,
	dono, grupo:   u32, // uid e gid
	tamanho:       i64,
	modificado_em: i64, // segundos desde 1970
}

// Todos os textos ficam num só bloco, para a listagem inteira sair com um delete.
Listagem_Pasta :: struct {
	textos:   []u8,
	entradas: []Entrada_Pasta,
}

// Lê a pasta (sem "." e "..") e ordena as entradas pelo nome, sem diferenciar
// maiúsculas.
listar_pasta :: proc(pasta: string, alocador := context.allocator) -> (listagem: Listagem_Pasta, erro: os.Error) {
	diretorio := os.open(pasta) or_return
	defer os.close(diretorio)

	lidas := make([dynamic]Entrada_Pasta, context.temp_allocator)
	iterador := os.read_directory_iterator_create(diretorio)
	defer os.read_directory_iterator_destroy(&iterador)
	for info in os.read_directory_iterator(&iterador) {
		// Sumiu entre a leitura da pasta e o lstat: fica de fora.
		if entrada, ok := ler_entrada(info.fullpath, info.name); ok {
			append(&lidas, entrada)
		}
	}
	if _, erro_leitura := os.read_directory_iterator_error(&iterador); erro_leitura != nil {
		return {}, erro_leitura
	}
	// O qsort do sistema em vez do slice.sort_by: a versão genérica custa ~33 KB no binário.
	libc.qsort(raw_data(lidas), len(lidas), size_of(Entrada_Pasta), proc "c" (a, b: rawptr) -> libc.int {
		return libc.int(comparar_sem_caixa((^Entrada_Pasta)(a).nome, (^Entrada_Pasta)(b).nome))
	})
	return guardar_listagem(lidas[:], alocador)
}

@(private)
guardar_listagem :: proc(lidas: []Entrada_Pasta, alocador: runtime.Allocator) -> (listagem: Listagem_Pasta, erro: os.Error) {
	total := 0
	for lida in lidas {
		total += len(lida.nome) + len(lida.alvo_link)
	}
	listagem.textos = make([]u8, total, alocador) or_return
	listagem.entradas = make([]Entrada_Pasta, len(lidas), alocador) or_return
	usado := 0
	for lida, i in lidas {
		listagem.entradas[i] = lida
		listagem.entradas[i].nome = guardar_texto(listagem.textos, &usado, lida.nome)
		listagem.entradas[i].alvo_link = guardar_texto(listagem.textos, &usado, lida.alvo_link)
	}
	return
}

@(private)
guardar_texto :: proc(bloco: []u8, usado: ^int, texto: string) -> string {
	copy(bloco[usado^:], texto)
	guardado := string(bloco[usado^:][:len(texto)])
	usado^ += len(texto)
	return guardado
}

destruir_listagem :: proc(listagem: ^Listagem_Pasta, alocador := context.allocator) {
	delete(listagem.textos, alocador)
	delete(listagem.entradas, alocador)
	listagem^ = {}
}

// Separa o que foi digitado na pasta (até a última barra, inclusive) e no
// termo que filtra as entradas dela.
separar_caminho :: proc(texto: string) -> (pasta, termo: string) {
	fim_pasta := strings.last_index_byte(texto, '/') + 1
	when ODIN_OS == .Windows {
		fim_pasta = max(fim_pasta, strings.last_index_byte(texto, '\\') + 1)
	}
	return texto[:fim_pasta], texto[fim_pasta:]
}

// Põe em `candidatos` os índices das entradas que contêm o termo, sem
// diferenciar maiúsculas: primeiro as que começam por ele, depois as demais.
// Ocultas (com ponto no início) só aparecem se o termo também começar com ponto.
filtrar_entradas :: proc(entradas: []Entrada_Pasta, termo: string, candidatos: ^[dynamic]int) {
	clear(candidatos)
	mostrar_ocultas := strings.has_prefix(termo, ".")
	for entrada, i in entradas {
		if (mostrar_ocultas || !eh_oculta(entrada.nome)) && indice_sem_caixa(entrada.nome, termo) == 0 {
			append(candidatos, i)
		}
	}
	for entrada, i in entradas {
		if (mostrar_ocultas || !eh_oculta(entrada.nome)) && indice_sem_caixa(entrada.nome, termo) > 0 {
			append(candidatos, i)
		}
	}
}

// Põe em `visiveis` os índices das entradas cujo nome contém o termo, sem
// diferenciar maiúsculas e na ordem da listagem. Ocultas também entram.
filtrar_por_nome :: proc(entradas: []Entrada_Pasta, termo: string, visiveis: ^[dynamic]int) {
	clear(visiveis)
	for entrada, i in entradas {
		if indice_sem_caixa(entrada.nome, termo) >= 0 {
			append(visiveis, i)
		}
	}
}

// Atalhos do Emacs ao digitar um caminho: "//" volta para a raiz e "/~/", para
// a pasta pessoal. Devolve o texto novo, ou ok = false se nenhum se aplica.
aplicar_atalho_de_pasta :: proc(texto, pasta_pessoal: string, alocador := context.allocator) -> (novo: string, ok: bool) {
	switch {
	case strings.has_suffix(texto, "//"):
		when ODIN_OS == .Windows {
			if len(texto) >= 3 && texto[1] == ':' {
				return strings.concatenate({texto[:2], "/"}, alocador), true
			}
		}
		return strings.clone("/", alocador), true
	case (texto == "~/" || strings.has_suffix(texto, "/~/")) && pasta_pessoal != "":
		return strings.concatenate({strings.trim_right(barras_de_caminho(pasta_pessoal), "/"), "/"}, alocador), true
	}
	return "", false
}

// O caminho sem a última pasta: "/a/b/" vira "/a/". A raiz fica como está.
subir_pasta :: proc(texto: string) -> string {
	if texto == "/" {
		return texto
	}
	when ODIN_OS == .Windows {
		if len(texto) == 3 && texto[1] == ':' && texto[2] == '/' {
			return texto
		}
	}
	sem_barra_final := strings.trim_suffix(texto, "/")
	return texto[:strings.last_index_byte(sem_barra_final, '/') + 1]
}

@(private)
eh_oculta :: proc(nome: string) -> bool {
	return strings.has_prefix(nome, ".")
}

// Posição do termo no texto ignorando maiúsculas (só ASCII), ou -1.
indice_sem_caixa :: proc(texto, termo: string) -> int {
	for inicio in 0 ..= len(texto) - len(termo) {
		if igual_sem_caixa(texto[inicio:][:len(termo)], termo) {
			return inicio
		}
	}
	return -1
}

@(private)
igual_sem_caixa :: proc(a, b: string) -> bool {
	for i in 0 ..< len(a) {
		if minuscula(a[i]) != minuscula(b[i]) {
			return false
		}
	}
	return true
}

@(private)
comparar_sem_caixa :: proc "contextless" (a, b: string) -> int {
	for i in 0 ..< min(len(a), len(b)) {
		if diferenca := int(minuscula(a[i])) - int(minuscula(b[i])); diferenca != 0 {
			return diferenca
		}
	}
	return len(a) - len(b)
}

@(private)
minuscula :: proc "contextless" (c: u8) -> u8 {
	return 'A' <= c && c <= 'Z' ? c + ('a' - 'A') : c
}

// Destino de mover ou copiar: numa pasta que já existe, vai para dentro dela
// com o mesmo nome, como o mv e o cp.
destino_dentro_da_pasta :: proc(origem, destino: string, alocador := context.allocator) -> string {
	if !os.is_dir(destino) {
		return strings.clone(destino, alocador)
	}
	juntado, _ := os.join_path({destino, os.base(origem)}, alocador)
	return juntado
}


// A barra de entrada usa / em todos os sistemas; o Windows aceita ambas.
barras_de_caminho :: proc(caminho: string, alocador := context.temp_allocator) -> string {
	when ODIN_OS == .Windows {
		if strings.index_byte(caminho, '\\') >= 0 {
			texto := strings.clone(caminho, alocador)
			for &c in transmute([]u8)texto {
				if c == '\\' {
					c = '/'
				}
			}
			return texto
		}
	}
	return caminho
}
