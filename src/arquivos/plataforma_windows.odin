package arquivos

import "core:os"
import "core:strings"
import win32 "core:sys/windows"
import "core:time"

resolver_link :: proc(caminho: string) -> string {
	// Resolve o destino de links e junctions, sem substituir o link ao salvar.
	destino := caminho
	for _ in 0 ..< 40 {
		estado, erro := os.lstat(destino, context.temp_allocator)
		if erro != nil || estado.type != .Symlink {
			return destino
		}
		alvo, erro_alvo := os.read_link(destino, context.temp_allocator)
		if erro_alvo != nil || alvo == "" {
			return caminho
		}
		if !os.is_absolute_path(alvo) {
			alvo, erro_alvo = os.join_path({os.dir(destino), alvo}, context.temp_allocator)
			if erro_alvo != nil {
				return caminho
			}
		}
		destino = alvo
	}
	return caminho
}

@(private)
sincronizar_com_disco :: proc(arquivo: ^os.File) -> os.Error {
	return os.sync(arquivo)
}

@(private)
processo_vivo :: proc(pid: int) -> bool {
	if pid == os.get_pid() {
		return true
	}
	// Sinal 0 só verifica se o processo existe; EPERM significa que existe, de outro usuário.
	if pid <= 0 || u64(pid) > u64(max(u32)) {
		return false
	}
	handle := win32.OpenProcess(win32.PROCESS_QUERY_LIMITED_INFORMATION, false, u32(pid))
	if handle == nil {
		return win32.GetLastError() == win32.ERROR_ACCESS_DENIED
	}
	defer win32.CloseHandle(handle)
	codigo: win32.DWORD
	if !win32.GetExitCodeProcess(handle, &codigo) {
		return false
	}
	return codigo == 259 // STILL_ACTIVE
}

ler_entrada :: proc(caminho, nome: string) -> (entrada: Entrada_Pasta, ok: bool) {
	estado, erro := os.lstat(caminho, context.temp_allocator)
	if erro != nil {
		return {}, false
	}
	modo := transmute(u32)estado.mode
	#partial switch estado.type {
	case .Directory: modo |= 0o040000
	case .Symlink:   modo |= 0o120000
	case:            modo |= 0o100000
	}
	entrada = {
		nome = strings.clone(nome, context.temp_allocator),
		eh_pasta = estado.type == .Directory,
		modo = modo,
		links = 1,
		tamanho = estado.size,
		modificado_em = time.to_unix_seconds(estado.modification_time),
	}
	if estado.type == .Symlink {
		entrada.alvo_link, _ = os.read_link(caminho, context.temp_allocator)
		entrada.eh_pasta = os.is_dir(caminho)
	}
	return entrada, true
}

existe :: proc(caminho: string) -> bool {
	_, erro := os.lstat(caminho, context.temp_allocator)
	return erro == nil
}

apagar_caminho :: proc(caminho: string) -> os.Error {
	estado, erro := os.lstat(caminho, context.temp_allocator)
	if erro != nil {
		return erro
	}
	if estado.type == .Directory {
		return os.remove_all(caminho)
	}
	return os.remove(caminho)
}

// Heapsort in-place, O(n log n), sem importar outro runtime C (e sem alocar).
@(private)
ordenar_entradas :: proc(lidas: []Entrada_Pasta) {
	for i := len(lidas) / 2 - 1; i >= 0; i -= 1 {
		descer_heap(lidas, i, len(lidas))
	}
	for fim := len(lidas) - 1; fim > 0; fim -= 1 {
		lidas[0], lidas[fim] = lidas[fim], lidas[0]
		descer_heap(lidas, 0, fim)
	}
}

@(private)
descer_heap :: proc(entradas: []Entrada_Pasta, raiz, limite: int) {
	raiz := raiz
	for {
		filho := raiz * 2 + 1
		if filho >= limite {
			return
		}
		if filho + 1 < limite && comparar_sem_caixa(entradas[filho].nome, entradas[filho + 1].nome) < 0 {
			filho += 1
		}
		if comparar_sem_caixa(entradas[raiz].nome, entradas[filho].nome) >= 0 {
			return
		}
		entradas[raiz], entradas[filho] = entradas[filho], entradas[raiz]
		raiz = filho
	}
}
