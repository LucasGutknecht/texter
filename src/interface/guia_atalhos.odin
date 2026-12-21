package interface

import "../editor"

NOME_GUIA_ATALHOS :: "*atalhos*"

// Embutido no binário: o guia não depende de um arquivo instalado ao lado.
TEXTO_GUIA_ATALHOS :: #load("guia_atalhos.txt", string)

// Abre o guia numa aba somente leitura, como o *Help* do Emacs; se já está
// aberto, só vai para a aba dele.
abrir_guia_atalhos :: proc(app: ^Aplicacao) {
	for aba, i in app.abas {
		if aba.eh_guia_atalhos {
			app.atual = i
			return
		}
	}
	texto := TEXTO_GUIA_ATALHOS
	documento, erro := editor.criar_documento(transmute([]u8)texto)
	if erro != nil {
		avisar(app, "memória insuficiente para abrir o guia de atalhos")
		return
	}
	documento.somente_leitura = true
	aba := nova_aba(app)
	editor.destruir_documento(&aba.documento)
	aba.documento = documento
	aba.eh_guia_atalhos = true
}
