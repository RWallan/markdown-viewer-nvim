# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

Neovim plugin that shows Markdown files like the VS Code preview does.

Everything that lands in the repository or on GitHub is written in English. See `CODING_STANDARDS.md`.

## Status and scope

The first version is being built one ticket at a time. Scope and behaviour are in the spec, issue #1.

One ticket, one branch (`feat/<issue>-<slug>`), one pull request. Dependent tickets stack.

## Commands

```sh
make test                              # all tests
make test FILE=tests/test_render.lua   # one file
make test FILTER="double%-width"       # one test, by Lua pattern on its name
make lint                              # stylua --check
make format                            # stylua
make typecheck                         # lua-language-server --check, with the types CI uses
make check                             # lint, typecheck and test
make render WIDTH=90                   # print the Rendering of tests/fixtures/example.md (no colors)
make render FILE=README.md             # same, for any file
make preview FILE=README.md            # open it with the Preview, in a clean Neovim
make bench                             # time the Rendering of 1,000 lines (goal of the spec: 50 ms)
make bench BASE=main                   # the same, next to the code of another revision
```

The binary variable is `NVIM_BIN` (`$NVIM` is already taken inside a Neovim terminal).

## Architecture

In `lua/markdown-viewer/`:

- `render.lua`: the Rendering. Takes the Source lines and the width; returns lines, highlights, virtual text and the line map. Never touches windows or runs processes.
- `page.lua`: writes the lines of a Rendering, with the margin and the indent and bars of lists and quotes.
- `code.lua`: the box of code blocks and the syntax colors of the code.
- `inline.lua`: removes the inline syntax of a block and says what to highlight. `entities.lua` is its generated table.
- `wrap.lua`: wrapping by display width.
- `links.lua`: bare URLs, heading anchors and what a destination is. `navigation.lua`: following links and jumping between headings in the Preview window.
- `preview.lua`: window, buffer, inner mappings, following changes, and applying what the Rendering returns.
- `position.lua`: keeps the reading position across Renderings, using the line map.
- `highlights.lua`: the `MarkdownViewer*` groups.
- `init.lua` and `config.lua`: public interface and options. The command is in `plugin/markdown-viewer.lua`.
- `health.lua`: `:checkhealth`.

Tests sit at two seams: the Rendering (`tests/test_render.lua`, most of them) and the plugin in a child Neovim (`tests/test_plugin.lua`).

A feature that changes what the Preview shows adds its cases to `tests/fixtures/example.md`.

## Design decisions

- The Preview is rendered **inside Neovim**, not in a browser. VS Code's look is the reference, within what a terminal can do.
- The Preview lives in a **side split**, like VS Code's "Open Preview to the Side": a read-only buffer with the formatted text, separate from the one being edited. Formatting is never applied over the file's own buffer, which leaves room to hide syntax, draw tables and wrap lines freely.
- Pure Lua, parsing with the `markdown` and `markdown_inline` Tree-sitter parsers that ship with Neovim. Minimum version: 0.12.
- Every external dependency is **optional**: it has defined behaviour when missing, shows in `:checkhealth`, and is documented in the README with its purpose and installation.

## Agent skills

### Issue tracker

Issues and specs live in GitHub Issues of `RWallan/markdown-viewer-nvim`, through the `gh` CLI. Read `docs/agents/issue-tracker.md` before reading or writing an issue.

### Triage labels

Default vocabulary: `needs-triage`, `needs-info`, `ready-for-agent`, `ready-for-human` and `wontfix`. See `docs/agents/triage-labels.md`.

### Domain docs

Single-context: one `GLOSSARY.md` and `docs/adr/` at the root. See `docs/agents/domain.md`.
