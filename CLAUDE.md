# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Objetivo

Plugin para Neovim que permite visualizar arquivos Markdown no estilo do preview do VS Code.

## Estado atual

Fase de documentação: o repositório ainda não tem código, commits nem ferramentas de build, lint ou teste. Não implemente o plugin sem um pedido explícito do usuário.

Quando houver código, registre aqui os comandos de lint e teste (incluindo como rodar um único teste) e a visão geral da arquitetura.

## Decisões de design

- O preview é renderizado **dentro do Neovim**, não em um navegador. A aparência do VS Code é a referência, dentro do que o terminal permite.
- O preview fica em um **split lateral**, como o "Open Preview to the Side" do VS Code: um buffer somente leitura com o texto já formatado, separado do buffer em edição. A formatação não é aplicada sobre o próprio buffer do arquivo. Isso permite esconder a sintaxe, desenhar tabelas e quebrar linhas livremente.
- Lua puro, com o parsing feito pelos parsers Tree-sitter `markdown` e `markdown_inline`, que já vêm com o Neovim. Versão mínima: 0.12.
- Toda dependência externa é **opcional**: tem um comportamento definido quando falta, aparece no `:checkhealth` e é documentada no README com motivo e instalação.

## Escopo

Primeira versão:

- Um comando para abrir e fechar o preview.
- Títulos, ênfase, listas (inclusive de tarefas), citações, blocos de código, links e tabelas.
- Alertas (`> [!NOTE]`).
- Por último: matemática (`latex2text` e `utftex`) e Mermaid (`mermaid-ascii`), desenhados como texto.
- Atualização enquanto o usuário digita.

Depois:

- Rolagem sincronizada entre o arquivo e o preview.
- Imagens, que dependem do suporte do terminal.

## Agent skills

### Issue tracker

As issues e specs ficam no GitHub Issues de `RWallan/markdown-viewer-nvim`, via `gh` CLI. Veja `docs/agents/issue-tracker.md`.

### Triage labels

Vocabulário padrão: `needs-triage`, `needs-info`, `ready-for-agent`, `ready-for-human` e `wontfix`. Veja `docs/agents/triage-labels.md`.

### Domain docs

Single-context: um `GLOSSARY.md` e `docs/adr/` na raiz. Veja `docs/agents/domain.md`.
