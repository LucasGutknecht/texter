package arquivos

import "core:c/libc"
import "core:os"
import "core:strings"

Entrada_Pasta :: struct {
	nome:     string, // aponta para dentro de Listagem_Pasta.nomes
	eh_pasta: bool,
}

// Todos os nomes ficam num só bloco, para a listagem inteira sair com um delete.
Listagem_Pasta :: struct {
	nomes:    []u8,
	entradas: []Entrada_Pasta,
}

// Lê a pasta e ordena as entradas pelo nome, sem diferenciar maiúsculas. Um
// link para pasta conta como pasta.
listar_pasta :: proc(pasta: string, alocador := context.allocator) -> (listagem: Listagem_Pasta, erro: os.Error) {
	diretorio := os.open(pasta) or_return
	defer os.close(diretorio)

	lidas := make([dynamic]Entrada_Pasta, context.temp_allocator)
	total_nomes := 0
	iterador := os.read_directory_iterator_create(diretorio)
	defer os.read_directory_iterator_destroy(&iterador)
	for info in os.read_directory_iterator(&iterador) {
		eh_pasta := info.type == .Directory
		if info.type == .Symlink {
			alvo, erro_alvo := os.stat(info.fullpath, context.temp_allocator)
			eh_pasta = erro_alvo == nil && alvo.type == .Directory
		}
		append(&lidas, Entrada_Pasta{strings.clone(info.name, context.temp_allocator), eh_pasta})
		total_nomes += len(info.name)
	}
	if _, erro_leitura := os.read_directory_iterator_error(&iterador); erro_leitura != nil {
		return {}, erro_leitura
	}
	// O qsort do sistema em vez do slice.sort_by: a versão genérica custa ~33 KB no binário.
	libc.qsort(raw_data(lidas), len(lidas), size_of(Entrada_Pasta), proc "c" (a, b: rawptr) -> libc.int {
		return libc.int(comparar_sem_caixa((^Entrada_Pasta)(a).nome, (^Entrada_Pasta)(b).nome))
	})

	listagem.nomes = make([]u8, total_nomes, alocador) or_return
	listagem.entradas = make([]Entrada_Pasta, len(lidas), alocador) or_return
	usado := 0
	for lida, i in lidas {
		copy(listagem.nomes[usado:], lida.nome)
		listagem.entradas[i] = {string(listagem.nomes[usado:][:len(lida.nome)]), lida.eh_pasta}
		usado += len(lida.nome)
	}
	return
}

destruir_listagem :: proc(listagem: ^Listagem_Pasta, alocador := context.allocator) {
	delete(listagem.nomes, alocador)
	delete(listagem.entradas, alocador)
	listagem^ = {}
}

// Separa o que foi digitado na pasta (até a última barra, inclusive) e no
// termo que filtra as entradas dela.
separar_caminho :: proc(texto: string) -> (pasta, termo: string) {
	fim_pasta := strings.last_index_byte(texto, '/') + 1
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

// Atalhos do Emacs ao digitar um caminho: "//" volta para a raiz e "/~/", para
// a pasta pessoal. Devolve o texto novo, ou ok = false se nenhum se aplica.
aplicar_atalho_de_pasta :: proc(texto, pasta_pessoal: string, alocador := context.allocator) -> (novo: string, ok: bool) {
	switch {
	case strings.has_suffix(texto, "//"):
		return strings.clone("/", alocador), true
	case (texto == "~/" || strings.has_suffix(texto, "/~/")) && pasta_pessoal != "":
		return strings.concatenate({strings.trim_right(pasta_pessoal, "/"), "/"}, alocador), true
	}
	return "", false
}

// O caminho sem a última pasta: "/a/b/" vira "/a/". A raiz fica como está.
subir_pasta :: proc(texto: string) -> string {
	if texto == "/" {
		return texto
	}
	sem_barra_final := strings.trim_suffix(texto, "/")
	return texto[:strings.last_index_byte(sem_barra_final, '/') + 1]
}

@(private)
eh_oculta :: proc(nome: string) -> bool {
	return strings.has_prefix(nome, ".")
}

// Posição do termo no texto ignorando maiúsculas (só ASCII), ou -1.
@(private)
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
