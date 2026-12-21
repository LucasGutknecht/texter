package arquivos

import "core:log"
import "core:os"

NOME_REGISTRO :: "texter.log"
// Acima disso o registro recomeça vazio na abertura, para não crescer sem fim.
TAMANHO_MAXIMO_REGISTRO :: 1 << 20

// Abre ~/Library/Logs/texter.log (ou o equivalente do sistema). Sem ele, o
// editor funciona do mesmo jeito: só perde o histórico de erros.
abrir_registro :: proc() -> (registrador: log.Logger, erro: Erro) {
	pasta := os.user_log_dir(context.temp_allocator) or_return
	caminho := juntar_caminho({pasta, NOME_REGISTRO}, context.temp_allocator) or_return
	flags := os.File_Flags{.Write, .Create, .Append}
	if info, erro_info := os.stat(caminho, context.temp_allocator); erro_info == nil && info.size > TAMANHO_MAXIMO_REGISTRO {
		flags = {.Write, .Create, .Trunc}
	}
	arquivo := os.open(caminho, flags, {.Read_User, .Write_User}) or_return
	return log.create_file_logger(arquivo, .Info, {.Level, .Date, .Time}), nil
}
