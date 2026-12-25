package arquivos

import "core:os"
import "core:strings"

SUBPASTA_DADOS :: "texter"
NOME_PREFERENCIAS :: "preferencias.txt"
CHAVE_COMPLETAR_AUTOMATICO :: "completar_automatico"
VALOR_LIGADO :: "sim"
VALOR_DESLIGADO :: "nao"

Preferencias :: struct {
	completar_automatico: bool,
}

PREFERENCIAS_PADRAO :: Preferencias{completar_automatico = true}

caminho_preferencias :: proc(alocador := context.allocator) -> (caminho: string, erro: Erro) {
	dados := os.user_data_dir(context.temp_allocator) or_return
	return juntar_caminho({dados, SUBPASTA_DADOS, NOME_PREFERENCIAS}, alocador)
}

// Sem o arquivo, valem as preferências padrão.
ler_preferencias :: proc(caminho: string) -> (preferencias: Preferencias, erro: Erro) {
	conteudo, erro_leitura := os.read_entire_file(caminho, context.temp_allocator)
	if erro_leitura == .Not_Exist {
		return PREFERENCIAS_PADRAO, nil
	}
	if erro_leitura != nil {
		return PREFERENCIAS_PADRAO, erro_leitura
	}
	return interpretar_preferencias(string(conteudo)), nil
}

gravar_preferencias :: proc(caminho: string, preferencias: Preferencias) -> Erro {
	pasta := os.dir(caminho)
	if !os.exists(pasta) {
		os.make_directory_all(pasta) or_return
	}
	valor := preferencias.completar_automatico ? VALOR_LIGADO : VALOR_DESLIGADO
	texto := strings.concatenate({CHAVE_COMPLETAR_AUTOMATICO, "=", valor, "\n"}, context.temp_allocator)
	_, erro := salvar_atomico(caminho, transmute([]u8)texto)
	return erro
}

// Uma preferência por linha, "chave=valor". O que não for reconhecido fica no padrão.
@(private)
interpretar_preferencias :: proc(texto: string) -> Preferencias {
	preferencias := PREFERENCIAS_PADRAO
	resto := texto
	for linha in strings.split_lines_iterator(&resto) {
		chave, _, valor := strings.partition(linha, "=")
		if strings.trim_space(chave) != CHAVE_COMPLETAR_AUTOMATICO {
			continue
		}
		switch strings.trim_space(valor) {
		case VALOR_LIGADO:
			preferencias.completar_automatico = true
		case VALOR_DESLIGADO:
			preferencias.completar_automatico = false
		}
	}
	return preferencias
}
