package interface

import "core:os"
import rl "vendor:raylib"

// Fonte monoespaçada com tabela direta caractere -> glifo. O DrawTextCodepoint
// do raylib procura o glifo numa busca linear a cada caractere, o que custa
// caro numa tela cheia de texto.
Fonte :: struct {
	raylib:       rl.Font,
	glifo_de:     [LIMITE_TABELA_GLIFOS]u16,
	glifo_padrao: u16,
	tamanho:      f32, // em pontos lógicos
	largura:      f32, // avanço de um caractere, em pontos
	altura_linha: f32,
}

// Faixas carregadas no atlas: ASCII, Latin-1, Latin Estendido-A, pontuação
// geral (aspas curvas, travessão, reticências), desenho de caixas e o "●".
FAIXAS_GLIFOS :: [?][2]rune{{0x20, 0x7E}, {0xA0, 0x17F}, {0x2010, 0x2027}, {0x2500, 0x257F}, {0x25CF, 0x25CF}}
LIMITE_TABELA_GLIFOS :: 0x25D0
CARACTERE_SUBSTITUTO :: '?'
FONTE_DO_SISTEMA :: "/System/Library/Fonts/SFNSMono.ttf"
VARIAVEL_FONTE :: "TEXTER_FONTE"

// A fonte vem do disco (não fica embutida no binário). Sem ela, usa a fonte
// padrão do raylib, para o editor continuar utilizável.
carregar_fonte :: proc(tamanho: f32) -> (fonte: Fonte, aviso: string) {
	caminho := os.get_env(VARIAVEL_FONTE, context.temp_allocator)
	if caminho == "" {
		when ODIN_OS == .Windows {
			raiz := os.get_env("WINDIR", context.temp_allocator)
			if raiz == "" {
				raiz = "C:/Windows"
			}
			caminho, _ = os.join_path({raiz, "Fonts", "consola.ttf"}, context.temp_allocator)
		} else {
			caminho = FONTE_DO_SISTEMA
		}
	}
	escala := rl.GetWindowScaleDPI().x

	caracteres: [dynamic]rune
	defer delete(caracteres)
	for faixa in FAIXAS_GLIFOS {
		for caractere in faixa[0] ..= faixa[1] {
			append(&caracteres, caractere)
		}
	}

	dados, erro := os.read_entire_file(caminho, context.allocator)
	if erro == nil {
		fonte.raylib = rl.LoadFontFromMemory(".ttf", raw_data(dados), i32(len(dados)), i32(tamanho * escala), raw_data(caracteres), i32(len(caracteres)))
		delete(dados)
	}
	if erro != nil || fonte.raylib.glyphCount == 0 {
		aviso = "fonte não carregada; usando a padrão (defina TEXTER_FONTE)"
		fonte.raylib = rl.GetFontDefault()
	}
	rl.SetTextureFilter(fonte.raylib.texture, .BILINEAR)

	montar_tabela(&fonte)
	fonte.tamanho = tamanho
	escala_glifo := tamanho / f32(fonte.raylib.baseSize)
	fonte.largura = f32(fonte.raylib.glyphs[glifo(&fonte, 'M')].advanceX) * escala_glifo
	if fonte.largura == 0 {
		fonte.largura = fonte.raylib.recs[glifo(&fonte, 'M')].width * escala_glifo
	}
	fonte.altura_linha = tamanho * FATOR_ALTURA_LINHA
	return
}

descarregar_fonte :: proc(fonte: ^Fonte) {
	if fonte.raylib.texture.id != rl.GetFontDefault().texture.id {
		rl.UnloadFont(fonte.raylib)
	}
}

glifo :: proc(fonte: ^Fonte, caractere: rune) -> u16 {
	if caractere >= 0 && caractere < LIMITE_TABELA_GLIFOS {
		return fonte.glifo_de[caractere]
	}
	return fonte.glifo_padrao
}

// Mesmo cálculo do DrawTextCodepoint do raylib, com o glifo já resolvido.
desenhar_caractere :: proc(fonte: ^Fonte, caractere: rune, posicao: rl.Vector2, cor: rl.Color) {
	indice := glifo(fonte, caractere)
	info := fonte.raylib.glyphs[indice]
	recorte := fonte.raylib.recs[indice]
	escala := fonte.tamanho / f32(fonte.raylib.baseSize)
	margem := f32(fonte.raylib.glyphPadding)
	origem := rl.Rectangle{recorte.x - margem, recorte.y - margem, recorte.width + 2 * margem, recorte.height + 2 * margem}
	destino := rl.Rectangle{
		posicao.x + (f32(info.offsetX) - margem) * escala,
		posicao.y + (f32(info.offsetY) - margem) * escala,
		origem.width * escala,
		origem.height * escala,
	}
	rl.DrawTexturePro(fonte.raylib.texture, origem, destino, {}, 0, cor)
}

// Desenha um texto curto da interface (barra de status, avisos); devolve o x final.
desenhar_texto :: proc(fonte: ^Fonte, texto: string, posicao: rl.Vector2, cor: rl.Color) -> f32 {
	x := posicao.x
	for caractere in texto {
		if caractere != ' ' {
			desenhar_caractere(fonte, caractere, {x, posicao.y}, cor)
		}
		x += fonte.largura
	}
	return x
}

@(private)
montar_tabela :: proc(fonte: ^Fonte) {
	fonte.glifo_padrao = 0
	for i in 0 ..< int(fonte.raylib.glyphCount) {
		if fonte.raylib.glyphs[i].value == CARACTERE_SUBSTITUTO {
			fonte.glifo_padrao = u16(i)
		}
	}
	for &indice in fonte.glifo_de {
		indice = fonte.glifo_padrao
	}
	for i in 0 ..< int(fonte.raylib.glyphCount) {
		valor := fonte.raylib.glyphs[i].value
		if valor >= 0 && valor < LIMITE_TABELA_GLIFOS {
			fonte.glifo_de[valor] = u16(i)
		}
	}
}
