# markdown-viewer-nvim

Plugin para Neovim para visualizar arquivos Markdown no estilo do preview do VS Code, sem sair do editor.

> **Status:** em desenvolvimento. O Preview já abre e fecha, com títulos e parágrafos formatados; o restante do Markdown ainda aparece como texto comum.

## Como funciona

O preview abre em um split lateral, como o "Open Preview to the Side" do VS Code. De um lado fica o arquivo Markdown em edição; do outro, um buffer somente leitura com o texto já formatado.

A renderização acontece dentro do Neovim, sem navegador, e por isso a aparência fica limitada ao que o terminal permite.

## Instalação

Requer Neovim 0.12 ou mais recente. Não há dependências obrigatórias.

Com [lazy.nvim](https://github.com/folke/lazy.nvim):

```lua
{
  "RWallan/markdown-viewer-nvim",
  cmd = "MarkdownViewer",
  keys = {
    { "<leader>mp", "<cmd>MarkdownViewer<cr>", desc = "Alternar o Preview de Markdown" },
  },
  opts = {},
}
```

Nenhum atalho global é criado pelo plugin: os de `keys` são seus. Com o [which-key](https://github.com/folke/which-key.nvim), você pode dar nome ao grupo:

```lua
require("which-key").add({ { "<leader>m", group = "Markdown" } })
```

Para conferir a instalação, use `:checkhealth markdown-viewer`.

## Uso

| Comando | O que faz |
| --- | --- |
| `:MarkdownViewer` | Abre ou fecha o Preview |
| `:MarkdownViewer open` | Abre o Preview |
| `:MarkdownViewer close` | Fecha o Preview |

Dentro do Preview, `q` o fecha.

Por enquanto o Preview mostra o conteúdo do momento em que foi aberto. Para atualizá-lo, feche e abra de novo.

## Configuração

Chamar `setup` é opcional. Estes são os valores padrão:

```lua
require("markdown-viewer").setup({
  position = "right", -- ou "left"
  width = 0.5, -- menor que 1: fração da janela em edição; senão, número de colunas
  keymaps = {
    close = "q", -- `false` desativa o atalho
  },
})
```

As cores vêm do seu colorscheme, pelos grupos `MarkdownViewerH1` a `MarkdownViewerH6`, `MarkdownViewerH1Rule` e `MarkdownViewerH2Rule`. Para mudá-las, redefina o grupo com `vim.api.nvim_set_hl`. Como `:colorscheme` limpa os destaques, faça isso em um autocmd `ColorScheme` se você troca de tema durante o uso.

## Desenvolvimento

É preciso ter `stylua` e `lua-language-server` instalados. O `mini.test` é baixado para `deps/` na primeira execução.

```sh
make test       # testes
make lint       # formatação
make typecheck  # tipos
make check      # tudo
```

## Roadmap

Primeira versão:

- [x] Comando para abrir e fechar o preview
- [ ] Títulos, ênfase, listas (inclusive de tarefas), citações, blocos de código, links e tabelas
- [ ] Alertas (`> [!NOTE]`)
- [ ] Atualização enquanto você digita
- [ ] Fórmulas matemáticas e diagramas Mermaid, desenhados como texto

Depois:

- [ ] Rolagem sincronizada entre o arquivo e o preview
- [ ] Imagens (dependem do suporte do terminal)

## Implementação

O plugin é escrito em Lua puro, usando os parsers Tree-sitter `markdown` e `markdown_inline`, que já vêm com o Neovim. A versão mínima é a 0.12.

### Dependências

Nenhuma é obrigatória. Estas serão opcionais, junto com os recursos que as usam:

| Dependência | Para quê | Sem ela |
| --- | --- | --- |
| Parsers Tree-sitter de outras linguagens | Cores de sintaxe nos blocos de código | O bloco aparece sem cores de sintaxe |
| [`latex2text`](https://github.com/phfaist/pylatexenc) | Fórmulas no meio do texto | A fórmula aparece em LaTeX |
| [`utftex`](https://github.com/bartp5/libtexprintf) | Fórmulas em bloco, com frações empilhadas | Usa `latex2text`; sem os dois, aparece em LaTeX |
| [`mermaid-ascii`](https://github.com/AlexanderGrooff/mermaid-ascii) | Fluxogramas e diagramas de sequência Mermaid | O diagrama aparece como bloco de código |

As instruções de instalação entram junto com cada recurso.
