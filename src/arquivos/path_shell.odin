package arquivos

import "core:os"
import "core:strings"
import "core:time"

SHELL_PADRAO :: "/bin/zsh"
ESPERA_SHELL :: 3 * time.Second
TAMANHO_SAIDA_SHELL :: 64 << 10

// Separa o PATH do que os arquivos de configuração do shell imprimirem.
MARCA_PATH :: "__texter_path__"
COMANDO_PATH :: `printf '\n` + MARCA_PATH + `%s\n' "$PATH"`

// O macOS abre os apps com um PATH mínimo, sem o que o ~/.zshrc acrescenta.
// Quem abre pelo terminal já herda o PATH certo, e ali um shell interativo
// disputaria o terminal com o do usuário.
aberto_fora_do_terminal :: proc() -> bool {
	when ODIN_OS == .Windows {
		return false // o Windows já fornece o PATH ao processo gráfico
	} else {
		return os.get_env("TERM", context.temp_allocator) == ""
	}
}

// Troca o PATH deste processo pelo do shell do usuário; os filhos o herdam.
adotar_path_do_shell :: proc() -> os.Error {
	shell := os.get_env("SHELL", context.temp_allocator)
	if shell == "" {
		shell = SHELL_PADRAO
	}
	saida := executar_shell({shell, "-l", "-i", "-c", COMANDO_PATH}) or_return
	caminhos, ok := extrair_path(saida)
	if !ok {
		return os.General_Error.Invalid_Command
	}
	return os.set_env("PATH", caminhos)
}

@(private)
executar_shell :: proc(comando: []string) -> (saida: string, erro: os.Error) {
	leitura, escrita := os.pipe() or_return
	defer os.close(leitura)
	processo, erro_inicio := os.process_start({command = comando, stdout = escrita})
	os.close(escrita)
	if erro_inicio != nil {
		return "", erro_inicio
	}
	estado, erro_espera := os.process_wait(processo, ESPERA_SHELL)
	if erro_espera != nil {
		// Se nem o kill funcionar, o processo já saiu: não há o que fazer.
		_ = os.process_kill(processo)
		_, _ = os.process_wait(processo)
		return "", erro_espera
	}
	if !estado.success {
		return "", os.General_Error.Invalid_Command
	}
	// Uma leitura só: esperar o EOF travaria se o shell deixasse um processo em segundo plano.
	bloco := make([]u8, TAMANHO_SAIDA_SHELL, context.temp_allocator)
	lidos := os.read(leitura, bloco) or_return
	return string(bloco[:lidos]), nil
}

@(private)
extrair_path :: proc(saida: string) -> (caminhos: string, ok: bool) {
	inicio := strings.last_index(saida, MARCA_PATH)
	if inicio < 0 {
		return "", false
	}
	resto := saida[inicio + len(MARCA_PATH):]
	fim := strings.index_byte(resto, '\n')
	if fim <= 0 {
		return "", false
	}
	return resto[:fim], true
}
