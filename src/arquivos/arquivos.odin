// Leitura e gravação segura de arquivos no disco.
package arquivos

import "base:runtime"
import "core:bytes"
import "core:io"
import "core:os"
import "core:strings"
when ODIN_OS != .Windows {
	import "core:sys/posix"
}
import "core:time"

Erro_Arquivo :: enum u8 {
	Nenhum,
	Grande_Demais,
	Nao_Eh_Arquivo,
	Mudou_Durante_Leitura,
	Diario_Invalido,
}

Erro :: union #shared_nil {
	os.Error,
	Erro_Arquivo,
}

// O que se sabe do arquivo no disco, para detectar alteração externa.
Info_Disco :: struct {
	tamanho:       i64,
	modificado_em: time.Time,
	permissoes:    os.Permissions,
}

// O conteúdo fica em dados[:tamanho]; o resto da alocação é folga, para o
// buffer de lacuna adotar a memória sem copiar o arquivo.
Arquivo_Lido :: struct {
	dados:   []u8,
	tamanho: int,
	info:    Info_Disco,
	binario: bool,
}

BYTES_INSPECIONADOS_BINARIO :: 8192
PERMISSOES_ARQUIVO_NOVO :: os.Permissions_Read_All + {.Write_User}
PADRAO_TEMPORARIO :: ".texter-*.tmp"

mensagem_erro :: proc(erro: Erro) -> string {
	switch valor in erro {
	case os.Error:
		return os.error_string(valor)
	case Erro_Arquivo:
		switch valor {
		case .Nenhum:         return ""
		case .Grande_Demais:  return "arquivo maior que o limite do editor"
		case .Nao_Eh_Arquivo: return "não é um arquivo comum"
		case .Mudou_Durante_Leitura: return "o arquivo mudou de tamanho durante a leitura"
		case .Diario_Invalido: return "diário de recuperação ilegível"
		}
	}
	return ""
}

nao_existe :: proc(erro: Erro) -> bool {
	erro_os, eh_os := erro.(os.Error)
	return eh_os && erro_os == .Not_Exist
}

// `folga` diz quantos bytes livres reservar além do conteúdo, dado o tamanho.
ler_arquivo :: proc(caminho: string, tamanho_maximo: i64, folga: proc(tamanho: int) -> int, alocador := context.allocator) -> (lido: Arquivo_Lido, erro: Erro) {
	arquivo := os.open(caminho) or_return
	defer os.close(arquivo)
	estado := os.fstat(arquivo, context.temp_allocator) or_return
	lido.info = info_de(estado) or_return
	if lido.info.tamanho > tamanho_maximo {
		return lido, .Grande_Demais
	}

	lido.tamanho = int(lido.info.tamanho)
	erro_memoria: runtime.Allocator_Error
	lido.dados, erro_memoria = make([]u8, lido.tamanho + max(folga(lido.tamanho), 1), alocador)
	if erro_memoria != nil {
		return {}, os.Error(erro_memoria)
	}
	// Pede um byte a mais do que o tamanho informado: se vier, o arquivo cresceu
	// depois do fstat e o conteúdo lido estaria truncado.
	lidos, erro_leitura := os.read_full(arquivo, lido.dados[:lido.tamanho + 1])
	if erro_leitura != nil && erro_leitura != io.Error.EOF && erro_leitura != io.Error.Unexpected_EOF {
		delete(lido.dados, alocador)
		return {}, erro_leitura
	}
	if lidos != lido.tamanho {
		delete(lido.dados, alocador)
		return {}, .Mudou_Durante_Leitura
	}
	amostra := lido.dados[:min(lido.tamanho, BYTES_INSPECIONADOS_BINARIO)]
	lido.binario = bytes.index_byte(amostra, 0) >= 0
	return
}

info_disco :: proc(caminho: string) -> (info: Info_Disco, erro: Erro) {
	estado := os.stat(caminho, context.temp_allocator) or_return
	return info_de(estado)
}

@(private)
info_de :: proc(estado: os.File_Info) -> (info: Info_Disco, erro: Erro) {
	if estado.type != .Regular {
		return info, .Nao_Eh_Arquivo
	}
	return {tamanho = estado.size, modificado_em = estado.modification_time, permissoes = estado.mode}, nil
}

// Grava as partes num temporário da mesma pasta, força para o disco e só então
// troca o original por ele (rename é atômico). Se algo falhar no meio, o
// original fica intacto. Links simbólicos são seguidos, para gravar no alvo.
salvar_atomico :: proc(caminho: string, partes: ..[]u8) -> (info: Info_Disco, erro: Erro) {
	destino := resolver_link(caminho)
	permissoes := PERMISSOES_ARQUIVO_NOVO
	if atual, erro_info := info_disco(destino); erro_info == nil {
		permissoes = atual.permissoes
	}

	temporario := os.create_temp_file(os.dir(destino), PADRAO_TEMPORARIO) or_return
	nome_temporario := strings.clone(os.name(temporario), context.temp_allocator)
	erro_gravacao := gravar_e_fechar(temporario, permissoes, partes)
	if erro_gravacao == nil {
		erro_gravacao = os.rename(nome_temporario, destino)
	}
	if erro_gravacao != nil {
		os.remove(nome_temporario)
		return info, erro_gravacao
	}
	sincronizar_pasta(os.dir(destino))
	return info_disco(destino)
}

// Caminho real, sem links; se o arquivo ainda não existe, o próprio caminho.
resolver_link :: proc(caminho: string) -> string {
	when ODIN_OS == .Windows {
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
	} else {
		caminho_c := strings.clone_to_cstring(caminho, context.temp_allocator)
		resolvido: [posix.PATH_MAX]u8
		if posix.realpath(caminho_c, raw_data(resolvido[:])) == nil {
			return caminho
		}
		return strings.clone_from_cstring(cstring(raw_data(resolvido[:])), context.temp_allocator)
	}
}

// Como os.get_absolute_path, mas aceita um arquivo que ainda não existe (o
// realpath recusa): resolve a pasta, que precisa existir, e junta o nome. Assim
// o arquivo novo já tem o caminho canônico que terá depois de salvo, e a busca
// por aba já aberta com esse caminho continua valendo.
caminho_absoluto :: proc(caminho: string, alocador := context.allocator) -> (absoluto: string, erro: os.Error) {
	when ODIN_OS == .Windows {
		completo := os.get_absolute_path(caminho, context.temp_allocator) or_return
		if !os.exists(completo) && !os.is_dir(os.dir(completo)) {
			return "", .Not_Exist
		}
		return strings.clone(completo, alocador), nil
	}
	absoluto, erro = os.get_absolute_path(caminho, alocador)
	if erro != .Not_Exist {
		return
	}
	pasta, nome := os.split_path(caminho)
	pasta_absoluta := os.get_absolute_path(pasta, context.temp_allocator) or_return
	juntado, erro_juntar := os.join_path({pasta_absoluta, nome}, alocador)
	return juntado, erro_juntar
}

@(private)
gravar_e_fechar :: proc(arquivo: ^os.File, permissoes: os.Permissions, partes: [][]u8) -> (erro: os.Error) {
	defer {
		erro_fechar := os.close(arquivo)
		if erro == nil {
			erro = erro_fechar
		}
	}
	for parte in partes {
		_ = os.write(arquivo, parte) or_return
	}
	// No Windows, as permissões ACL são herdadas da pasta e não são POSIX.
	// A troca de um arquivo somente leitura continua sujeita às regras do Windows.
	when ODIN_OS != .Windows {
		os.fchange_mode(arquivo, permissoes) or_return
	}
	return sincronizar_com_disco(arquivo)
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

// Garante que a troca de nome também chegou ao disco. Falhar aqui não
// compromete o arquivo já gravado, por isso o erro não é propagado.
@(private)
sincronizar_pasta :: proc(pasta: string) {
	diretorio, erro := os.open(pasta)
	if erro != nil {
		return
	}
	os.sync(diretorio)
	os.close(diretorio)
}
