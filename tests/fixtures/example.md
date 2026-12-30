---
title: Prototype example
tags: [markdown, neovim]
---

# Markdown Viewer

This paragraph is long on purpose, to show wrapping at the window width. It has **bold**, *italic*, `inline code` and a [link to the documentation](https://neovim.io/doc/) in the middle of the sentence, and then it goes on a while longer until it takes several lines of the Preview.

## Inline text

~~Struck out~~ text, ***bold italic*** and a **bold stretch long enough to wrap, so that the style has to go on in the following line**.

Escapes: \*not italic\* and \# hash. Entities: &amp; &copy; &hearts; &#35; and &nope;

A soft break joins the lines,
a backslash forces one\
and this comes after it.

Inline <kbd>HTML</kbd>. Still being typed: **open, `open, ~~open and <span

## Lists

- First item, with enough text to wrap and show that the indent is kept on the following lines of the same entry.
- Second item
  - Item nested at the second level
    - Item at the third level, also long enough to need wrapping in a narrow window.
- Third item

1. Install the plugin
2. Open a Markdown file
3. Run the Preview command

### Tasks

- [x] Define the scope
- [x] Write the glossary
- [ ] Choose how the Preview looks
- [ ] Write the spec

### Nested blocks

1. An item with two paragraphs.

   The second one stays under the number, and wraps there when it is long enough.

   > A quote inside an item, long enough to wrap and keep its bar on the next line.

2. An item with a list inside a quote:
   > - first
   > - second

## Quote

> Rendering happens inside Neovim, with no browser, so the look is limited to what the terminal allows.
> This quote goes on in another line, with **emphasis** and `code`.
>
> - A list inside a quote
> - With a task
>   - [ ] one level down
>
> > And a quote inside the quote.

## Alerts

> [!NOTE]
> Useful information the reader should notice, even when skimming.

> [!TIP]
> A hint to do something better or faster.

> [!IMPORTANT]
> Essential information for the reader to get what they want.

> [!WARNING]
> Something that needs immediate attention to avoid problems, with text long enough to wrap.

> [!CAUTION]
> Risks or negative consequences of an action.

## Links

An [inline link](https://neovim.io), a [reference one][neovim], a bare URL https://neovim.io/doc and one between angle brackets <https://neovim.io>. To [another file](../../README.md), to [a section](#nested-blocks) and to [nowhere](missing.md). Code stays code: `https://neovim.io`.

[neovim]: https://neovim.io

## Code

```lua
local M = {}

--- Opens the Preview in a split to the right of the Source.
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

### Table

| Dependency | Used for | Without it | Installation |
| --- | --- | --- | --- |
| Tree-sitter parsers for other languages | Syntax colors in code blocks | The block shows without syntax colors | `:TSInstall <language>` |
| `latex2text` | Inline formulas | The formula shows as LaTeX | `pip install pylatexenc` |
| `utftex` | Block formulas, with stacked fractions | Uses `latex2text`; without both, shows LaTeX | Build `libtexprintf` |
| `mermaid-ascii` | Flowcharts and sequence diagrams | The diagram shows as a code block | Download the binary |

#### Level 4 heading

A small table, to compare:

| Key | Action |
| --- | --- |
| `q` | Close |
| `r` | Refresh |

---

<div align="center">HTML shows as dimmed text</div>

![Screenshot of the Preview](./preview.png)

End of the example.

## More code

```
No language, and a line with a word that does not fit anywhere: aVeryLongIdentifierThatHasNoPlaceToBreakAtAllInANarrowWindowOfThePreview
```

    Indented code.
    	With a tab and wide characters: 漢字漢字漢字

```python
def greet(name):
    return f"Hello, {name}"
```

- A block in a list:

  ```lua
  return { "one", "two" }
  ```

> A block in a quote:
>
> ```vim
> set number
> ```
