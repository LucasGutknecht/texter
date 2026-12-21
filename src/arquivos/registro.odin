package arquivos

import "base:runtime"
import "core:os"
import "core:strings"
import "core:time"

NOME_REGISTRO :: "texter.log"
// Acima disso o registro recomeça vazio na abertura, para não crescer sem fim.
TAMANHO_MAXIMO_REGISTRO :: 1 << 20
NIVEL_MINIMO_REGISTRO :: runtime.Logger_Level.Info
TAMANHO_MAXIMO_LINHA_REGISTRO :: 2048

// Abre ~/Library/Logs/texter.log (ou o equivalente do sistema). Sem ele, o
// editor funciona do mesmo jeito: só perde o histórico de erros.
// O registrador é próprio, e não o de core:log, porque aquele traz o core:fmt
// (e, com ele, reflect) para o binário: cerca de 165 KB.
abrir_registro :: proc() -> (registrador: runtime.Logger, erro: Erro) {
	pasta := os.user_log_dir(context.temp_allocator) or_return
	caminho := juntar_caminho({pasta, NOME_REGISTRO}, context.temp_allocator) or_return
	flags := os.File_Flags{.Write, .Create, .Append}
	if info, erro_info := os.stat(caminho, context.temp_allocator); erro_info == nil && info.size > TAMANHO_MAXIMO_REGISTRO {
		flags = {.Write, .Create, .Trunc}
	}
	arquivo := os.open(caminho, flags, {.Read_User, .Write_User}) or_return
	return {procedure = gravar_no_registro, data = arquivo, lowest_level = NIVEL_MINIMO_REGISTRO}, nil
}

fechar_registro :: proc(registrador: runtime.Logger) {
	os.close((^os.File)(registrador.data))
}

// Mesmo formato do core:log: "[INFO ] --- [2026-12-21 15:05:01] texto".
@(private)
gravar_no_registro :: proc(dados: rawptr, nivel: runtime.Logger_Level, texto: string, _: runtime.Logger_Options, _ := #caller_location) {
	espaco: [TAMANHO_MAXIMO_LINHA_REGISTRO]u8
	// O último byte fica reservado para a quebra de linha, que entra mesmo
	// quando o texto é cortado.
	linha := strings.builder_from_bytes(espaco[:len(espaco) - 1])
	strings.write_string(&linha, cabecalho_do_nivel(nivel))
	escrever_data_hora(&linha, time.now())
	strings.write_string(&linha, texto)
	tamanho := len(linha.buf)
	espaco[tamanho] = '\n'
	// Uma só escrita por linha, para uma linha nunca sair partida no arquivo.
	os.write((^os.File)(dados), espaco[:tamanho + 1])
}

@(private)
cabecalho_do_nivel :: proc(nivel: runtime.Logger_Level) -> string {
	switch {
	case nivel < .Info:
		return "[DEBUG] --- "
	case nivel < .Warning:
		return "[INFO ] --- "
	case nivel < .Error:
		return "[WARN ] --- "
	case nivel < .Fatal:
		return "[ERROR] --- "
	}
	return "[FATAL] --- "
}

@(private)
escrever_data_hora :: proc(linha: ^strings.Builder, instante: time.Time) {
	ano, mes, dia := time.date(instante)
	hora, minuto, segundo := time.clock(instante)
	strings.write_byte(linha, '[')
	strings.write_int(linha, ano)
	strings.write_byte(linha, '-')
	escrever_dois_digitos(linha, int(mes))
	strings.write_byte(linha, '-')
	escrever_dois_digitos(linha, dia)
	strings.write_byte(linha, ' ')
	escrever_dois_digitos(linha, hora)
	strings.write_byte(linha, ':')
	escrever_dois_digitos(linha, minuto)
	strings.write_byte(linha, ':')
	escrever_dois_digitos(linha, segundo)
	strings.write_string(linha, "] ")
}

@(private)
escrever_dois_digitos :: proc(linha: ^strings.Builder, valor: int) {
	if valor < 10 {
		strings.write_byte(linha, '0')
	}
	strings.write_int(linha, valor)
}
