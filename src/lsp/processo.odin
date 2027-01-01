package lsp

import "base:runtime"
import "core:os"
import "core:sync"
import "core:thread"
import "core:time"
when ODIN_OS == .Windows {
	import win32 "core:sys/windows"
}

// O servidor roda num processo separado, com três threads:
//   - leitura: separa as mensagens que chegam e as põe na fila de entrada;
//   - escrita: envia o que a interface enfileirou, sem que ela espere pelo pipe;
//   - erros: esvazia o stderr (um pipe cheio travaria o servidor).
// A interface só toca nas filas, sob o mutex; o JSON é tratado na thread dela.
Processo_Servidor :: struct {
	processo:        os.Process,
	entrada:         ^os.File, // escrita -> stdin do servidor
	saida:           ^os.File, // stdout do servidor -> leitura
	erros:           ^os.File,
	thread_leitura:  ^thread.Thread,
	thread_escrita:  ^thread.Thread,
	thread_erros:    ^thread.Thread,
	mutex:           sync.Mutex,
	cond_escrita:    sync.Cond,
	cond_leitura:    sync.Cond,
	recebidas:       [dynamic][]u8,
	bytes_recebidos: int,
	a_enviar:        [dynamic]u8,
	encerrando:      bool,
	terminou:        bool, // o servidor fechou a saída (saiu ou caiu)
	protocolo_ruim:  bool,
	acordar:         proc "c" (), // avisa a interface que há mensagem (pode vir de outra thread)
}

// Os corpos recebidos atravessam threads: são alocados na de leitura e
// liberados na da interface, sempre com este alocador (thread-safe).
alocador_mensagens :: runtime.heap_allocator

// Acima disso a thread de leitura espera a interface consumir a fila.
LIMITE_FILA_ENTRADA :: 128 << 20
TAMANHO_BLOCO_LEITURA :: 64 << 10
ESPERA_ENCERRAMENTO :: 500 * time.Millisecond

iniciar_processo :: proc(comando: []string, pasta: string, acordar: proc "c" ()) -> (servidor: ^Processo_Servidor, erro: os.Error) {
	stdin_leitura, stdin_escrita := os.pipe() or_return
	stdout_leitura, stdout_escrita := os.pipe() or_return
	stderr_leitura, stderr_escrita := os.pipe() or_return

	when ODIN_OS == .Windows {
		// CreatePipe entrega as duas pontas herdáveis; o filho só deve herdar as suas.
		for arquivo in ([3]^os.File{stdin_escrita, stdout_leitura, stderr_leitura}) {
			if !win32.SetHandleInformation(win32.HANDLE(os.fd(arquivo)), win32.HANDLE_FLAG_INHERIT, 0) {
				for ponta in ([6]^os.File{stdin_leitura, stdin_escrita, stdout_leitura, stdout_escrita, stderr_leitura, stderr_escrita}) {
					os.close(ponta)
				}
				return nil, .Permission_Denied
			}
		}
	}
	processo, erro_inicio := os.process_start({
		command     = comando,
		working_dir = pasta,
		stdin       = stdin_leitura,
		stdout      = stdout_escrita,
		stderr      = stderr_escrita,
	})
	// As pontas do filho ficam só com ele: assim o fim do processo vira EOF aqui.
	os.close(stdin_leitura)
	os.close(stdout_escrita)
	os.close(stderr_escrita)
	if erro_inicio != nil {
		os.close(stdin_escrita)
		os.close(stdout_leitura)
		os.close(stderr_leitura)
		return nil, erro_inicio
	}

	servidor = new(Processo_Servidor)
	servidor.processo = processo
	servidor.entrada = stdin_escrita
	servidor.saida = stdout_leitura
	servidor.erros = stderr_leitura
	servidor.acordar = acordar
	servidor.thread_leitura = thread.create_and_start_with_poly_data(servidor, ler_servidor)
	servidor.thread_escrita = thread.create_and_start_with_poly_data(servidor, escrever_servidor)
	servidor.thread_erros = thread.create_and_start_with_poly_data(servidor, esvaziar_erros)
	return servidor, nil
}

enviar :: proc(servidor: ^Processo_Servidor, corpo: []u8) {
	sync.mutex_lock(&servidor.mutex)
	defer sync.mutex_unlock(&servidor.mutex)
	codificar_mensagem(corpo, &servidor.a_enviar)
	sync.cond_signal(&servidor.cond_escrita)
}

// Move as mensagens recebidas para `destino`; quem recebe libera cada corpo
// com alocador_mensagens().
receber :: proc(servidor: ^Processo_Servidor, destino: ^[dynamic][]u8) -> (terminou, protocolo_ruim: bool) {
	sync.mutex_lock(&servidor.mutex)
	defer sync.mutex_unlock(&servidor.mutex)
	append(destino, ..servidor.recebidas[:])
	clear(&servidor.recebidas)
	servidor.bytes_recebidos = 0
	sync.cond_signal(&servidor.cond_leitura)
	return servidor.terminou, servidor.protocolo_ruim
}

// Espera o processo sair por conta própria (depois do "exit"); se não sair, mata.
encerrar_processo :: proc(servidor: ^Processo_Servidor) {
	// process_wait também libera o identificador do processo.
	if _, erro := os.process_wait(servidor.processo, ESPERA_ENCERRAMENTO); erro != nil {
		// Se nem o kill funcionar, o processo já saiu: não há o que fazer.
		_ = os.process_kill(servidor.processo)
		_, _ = os.process_wait(servidor.processo)
	}
	sync.mutex_lock(&servidor.mutex)
	servidor.encerrando = true
	sync.cond_broadcast(&servidor.cond_escrita)
	sync.cond_broadcast(&servidor.cond_leitura)
	sync.mutex_unlock(&servidor.mutex)

	thread.join(servidor.thread_escrita)
	os.close(servidor.entrada)
	thread.join(servidor.thread_leitura)
	thread.join(servidor.thread_erros)
	thread.destroy(servidor.thread_escrita)
	thread.destroy(servidor.thread_leitura)
	thread.destroy(servidor.thread_erros)
	os.close(servidor.saida)
	os.close(servidor.erros)

	for corpo in servidor.recebidas {
		delete(corpo, alocador_mensagens())
	}
	delete(servidor.recebidas)
	delete(servidor.a_enviar)
	free(servidor)
}

@(private)
ler_servidor :: proc(servidor: ^Processo_Servidor) {
	leitor: Leitor_Mensagens
	defer destruir_leitor(&leitor)
	bloco: [TAMANHO_BLOCO_LEITURA]u8
	for {
		lidos, erro := os.read(servidor.saida, bloco[:])
		if lidos <= 0 || erro != nil {
			marcar_fim(servidor, false)
			return
		}
		receber_bytes(&leitor, bloco[:lidos])
		for {
			corpo, resultado := extrair_mensagem(&leitor, alocador_mensagens())
			if resultado == .Incompleta {
				break
			}
			if resultado == .Invalida {
				marcar_fim(servidor, true)
				return
			}
			if !enfileirar_recebida(servidor, corpo) {
				delete(corpo, alocador_mensagens())
				return
			}
		}
	}
}

// Devolve false se o editor está encerrando e a mensagem não interessa mais.
@(private)
enfileirar_recebida :: proc(servidor: ^Processo_Servidor, corpo: []u8) -> bool {
	sync.mutex_lock(&servidor.mutex)
	for servidor.bytes_recebidos > LIMITE_FILA_ENTRADA && !servidor.encerrando {
		sync.cond_wait(&servidor.cond_leitura, &servidor.mutex)
	}
	if servidor.encerrando {
		sync.mutex_unlock(&servidor.mutex)
		return false
	}
	append(&servidor.recebidas, corpo)
	servidor.bytes_recebidos += len(corpo)
	sync.mutex_unlock(&servidor.mutex)
	servidor.acordar()
	return true
}

@(private)
marcar_fim :: proc(servidor: ^Processo_Servidor, protocolo_ruim: bool) {
	sync.mutex_lock(&servidor.mutex)
	servidor.terminou = true
	servidor.protocolo_ruim = protocolo_ruim
	sync.mutex_unlock(&servidor.mutex)
	servidor.acordar()
}

@(private)
escrever_servidor :: proc(servidor: ^Processo_Servidor) {
	pacote := make([dynamic]u8)
	defer delete(pacote)
	for {
		sync.mutex_lock(&servidor.mutex)
		for len(servidor.a_enviar) == 0 && !servidor.encerrando {
			sync.cond_wait(&servidor.cond_escrita, &servidor.mutex)
		}
		if len(servidor.a_enviar) == 0 {
			sync.mutex_unlock(&servidor.mutex)
			return
		}
		// Troca os buffers: o pipe é escrito sem segurar o mutex.
		pacote, servidor.a_enviar = servidor.a_enviar, pacote
		sync.mutex_unlock(&servidor.mutex)

		if _, erro := os.write(servidor.entrada, pacote[:]); erro != nil {
			return // o servidor saiu; a leitura detecta o fim e avisa a interface
		}
		clear(&pacote)
	}
}

// O stderr dos servidores é só registro de depuração; é lido para o pipe não
// encher e descartado.
@(private)
esvaziar_erros :: proc(servidor: ^Processo_Servidor) {
	bloco: [TAMANHO_BLOCO_LEITURA]u8
	for {
		lidos, erro := os.read(servidor.erros, bloco[:])
		if lidos <= 0 || erro != nil {
			return
		}
	}
}
