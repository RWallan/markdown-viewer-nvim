---
title: Exemplo do protótipo
tags: [markdown, neovim]
---

# Markdown Viewer

Este parágrafo é longo de propósito, para mostrar a quebra de linha na largura da janela. Ele tem **negrito**, *itálico*, `código no meio do texto` e um [link para a documentação](https://neovim.io/doc/) no meio da frase, além de continuar por mais algum tempo até ocupar várias linhas do Preview.

## Listas

- Primeiro item, com texto suficiente para quebrar e mostrar que o recuo é mantido nas linhas seguintes da mesma entrada.
- Segundo item
  - Item aninhado no segundo nível
    - Item no terceiro nível, também comprido o bastante para precisar quebrar em uma janela estreita.
- Terceiro item

1. Instalar o plugin
2. Abrir um arquivo Markdown
3. Executar o comando do Preview

### Tarefas

- [x] Definir o escopo
- [x] Escrever o glossário
- [ ] Escolher a aparência do Preview
- [ ] Escrever a spec

## Citação

> A renderização acontece dentro do Neovim, sem navegador, e por isso a aparência fica limitada ao que o terminal permite.
> Esta citação continua em outra linha, com **ênfase** e `código`.

## Alertas

> [!NOTE]
> Informação útil que o leitor deve notar, mesmo passando os olhos pelo texto.

> [!TIP]
> Uma dica para fazer algo melhor ou mais rápido.

> [!IMPORTANT]
> Informação essencial para que o leitor consiga o que quer.

> [!WARNING]
> Algo que exige atenção imediata para evitar problemas, com um texto longo o bastante para quebrar.

> [!CAUTION]
> Riscos ou consequências negativas de uma ação.

## Código

```lua
local M = {}

--- Abre o Preview em um split à direita da Fonte.
function M.open(source_buf, opts)
  local preview_buf = vim.api.nvim_create_buf(false, true)
  local win = vim.api.nvim_open_win(preview_buf, false, { split = "right", win = 0, width = math.floor(vim.o.columns / 2) })
  return preview_buf, win
end

return M
```

```bash
nvim README.md
```

### Tabela

| Dependência | Para quê | Sem ela | Instalação |
| --- | --- | --- | --- |
| Parsers Tree-sitter de outras linguagens | Cores de sintaxe nos blocos de código | O bloco aparece sem cores de sintaxe | `:TSInstall <linguagem>` |
| `latex2text` | Fórmulas no meio do texto | A fórmula aparece em LaTeX | `pip install pylatexenc` |
| `utftex` | Fórmulas em bloco, com frações empilhadas | Usa `latex2text`; sem os dois, aparece em LaTeX | Compilar `libtexprintf` |
| `mermaid-ascii` | Fluxogramas e diagramas de sequência | O diagrama aparece como bloco de código | Baixar o binário |

#### Título de nível 4

Uma tabela pequena, para comparar:

| Tecla | Ação |
| --- | --- |
| `q` | Fechar |
| `r` | Atualizar |

---

<div align="center">HTML aparece como texto discreto</div>

![Captura de tela do Preview](./preview.png)

Fim do exemplo.
