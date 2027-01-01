package lsp

import "core:testing"

@(test)
testar_uri_ida_e_volta :: proc(t: ^testing.T) {
	caminho := "/Users/zé/meu projeto/ação#1.odin"
	uri := uri_de_caminho(caminho)
	testing.expect_value(t, uri, "file:///Users/z%C3%A9/meu%20projeto/a%C3%A7%C3%A3o%231.odin")
	volta, ok := caminho_de_uri(uri)
	testing.expect(t, ok)
	testing.expect_value(t, volta, caminho)

	_, ok = caminho_de_uri("https://exemplo.com/x")
	testing.expect(t, !ok)
	_, ok = caminho_de_uri("file:///x%2")
	testing.expect(t, !ok)
}

when ODIN_OS == .Windows {
	@(test)
	testar_uri_windows :: proc(t: ^testing.T) {
		uri := uri_de_caminho(`C:\Users\zé\meu projeto\a#1.odin`)
		testing.expect_value(t, uri, "file:///C:/Users/z%C3%A9/meu%20projeto/a%231.odin")
		volta, ok := caminho_de_uri(uri)
		testing.expect(t, ok)
		testing.expect_value(t, volta, "C:/Users/zé/meu projeto/a#1.odin")
		testing.expect_value(t, uri_de_caminho(`\\server\share\a.odin`), "file://server/share/a.odin")
		volta, ok = caminho_de_uri("file://server/share/a.odin")
		testing.expect(t, ok)
		testing.expect_value(t, volta, "//server/share/a.odin")
	}
}
