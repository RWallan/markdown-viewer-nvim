# markdown-viewer-nvim

Plugin para Neovim para visualizar arquivos Markdown no estilo do preview do VS Code, sem sair do editor.

> **Status:** em fase de documentação. Ainda não há código, então o plugin não pode ser instalado nem usado.

## Como vai funcionar

O preview abre em um split lateral, como o "Open Preview to the Side" do VS Code. De um lado fica o arquivo Markdown em edição; do outro, um buffer somente leitura com o texto já formatado.

A renderização acontece dentro do Neovim, sem navegador, e por isso a aparência fica limitada ao que o terminal permite.

## Roadmap

Primeira versão:

- [ ] Comando para abrir e fechar o preview
- [ ] Títulos, ênfase, listas, citações, blocos de código, links e tabelas
- [ ] Atualização enquanto você digita

Depois:

- [ ] Rolagem sincronizada entre o arquivo e o preview
- [ ] Imagens (dependem do suporte do terminal)

## Implementação

O plugin será escrito em Lua puro, usando os parsers Tree-sitter `markdown` e `markdown_inline`.
