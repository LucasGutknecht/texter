package arquivos

import "core:encoding/endian"
import "core:os"
import "core:strconv"
import "core:strings"
when ODIN_OS != .Windows {
	import "core:sys/posix"
} else {
	import win32 "core:sys/windows"
}
import "core:time"

// Diário de recuperação: um arquivo por aba com alterações não salvas, com a
// identificação do arquivo de base (caminho, tamanho e data) e, em seguida,
// as alterações anexadas conforme acontecem. Depois de uma queda, a base mais
// os registros reconstroem o texto. Só se apaga quando o texto é salvo ou
// descartado de propósito.
Diario :: struct {
	arquivo:  ^os.File,
	caminho:  string,
	sem_sync: bool, // há registros que ainda não passaram por um fsync
}

Cabecalho_Diario :: struct {
	caminho_base: string, // vazio para texto que nunca foi salvo
	info_base:    Info_Disco,
}

ASSINATURA_DIARIO :: "TEXTER-DIARIO-1\n"
EXTENSAO_DIARIO :: ".diario"
SUBPASTA_RECUPERACAO :: "texter/recuperacao"
PERMISSOES_DIARIO :: os.Permissions{.Read_User, .Write_User} // guarda o texto do usuário

pasta_recuperacao :: proc(alocador := context.allocator) -> (pasta: string, erro: Erro) {
	dados := os.user_data_dir(context.temp_allocator) or_return
	pasta = juntar_caminho({dados, SUBPASTA_RECUPERACAO}, alocador) or_return
	os.make_directory_all(pasta) or_return
	return
}

// `numero` distingue as abas de um mesmo processo.
criar_diario :: proc(pasta: string, cabecalho: Cabecalho_Diario, numero: int) -> (diario: Diario, erro: Erro) {
	instante, pid, ordem: [24]u8
	nome := strings.concatenate({
		strconv.write_int(instante[:], time.to_unix_nanoseconds(time.now()), 10), "-",
		strconv.write_int(pid[:], i64(os.get_pid()), 10), "-",
		strconv.write_int(ordem[:], i64(numero), 10), EXTENSAO_DIARIO,
	}, context.temp_allocator)
	diario.caminho = juntar_caminho({pasta, nome}, context.allocator) or_return
	arquivo, erro_abrir := os.open(diario.caminho, {.Write, .Create, .Excl}, PERMISSOES_DIARIO)
	if erro_abrir != nil {
		delete(diario.caminho)
		return {}, erro_abrir
	}
	diario.arquivo = arquivo

	if erro_cabecalho := anexar_diario(&diario, codificar_cabecalho(cabecalho)); erro_cabecalho != nil {
		descartar_diario(&diario)
		return {}, erro_cabecalho
	}
	return diario, nil
}

anexar_diario :: proc(diario: ^Diario, dados: []u8) -> Erro {
	_, erro := os.write(diario.arquivo, dados)
	diario.sem_sync = true
	return erro
}

// Sem registros novos, não faz nada; é o caso do diário que acabou de ser apagado.
//
// fsync simples: protege contra queda do sistema sem o custo do F_FULLFSYNC a
// cada poucos segundos. Uma queda só do editor já não perde nada, porque o
// que foi escrito está no cache do sistema.
sincronizar_diario :: proc(diario: ^Diario) -> Erro {
	if !diario.sem_sync {
		return nil
	}
	diario.sem_sync = false
	return os.sync(diario.arquivo)
}

// Fecha e apaga: as alterações foram salvas ou descartadas.
descartar_diario :: proc(diario: ^Diario) {
	if diario.arquivo != nil {
		os.close(diario.arquivo)
	}
	if diario.caminho != "" {
		os.remove(diario.caminho)
		delete(diario.caminho)
	}
	diario^ = {}
}

// Fecha sem apagar: o processo vai terminar e o diário deve sobreviver.
fechar_diario :: proc(diario: ^Diario) {
	if diario.arquivo != nil {
		os.close(diario.arquivo)
	}
	delete(diario.caminho)
	diario^ = {}
}

// Diários deixados por processos que já não existem (os de outra instância
// aberta do editor continuam com ela).
listar_diarios_orfaos :: proc(pasta: string, alocador := context.allocator) -> (caminhos: [dynamic]string, erro: Erro) {
	caminhos = make([dynamic]string, alocador)
	entradas := os.read_all_directory_by_path(pasta, context.temp_allocator) or_return
	for entrada in entradas {
		if !strings.has_suffix(entrada.name, EXTENSAO_DIARIO) {
			continue
		}
		pid, ok := pid_do_nome(entrada.name)
		if ok && processo_vivo(pid) {
			continue
		}
		append(&caminhos, strings.clone(entrada.fullpath, alocador))
	}
	return
}

// Lê o diário inteiro; `registros` aponta para dentro de `dados`, que o chamador libera.
ler_diario :: proc(caminho: string, alocador := context.allocator) -> (cabecalho: Cabecalho_Diario, registros: []u8, dados: []u8, erro: Erro) {
	dados = os.read_entire_file(caminho, alocador) or_return
	ok: bool
	cabecalho, registros, ok = decodificar_cabecalho(dados)
	if !ok {
		delete(dados, alocador)
		return {}, nil, nil, .Diario_Invalido
	}
	return
}

@(private)
codificar_cabecalho :: proc(cabecalho: Cabecalho_Diario) -> []u8 {
	saida := make([dynamic]u8, context.temp_allocator)
	numeros: [4 + 8 + 8]u8
	endian.unchecked_put_u32le(numeros[0:], u32(len(cabecalho.caminho_base)))
	endian.unchecked_put_u64le(numeros[4:], u64(cabecalho.info_base.tamanho))
	endian.unchecked_put_u64le(numeros[12:], u64(time.to_unix_nanoseconds(cabecalho.info_base.modificado_em)))
	append(&saida, ASSINATURA_DIARIO)
	append(&saida, ..numeros[:])
	append(&saida, cabecalho.caminho_base)
	return saida[:]
}

@(private)
decodificar_cabecalho :: proc(dados: []u8) -> (cabecalho: Cabecalho_Diario, registros: []u8, ok: bool) {
	TAMANHO_FIXO :: len(ASSINATURA_DIARIO) + 4 + 8 + 8
	if len(dados) < TAMANHO_FIXO || string(dados[:len(ASSINATURA_DIARIO)]) != ASSINATURA_DIARIO {
		return
	}
	numeros := dados[len(ASSINATURA_DIARIO):]
	tamanho_caminho := int(endian.unchecked_get_u32le(numeros[0:]))
	cabecalho.info_base.tamanho = i64(endian.unchecked_get_u64le(numeros[4:]))
	cabecalho.info_base.modificado_em = time.from_nanoseconds(i64(endian.unchecked_get_u64le(numeros[12:])))
	if len(dados) - TAMANHO_FIXO < tamanho_caminho {
		return
	}
	cabecalho.caminho_base = string(dados[TAMANHO_FIXO:][:tamanho_caminho])
	return cabecalho, dados[TAMANHO_FIXO + tamanho_caminho:], true
}

@(private)
pid_do_nome :: proc(nome: string) -> (pid: int, ok: bool) {
	partes := strings.split(nome, "-", context.temp_allocator)
	if len(partes) < 3 {
		return 0, false
	}
	return strconv.parse_int(partes[1])
}

@(private)
processo_vivo :: proc(pid: int) -> bool {
	if pid == os.get_pid() {
		return true
	}
	// Sinal 0 só verifica se o processo existe; EPERM significa que existe, de outro usuário.
	when ODIN_OS == .Windows {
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
	} else {
		return posix.kill(posix.pid_t(pid), posix.Signal(0)) == .OK || posix.errno() == .EPERM
	}
}

@(private)
juntar_caminho :: proc(partes: []string, alocador := context.allocator) -> (string, Erro) {
	caminho, erro := os.join_path(partes, alocador)
	return caminho, os.Error(erro)
}
