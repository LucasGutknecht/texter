package interface

import rl "vendor:raylib"

import "../editor"

TAMANHO_FONTE :: 15
FATOR_ALTURA_LINHA :: 1.45
MARGEM_TEXTO :: 8 // espaço entre a numeração e o texto, em pontos
MARGEM_NUMERACAO :: 12
LARGURA_CURSOR :: 2
FILEIRAS_FOLGA_ROLAGEM :: 2 // fileiras visíveis mantidas entre o cursor e a borda
VELOCIDADE_ROLAGEM :: 3 // fileiras por "clique" da roda do mouse

LARGURA_JANELA_INICIAL :: 1100
ALTURA_JANELA_INICIAL :: 750

COR_FUNDO :: rl.Color{30, 31, 36, 255}
COR_TEXTO :: rl.Color{216, 218, 224, 255}
COR_NUMERACAO :: rl.Color{92, 96, 108, 255}
COR_NUMERACAO_ATUAL :: rl.Color{170, 174, 186, 255}
COR_FUNDO_NUMERACAO :: rl.Color{30, 31, 36, 255}
COR_LINHA_ATUAL :: rl.Color{38, 40, 47, 255}
COR_SELECAO :: rl.Color{55, 77, 120, 255}
COR_CURSOR :: rl.Color{240, 190, 90, 255}
COR_BYTE_INVALIDO :: rl.Color{230, 90, 90, 255}
COR_FUNDO_STATUS :: rl.Color{22, 23, 27, 255}
COR_TEXTO_STATUS :: rl.Color{160, 164, 176, 255}
COR_AVISO :: rl.Color{240, 190, 90, 255}
COR_FUNDO_CONFIRMACAO :: rl.Color{90, 60, 20, 255}

COR_PALAVRA_CHAVE :: rl.Color{198, 120, 221, 255}
COR_TIPO :: rl.Color{86, 182, 194, 255}
COR_TEXTO_LITERAL :: rl.Color{152, 195, 121, 255}
COR_NUMERO :: rl.Color{209, 154, 102, 255}
COR_COMENTARIO :: rl.Color{106, 115, 125, 255}
COR_DIRETIVA :: rl.Color{224, 108, 117, 255}
COR_CHAMADA :: rl.Color{97, 175, 239, 255}

ORCAMENTO_LINHAS_REALCE :: 20_000 // linhas tokenizadas por quadro, no máximo
ORCAMENTO_BYTES_CONTAGEM :: 128 << 10 // lidos por quadro para contar as palavras: cerca de 1 ms
ALCANCE_LINHAS_PAR :: 5_000 // distância máxima entre os agrupadores de um par realçado

cor_do_token :: proc(tipo: editor.Tipo_Token) -> rl.Color {
	switch tipo {
	case .Texto:          return COR_TEXTO
	case .Palavra_Chave:  return COR_PALAVRA_CHAVE
	case .Tipo:           return COR_TIPO
	case .Texto_Literal:  return COR_TEXTO_LITERAL
	case .Numero:         return COR_NUMERO
	case .Comentario:     return COR_COMENTARIO
	case .Diretiva:       return COR_DIRETIVA
	case .Chamada:        return COR_CHAMADA
	}
	return COR_TEXTO
}

COR_FUNDO_ABAS :: rl.Color{22, 23, 27, 255}
COR_FUNDO_ENTRADA :: rl.Color{38, 40, 47, 255}
COR_FUNDO_POPUP :: rl.Color{44, 47, 56, 255}
COR_OCORRENCIA :: rl.Color{90, 80, 40, 255}
COR_PAR_AGRUPADORES :: rl.Color{82, 88, 108, 255}
