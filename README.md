# texter

Editor de texto para programação, escrito em [Odin](https://odin-lang.org) com
[raylib](https://www.raylib.com). Pequeno (o binário de produção tem cerca de
450 KB), rápido e sem perder texto: tem abas, busca incremental, realce de
sintaxe, cliente LSP e diário de recuperação de queda.

![Abas e realce de sintaxe](docs/capturas/abas.png)

## Recursos

- **Buffer de lacuna** com índice de linhas: abre um arquivo de 1 milhão de
  linhas em menos de 300 ms, e cada tecla digitada no meio dele custa menos de
  1 ms (há um teste que mede isso).
- **Abas**: várias abertas ao mesmo tempo, com marca (●) nas que têm alterações
  não salvas. Também é possível arrastar arquivos para a janela.
- **Abrir arquivos como no Emacs**: `Cmd+O` e "salvar como" listam a pasta
  digitada e filtram pelo trecho depois da última `/`. `Tab` completa, `Enter`
  abre (numa pasta, entra nela), `Ctrl+J` usa o texto como está, e `//` e `~/`
  levam à raiz e à pasta pessoal.
- **Visão de pasta como o dired do Emacs** (`Cmd+D`): a pasta numa aba, no
  formato do `ls -lh`, com teclas para abrir, criar, renomear, copiar e apagar
  o que está sob o cursor.
- **Busca incremental**, que realça todas as ocorrências enquanto você digita.
- **Substituir o trecho selecionado**, uma ocorrência de cada vez ou todas do
  arquivo. Trocar todas é um passo só de desfazer.
- **Linhas longas dobradas**: a linha que chega à borda da janela continua na
  fileira de baixo, dobrada entre palavras e com a mesma indentação. Só a tela
  muda: o arquivo não ganha quebras, e a numeração segue as linhas dele.
- **Realce de sintaxe** para Odin, C/C++/Objective-C, Go, JavaScript/TypeScript,
  Python e PHP.
- **Contador de palavras** na barra inferior, em arquivos Markdown e LaTeX. Conta
  só o que se lê, sem comandos, fórmulas, comentários nem blocos de código.
- **Par de parênteses, colchetes e chaves** realçado quando o cursor encosta em
  um deles. Os que estão em strings e comentários não contam, e a busca pelo par
  vai até 5.000 linhas de distância.
- **Servidor de linguagem (LSP)**: completar, documentação do símbolo, ir para a
  definição e diagnósticos sublinhados no texto. Hoje vem configurado o `ols`,
  para Odin. Se o servidor cair, ele é reiniciado até 3 vezes, com espera
  crescente; depois disso, o editor segue sem ele.
- **Não perde texto**:
  - cada aba com alterações não salvas mantém um diário em disco, e depois de
    uma queda o editor reabre o texto ao iniciar;
  - o arquivo é gravado num temporário e trocado pelo original de forma
    atômica;
  - se o arquivo mudou no disco, o editor recarrega a aba ou, se ela tiver
    alterações, pergunta o que fazer antes de sobrescrever.
- **Leve em repouso**: só redesenha quando chega um evento (tecla, mouse ou
  resposta do servidor de linguagem). Parado, não gasta CPU.
- **Guia de atalhos** embutido, somente leitura (`Ctrl+H`).

| Busca incremental | Completar pelo LSP |
| --- | --- |
| ![Busca](docs/capturas/busca.png) | ![Completar](docs/capturas/completar.png) |

| Documentação do símbolo (`Cmd+K`) | Guia de atalhos (`Ctrl+H`) |
| --- | --- |
| ![Documentação](docs/capturas/documentacao.png) | ![Guia de atalhos](docs/capturas/guia-atalhos.png) |

## Requisitos

- **macOS**. O editor usa a fonte do sistema (`SFNSMono.ttf`) e o Cocoa para
  acordar a interface quando o servidor de linguagem responde.
- **Compilador Odin**, versão `dev-2026-12` ou mais nova. O raylib vem junto
  com o Odin (`vendor:raylib`); não é preciso instalar mais nada. O primeiro
  build de produção baixa o código do raylib (cerca de 3 MB) para compilar uma
  versão menor dele; os seguintes não usam a internet.
- **[ols](https://github.com/DanielGavin/ols)** no `PATH` (opcional), para os
  recursos de LSP em arquivos Odin. Sem ele, o editor funciona normalmente, só
  sem completar, documentação e diagnósticos.
- **[Universal Ctags](https://ctags.io)** e
  **[ag](https://github.com/ggreer/the_silver_searcher)** (opcionais), para ir
  à definição e buscar referências sem servidor de linguagem:
  `brew install universal-ctags the_silver_searcher`.

## Compilar e instalar

```sh
./build.sh            # desenvolvimento: bin/texter-debug, com símbolos de depuração
./build.sh release    # produção, otimizado para tamanho: bin/texter
./build.sh app        # produção empacotada com ícone: bin/texter.app
./build.sh instalar   # o mesmo que app, copiado para /Applications
```

Com `instalar`, o texter aparece no Launchpad, no Spotlight e no Raycast.

## Uso

```sh
bin/texter                       # abre uma aba vazia
bin/texter main.odin util.odin   # abre cada arquivo numa aba
```

O `texter.app` instalado abre com uma aba vazia; daí, use `Cmd+O` ou arraste
os arquivos para a janela.

Comece por `Ctrl+H`, que abre o guia com todos os atalhos. No macOS, os atalhos
usam `Cmd`; nos demais sistemas, `Ctrl` no lugar de `Cmd`. Os principais:

| Atalho | Ação |
| --- | --- |
| `Cmd+O` / `Cmd+N` | abrir arquivo / nova aba |
| `Cmd+D` | ver a pasta do arquivo atual |
| `Cmd+S` / `Cmd+Shift+S` | salvar / salvar como |
| `Cmd+W` | fechar a aba |
| `Cmd+1` … `Cmd+9` | ir para a aba 1 a 9 |
| `Cmd+Z` / `Cmd+Shift+Z` | desfazer / refazer |
| `Cmd+C` / `Cmd+X` | copiar / recortar (sem seleção, a linha inteira) |
| `Cmd+F`, `Cmd+G`, `Cmd+Shift+G` | buscar, próxima e anterior ocorrência |
| `Cmd+Alt+F` | substituir o trecho selecionado |
| `Cmd+I` ou `Ctrl+Espaço` | completar (LSP) |
| `Cmd+Shift+I` | ligar ou desligar o completar automático |
| `Cmd+K` | documentação do símbolo sob o cursor (LSP) |
| `F12` ou `Cmd+clique` | ir para a definição (LSP; sem ele, ctags) |
| `Shift+F12` | referências (ag) |
| `Ctrl+H` | guia de atalhos |
| `F1` | mostrar ou esconder o tempo de quadro |

### Completar

Com o completar automático ligado (o padrão), a lista aparece enquanto você
digita uma palavra ou depois de um gatilho do servidor, como o `.`. Desligado,
ela só aparece com `Cmd+I`. `Cmd+Shift+I` alterna entre os dois, e a escolha
vale também para as próximas vezes que o texter abrir.

A lista traz primeiro os nomes que começam pelo que foi digitado e depois os que
só o contêm. `Tab` aceita o escolhido. `Enter` também, menos quando a palavra já
está completa ou quando a lista se abriu sozinha e você ainda não digitou nem
escolheu nada com as setas: aí ele quebra a linha. Se o `Cmd+I` não achar nada,
um aviso aparece junto do cursor.

### Substituir

`Cmd+Alt+F` substitui o trecho selecionado no arquivo aberto; sem seleção, a
palavra sob o cursor. As ocorrências ficam realçadas, e a barra inferior pede o
texto novo e mostra quantas são.

| Tecla | Ação |
| --- | --- |
| `Enter` | trocar só a ocorrência selecionada e ir para a próxima |
| `Cmd+G` / `Cmd+Shift+G` | ir para a próxima / anterior sem trocar |
| `Cmd+Enter` | trocar todas, num passo só de desfazer |
| `Esc` | fechar a barra |

Vale a grafia exata, também dentro de outras palavras: `nome` não casa com
`Nome`, mas casa com `renomear`. Com o campo vazio, as ocorrências são apagadas.
O `Enter` para no fim do texto, para nunca trocar de novo o que já foi trocado;
dali, `Cmd+G` volta ao começo.

### Contagem de palavras

Num arquivo `.md` ou `.tex`, a barra inferior mostra quantas palavras ele tem.
Palavra é o que fica entre espaços e tem pelo menos uma letra ou algarismo:
`guarda-chuva` é uma, e um travessão solto não é nenhuma. Títulos, notas,
legendas, tabelas e o código no meio da frase contam. Ficam de fora:

- nos dois formatos, os comentários e os blocos de código;
- no Markdown, o cabeçalho YAML, as tags HTML e os números das listas;
- no LaTeX, os comandos, as fórmulas, a bibliografia e tudo o que vem antes de
  `\begin{document}`.

A conta é só do arquivo aberto: os de `\input` e `\include` não são somados.

### Abrir e salvar como

`Cmd+O` e `Cmd+Shift+S` funcionam como o find-file do Emacs. A barra inferior
começa com a pasta do arquivo atual e, acima dela, lista as entradas dessa
pasta. O que você digita depois da última `/` filtra a lista, sem diferenciar
maiúsculas: primeiro os nomes que começam pelo trecho, depois os que só o
contêm. Arquivos ocultos aparecem quando o trecho começa com `.`.

| Tecla | Ação |
| --- | --- |
| `Cima` / `Baixo` (ou `Ctrl+P` / `Ctrl+N`) | escolher na lista |
| `Tab` | completar com o escolhido |
| `Enter` | abrir o escolhido; numa pasta, entrar nela |
| `Ctrl+J` | usar o texto como está (para criar um arquivo novo; numa pasta, abre a visão da pasta) |
| `Backspace` logo após `/` | subir uma pasta |
| `//` / `~/` | ir para a raiz / para a pasta pessoal |
| `Esc` | fechar a barra |

Se o nome que você quer criar também casa com um arquivo existente, o `Enter`
abriria esse arquivo: use `Ctrl+J`. Em "salvar como", escolher um arquivo que
já existe pede confirmação antes de sobrescrever.

### Visão de pasta

`Cmd+D` abre numa aba a pasta do arquivo atual, como o dired do Emacs, com o
cursor no arquivo de onde você veio. Cada linha segue o formato do `ls -lh`
(tipo e permissões, links, dono, grupo, tamanho, data e nome; um link mostra
também o alvo). Também se chega a ela pelo `Cmd+O`, com `Ctrl+J` numa pasta.
As setas movem o cursor, e as teclas agem sobre a linha em que ele está:

| Tecla | Ação |
| --- | --- |
| `Enter` | abrir o arquivo numa aba ou entrar na pasta |
| `^` ou `Backspace` | subir uma pasta |
| `+` | criar uma pasta |
| `N` | criar um arquivo vazio e abri-lo |
| `R` | renomear ou mover |
| `C` | copiar (só arquivos) |
| `D` | apagar para sempre, depois de confirmar com `S` |
| `g` | reler a pasta |
| `/` | filtrar pelo nome enquanto digita; `Cima` e `Baixo` andam pelo que sobrou, `Enter` abre a entrada escolhida (o filtro continua) e `Esc` o limpa |

Renomear e copiar pedem o destino na barra inferior, com a mesma lista de
arquivos do `Cmd+O`; ali o `Enter` usa o texto digitado e o `Tab` completa.
Nunca sobrescrevem: se o destino existe, avisam e não fazem nada, e um destino
que é pasta recebe o arquivo dentro dela, como o `mv` e o `cp`. Apagar uma
pasta apaga tudo o que há dentro dela; apagar um link apaga só o link.

Os nomes de pasta aparecem coloridos. O filtro do `/` vale só para essa pasta
e aparece no cabeçalho; ele continua ao reler com `g` e some ao trocar de pasta.

### Definição e referências sem servidor de linguagem

- **Definição (`F12`, `Cmd+clique`)**: sem servidor de linguagem para a aba, ou
  quando ele não acha a definição, o editor procura a palavra sob o cursor no
  arquivo `tags` mais próximo, subindo a partir da pasta do arquivo. Gere-o com
  `ctags -R` na raiz do projeto ([Universal Ctags](https://ctags.io)). O
  Universal Ctags não conhece Odin; neste repositório, `.ctags.d/odin.ctags`
  ensina procs, tipos e constantes, e pode ser copiado para outros projetos. Uma
  definição só abre direto; várias vão para a lista de resultados.
- **Referências (`Shift+F12`)**: o [ag](https://github.com/ggreer/the_silver_searcher)
  procura a palavra inteira, com a mesma grafia, na raiz do projeto, e respeita
  o `.gitignore`. A busca roda em segundo plano, sem travar o editor.

Os resultados abrem na aba `*locais*`, uma linha por resultado
(`caminho:linha:coluna: texto`); `Enter` abre o local da linha do cursor. O
editor procura o `ag` e o `ctags` no `PATH` e também em `/opt/homebrew/bin` e
`/usr/local/bin`, que o macOS não põe no `PATH` de um app aberto pelo Finder.
Para os servidores de linguagem, um texter aberto assim lê uma vez o `PATH` do
seu shell (o do `~/.zshrc`), ao abrir o primeiro arquivo que precise de um.

Ao fechar uma aba ou sair com alterações não salvas, a barra inferior pergunta
o que fazer: `S` salva, `D` descarta e `Esc` cancela.

## Configuração

| O quê | Como |
| --- | --- |
| Fonte | variável de ambiente `TEXTER_FONTE` com o caminho de um `.ttf` monoespaçado. Sem ela, usa `/System/Library/Fonts/SFNSMono.ttf`. |
| Completar automático | `Cmd+Shift+I`, ou `completar_automatico=sim` / `nao` em `preferencias.txt` (ver abaixo). |
| Servidores de linguagem | tabela `SERVIDORES` em `src/interface/servidores.odin`. A raiz do projeto é a primeira pasta acima do arquivo com `ols.json` ou `.git`. |
| Linguagens do realce | tabela `LINGUAGENS` em `src/editor/sintaxe.odin`. |
| Cores e tamanhos | constantes em `src/interface/tema.odin`. |

## Onde ficam os dados

| Arquivo | Para quê |
| --- | --- |
| `~/Library/Application Support/texter/recuperacao/*.diario` | diários de recuperação. Só existem enquanto há alterações não salvas e somem ao salvar ou descartar. |
| `~/Library/Application Support/texter/preferencias.txt` | preferências. Só existe depois da primeira mudança. |
| `~/Library/Logs/texter.log` | registro de erros e avisos. Recomeça vazio quando passa de 1 MB. |

O tamanho máximo de arquivo aceito é 1 GB.

## Testes

```sh
odin test src/editor      # buffer, cursor, dobra de linhas, histórico, busca, substituição, sintaxe, agrupadores e contagem
odin test src/arquivos    # leitura, gravação atômica e diário
odin test src/lsp         # JSON-RPC, URIs e escritor de JSON

# Conversa de verdade com o ols (precisa dele no PATH):
odin test src/lsp -define:TESTE_OLS=true
odin test src/interface -define:TESTE_OLS=true   # completar, sem abrir janela

# Desempenho com 1 milhão de linhas e com uma linha de 1 MB, no binário otimizado:
odin test src/editor -o:speed -define:DESEMPENHO=true
```

## Estrutura

```text
src/
  main.odin      ponto de entrada
  editor/        núcleo sem interface: buffer de lacuna, índice de linhas,
                 cursor, dobra das linhas longas, histórico (desfazer/refazer),
                 busca e substituição, realce de sintaxe, pares de agrupadores e
                 contagem de palavras
  arquivos/      disco: leitura, gravação atômica, diário de recuperação e registro
  lsp/           cliente LSP: processo, JSON-RPC e escritor de JSON
  interface/     janela raylib: abas, desenho, comandos, barra de entrada,
                 popups do LSP, fonte e tema
raylib/          script e correção do raylib menor, usado no build de produção
recursos/        ícone (SVG e .icns), Info.plist e scripts para gerar o .icns
docs/capturas/   imagens deste README
```

O núcleo (`editor`, `arquivos`, `lsp`) não depende do raylib e é testado
isoladamente. Só `interface` desenha e lê o teclado.

Fora dos testes, o código não usa `core:fmt` nem `core:log`: os dois trazem o
`reflect` e a impressão de tipos para o binário, cerca de 165 KB. Para montar
texto, use `strings` e `strconv` (na interface, `juntar_em`); para o registro,
`context.logger`, que aponta para o registrador de `arquivos/registro.odin`.

O build de produção não liga o raylib compilado que vem com o Odin, e sim um que
`raylib/compilar.sh` compila só com o que o texter usa: sem controles de jogo, sem
o carregador do OpenGL (o macOS já traz as funções prontas) e sem a captura de
tela, que o raylib grava a cada `F12`. São cerca de 200 KB a menos. Ele fica em
`bin/raylib` e entra só no texter; o raylib do Odin não é alterado. O build de
desenvolvimento e os testes continuam com o do Odin.

Quando o Odin trouxer outra versão do raylib, o build de produção para e avisa.
Atualize `VERSAO` e `COMMIT` em `raylib/compilar.sh` e, se `raylib/enxuto.patch`
não se aplicar mais, refaça as mudanças dele no código novo.

Para mudar o ícone, edite `recursos/icone.svg` e rode
`recursos/gerar_icns.sh`, que precisa do macOS 14 ou mais novo. O `.icns`
gerado fica versionado, para o build não depender do Swift. As imagens dele são
recomprimidas sem mudar nenhum pixel, porque o `iconutil` as grava com o dobro
do tamanho.
