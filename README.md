# markdown-viewer-nvim

Plugin para Neovim para visualizar arquivos Markdown no estilo do preview do VS Code, sem sair do editor.

> **Status:** em fase de documentação. Ainda não há código, então o plugin não pode ser instalado nem usado.

## Como vai funcionar

O preview abre em um split lateral, como o "Open Preview to the Side" do VS Code. De um lado fica o arquivo Markdown em edição; do outro, um buffer somente leitura com o texto já formatado.

A renderização acontece dentro do Neovim, sem navegador, e por isso a aparência fica limitada ao que o terminal permite.

## Roadmap

Primeira versão:

- [ ] Comando para abrir e fechar o preview
- [ ] Títulos, ênfase, listas (inclusive de tarefas), citações, blocos de código, links e tabelas
- [ ] Alertas (`> [!NOTE]`)
- [ ] Atualização enquanto você digita
- [ ] Fórmulas matemáticas e diagramas Mermaid, desenhados como texto

Depois:

- [ ] Rolagem sincronizada entre o arquivo e o preview
- [ ] Imagens (dependem do suporte do terminal)

## Implementação

O plugin será escrito em Lua puro, usando os parsers Tree-sitter `markdown` e `markdown_inline`, que já vêm com o Neovim. A versão mínima será a 0.12.

### Dependências

Nenhuma será obrigatória. Estas são opcionais:

| Dependência | Para quê | Sem ela |
| --- | --- | --- |
| Parsers Tree-sitter de outras linguagens | Cores de sintaxe nos blocos de código | O bloco aparece sem cores de sintaxe |
| [`latex2text`](https://github.com/phfaist/pylatexenc) | Fórmulas no meio do texto | A fórmula aparece em LaTeX |
| [`utftex`](https://github.com/bartp5/libtexprintf) | Fórmulas em bloco, com frações empilhadas | Usa `latex2text`; sem os dois, aparece em LaTeX |
| [`mermaid-ascii`](https://github.com/AlexanderGrooff/mermaid-ascii) | Fluxogramas e diagramas de sequência Mermaid | O diagrama aparece como bloco de código |

As instruções de instalação entram junto com cada recurso.
