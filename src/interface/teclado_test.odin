package interface

import "core:testing"

@(test)
testar_acento_solto_para_ascii :: proc(t: ^testing.T) {
	testing.expect_value(t, acento_solto_para_ascii('\u02C6'), '^')
	testing.expect_value(t, acento_solto_para_ascii('\u02DC'), '~')
	testing.expect_value(t, acento_solto_para_ascii('â'), 'â')
	testing.expect_value(t, acento_solto_para_ascii('"'), '"')
}
