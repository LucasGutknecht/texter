package arquivos

import "core:c/libc"
import "core:os"
import "core:strings"
import "core:sys/posix"

resolver_link :: proc(caminho: string) -> string {
	caminho_c := strings.clone_to_cstring(caminho, context.temp_allocator)
	resolvido: [posix.PATH_MAX]u8
	if posix.realpath(caminho_c, raw_data(resolvido[:])) == nil {
		return caminho
	}
	return strings.clone_from_cstring(cstring(raw_data(resolvido[:])), context.temp_allocator)
}

@(private)
sincronizar_com_disco :: proc(arquivo: ^os.File) -> os.Error {
	// No macOS o fsync não esvazia o cache do próprio disco; F_FULLFSYNC sim.
	// Alguns sistemas de arquivos não o aceitam, e aí o fsync é o melhor possível.
	when ODIN_OS == .Darwin {
		F_FULLFSYNC :: 51
		if posix.fcntl(posix.FD(os.fd(arquivo)), posix.FCNTL_Cmd(F_FULLFSYNC)) != -1 {
			return nil
		}
	}
	return os.sync(arquivo)
}

@(private)
processo_vivo :: proc(pid: int) -> bool {
	if pid == os.get_pid() {
		return true
	}
	// Sinal 0 só verifica se o processo existe; EPERM significa que existe, de outro usuário.
	return posix.kill(posix.pid_t(pid), posix.Signal(0)) == .OK || posix.errno() == .EPERM
}

ler_entrada :: proc(caminho, nome: string) -> (entrada: Entrada_Pasta, ok: bool) {
	caminho_c := strings.clone_to_cstring(caminho, context.temp_allocator)
	estado: posix.stat_t
	if posix.lstat(caminho_c, &estado) != .OK {
		return {}, false
	}
	entrada = {
		nome = strings.clone(nome, context.temp_allocator),
		eh_pasta = posix.S_ISDIR(estado.st_mode),
		modo = u32(transmute(posix._mode_t)estado.st_mode),
		links = u64(estado.st_nlink),
		dono = u32(estado.st_uid),
		grupo = u32(estado.st_gid),
		tamanho = i64(estado.st_size),
		modificado_em = i64(estado.st_mtim.tv_sec),
	}
	if posix.S_ISLNK(estado.st_mode) {
		alvo: [posix.PATH_MAX]u8
		if tamanho := posix.readlink(caminho_c, raw_data(alvo[:]), len(alvo)); tamanho > 0 {
			entrada.alvo_link = strings.clone(string(alvo[:tamanho]), context.temp_allocator)
		}
		do_alvo: posix.stat_t
		entrada.eh_pasta = posix.stat(caminho_c, &do_alvo) == .OK && posix.S_ISDIR(do_alvo.st_mode)
	}
	return entrada, true
}

existe :: proc(caminho: string) -> bool {
	estado: posix.stat_t
	return posix.lstat(strings.clone_to_cstring(caminho, context.temp_allocator), &estado) == .OK
}

apagar_caminho :: proc(caminho: string) -> os.Error {
	estado: posix.stat_t
	if posix.lstat(strings.clone_to_cstring(caminho, context.temp_allocator), &estado) == .OK && posix.S_ISDIR(estado.st_mode) {
		return os.remove_all(caminho)
	}
	return os.remove(caminho)
}

// O qsort do sistema em vez do slice.sort_by: a versão genérica custa ~33 KB no binário.
@(private)
ordenar_entradas :: proc(lidas: []Entrada_Pasta) {
	libc.qsort(raw_data(lidas), len(lidas), size_of(Entrada_Pasta), proc "c" (a, b: rawptr) -> libc.int {
		return libc.int(comparar_sem_caixa((^Entrada_Pasta)(a).nome, (^Entrada_Pasta)(b).nome))
	})
}
