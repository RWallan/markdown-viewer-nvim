# markdown-viewer-nvim

A Neovim plugin to view Markdown files like the VS Code preview does, without leaving the editor.

> **Status:** in development. The Preview opens, closes and updates as you type, with formatted headings, paragraphs, inline text, horizontal rules, lists, quotes, links and code blocks; tables still show as plain text.

## How it works

The Preview opens in a side split, like VS Code's "Open Preview to the Side". The Markdown file you are editing is on one side; a read-only buffer with the formatted text is on the other.

Rendering happens inside Neovim, with no browser, so the look is limited to what a terminal can do.

## Installation

Requires Neovim 0.12 or newer. There are no required dependencies.

With [lazy.nvim](https://github.com/folke/lazy.nvim):

```lua
{
  "RWallan/markdown-viewer-nvim",
  cmd = "MarkdownViewer",
  keys = {
    { "<leader>mp", "<cmd>MarkdownViewer<cr>", desc = "Toggle Markdown Preview" },
    {
      "<leader>mf",
      function()
        require("markdown-viewer").toggle_focus()
      end,
      desc = "Toggle focus between Source and Preview",
    },
  },
  opts = {},
}
```

The plugin creates no global mappings: the ones in `keys` are yours. With [which-key](https://github.com/folke/which-key.nvim), you can name the group:

```lua
require("which-key").add({ { "<leader>m", group = "Markdown" } })
```

To check the installation, run `:checkhealth markdown-viewer`.

## Usage

| Command | What it does |
| --- | --- |
| `:MarkdownViewer` | Opens or closes the Preview |
| `:MarkdownViewer open` | Opens the Preview |
| `:MarkdownViewer close` | Closes the Preview |

`require("markdown-viewer").toggle_focus()` moves the cursor to the Preview and back to the window you were editing the Markdown in.

Inside the Preview:

| Key | What it does |
| --- | --- |
| `Enter`, `gx` | Follows the link under the cursor |
| `]]`, `[[` | Goes to the next and the previous heading |
| `yc` | Copies the code block under the cursor |
| `q` | Closes the Preview |

Links show only their text. A web or mail address opens in the system (other schemes, like `file:`, are refused), a link to another file opens it in the window you edit in, and a link to a `#section` goes to its heading in the Preview.

Lists show a bullet for each level, or their numbers; tasks show as `☑` and `☐`; quotes get a bar on the side. Front matter is hidden, and embedded HTML shows as dimmed text.

Code blocks show in a box, with the language on its top border and syntax colors when there is a [Tree-sitter parser](#dependencies) for it. Long lines wrap after a space, `(`, `,` or `.`, and go on with `↪`. The borders and `↪` are not copied with the text, and `yc` copies the whole block as it is in the file, without the fences.

The Preview follows what you type, saved or not, and wraps the text again when its window is resized. The text at its top stays there.

There is at most one Preview per tab. It shows the Markdown buffer you are on, and keeps the last one while you are on any other buffer. It closes along with the window showing that Markdown, and `:q` in the last editing window quits as it would without a Preview.

## Configuration

Calling `setup` is optional. These are the defaults:

```lua
require("markdown-viewer").setup({
  position = "right", -- or "left"
  width = 0.5, -- below 1: fraction of the editing window; otherwise a number of columns
  keymaps = {
    -- a key, a list of keys, or `false` to disable the mapping
    close = "q",
    follow_link = { "<CR>", "gx" },
    copy_code = "yc",
    next_heading = "]]",
    previous_heading = "[[",
  },
})
```

Colors come from your colorscheme, through the groups `MarkdownViewerH1` to `MarkdownViewerH6`, `MarkdownViewerH1Rule`, `MarkdownViewerH2Rule`, `MarkdownViewerBold`, `MarkdownViewerItalic`, `MarkdownViewerStrikethrough`, `MarkdownViewerCode`, `MarkdownViewerCodeInfo`, `MarkdownViewerHtml`, `MarkdownViewerRule`, `MarkdownViewerBorder`, `MarkdownViewerQuote`, `MarkdownViewerBullet`, `MarkdownViewerDone`, `MarkdownViewerTodo` and `MarkdownViewerLink`. To change them, redefine the group with `vim.api.nvim_set_hl`. Since `:colorscheme` clears highlights, do it in a `ColorScheme` autocmd if you switch themes while editing.

## Development

You need `stylua` and `lua-language-server`, plus [`uv`](https://docs.astral.sh/uv/) to run `towncrier` for the changelog. `mini.test` and the Neovim runtime that the typecheck reads are downloaded to `deps/` on the first run, with `git` and `curl`.

```sh
make test       # tests
make lint       # formatting
make typecheck  # types
make check      # everything
make render     # print the Rendering of tests/fixtures/example.md
make preview    # open it in a clean Neovim, with the Preview
make bench      # time the Rendering of 1,000 lines
make bench BASE=main           # the same, next to the code of another revision
make changelog-draft           # print the unreleased changes
make changelog VERSION=0.1.0   # move them to CHANGELOG.md
```

## Roadmap

First version:

- [x] Command to open and close the Preview
- [ ] Headings, emphasis, lists (task lists included), quotes, code blocks, links and tables
- [ ] Alerts (`> [!NOTE]`)
- [x] Updating as you type
- [ ] Math formulas and Mermaid diagrams, drawn as text

Later:

- [ ] Synchronized scrolling between the file and the Preview
- [ ] Images (they depend on terminal support)

## Implementation

The plugin is pure Lua and uses the `markdown` and `markdown_inline` Tree-sitter parsers that ship with Neovim. The minimum version is 0.12.

### Dependencies

None is required. `:checkhealth markdown-viewer` shows which ones are found.

Opening URLs uses the opener of your system, through `vim.ui.open`: `open` on macOS, `xdg-open` on Linux (package `xdg-utils`), `wslview` (package `wslu`) or `explorer.exe` on WSL, and `rundll32` on Windows. Without one, following a URL only shows a warning.

Code blocks get syntax colors from the Tree-sitter parser of their language, together with its `highlights` query. Neovim ships with a few (C, Lua, Vimscript, Vimdoc and queries); for the others, use [nvim-treesitter](https://github.com/nvim-treesitter/nvim-treesitter), for example `:TSInstall python bash`. Without the parser, the code shows in its box without colors. The colors are those of your colorscheme, the same as in a file of that language.

The others will arrive with the features that use them:

| Dependency | Used for | Without it |
| --- | --- | --- |
| [`latex2text`](https://github.com/phfaist/pylatexenc) | Inline formulas | The formula shows as LaTeX |
| [`utftex`](https://github.com/bartp5/libtexprintf) | Block formulas, with stacked fractions | Uses `latex2text`; without both, shows LaTeX |
| [`mermaid-ascii`](https://github.com/AlexanderGrooff/mermaid-ascii) | Mermaid flowcharts and sequence diagrams | The diagram shows as a code block |

Installation instructions arrive with each feature.
