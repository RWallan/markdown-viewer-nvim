NVIM_BIN ?= nvim
MINI_TEST_REF ?= v0.19.0
# the typecheck takes its types from this release, whatever Neovim is installed
NVIM_TYPES_REF ?= v0.13.0
NVIM_TYPES = deps/nvim-runtime-$(NVIM_TYPES_REF)
TOWNCRIER = uvx --from 'towncrier>=25.8.0,<26.0.0' towncrier
RUN = $(NVIM_BIN) --headless --noplugin -u scripts/minimal_init.lua
LUALS_CHECK = VIMRUNTIME="$(CURDIR)/$(NVIM_TYPES)" \
	lua-language-server --check . --checklevel=Warning

.PHONY: deps test lint format typecheck check render preview bench changelog changelog-draft

deps: deps/mini.test

deps/mini.test:
	git clone --depth 1 --branch $(MINI_TEST_REF) https://github.com/nvim-mini/mini.test $@

# only the runtime, which is the same on every system; moved into place once complete
$(NVIM_TYPES):
	rm -rf $@.tmp && mkdir -p $@.tmp
	curl -fsSL -o $@.tmp/nvim.tar.gz \
		https://github.com/neovim/neovim/releases/download/$(NVIM_TYPES_REF)/nvim-linux-x86_64.tar.gz
	tar -xzf $@.tmp/nvim.tar.gz -C $@.tmp --strip-components=4 nvim-linux-x86_64/share/nvim/runtime
	rm $@.tmp/nvim.tar.gz
	mv $@.tmp $@

# make test
# make test FILE=tests/test_render.lua
# make test FILTER="double%-width"
test: deps
	FILE="$(FILE)" FILTER="$(FILTER)" $(RUN) -c "luafile scripts/run_tests.lua"

lint:
	stylua --check .

format:
	stylua .

# outside a terminal, the progress bar and the colors are left out
typecheck: deps $(NVIM_TYPES)
	@if [ -t 1 ]; then $(LUALS_CHECK); else \
		out="$$($(LUALS_CHECK) 2>&1)"; status=$$?; \
		printf '%s\n' "$$out" | tr '\r' '\n' | sed "s/$$(printf '\033')\[[0-9;]*m//g" \
			| grep -vE '^(Initializing|>*=* *[0-9]+/[0-9]+|[[:space:]]*$$)'; \
		exit $$status; \
	fi

check: lint typecheck test

# make render WIDTH=90
# make render FILE=README.md
render:
	@FILE="$(FILE)" WIDTH="$(WIDTH)" $(NVIM_BIN) --clean -l scripts/render.lua

# open a file in a Neovim with only this plugin, the Preview beside it
# make preview FILE=README.md
preview:
	@$(NVIM_BIN) --clean --cmd 'lua vim.opt.runtimepath:prepend(vim.uv.cwd())' \
		"$(or $(FILE),tests/fixtures/example.md)" -c MarkdownViewer

# make bench LIMIT=50
# make bench BASE=main    # also time the lua/ of that revision, on the same documents
bench:
	@LIMIT="$(LIMIT)" BASE="$(BASE)" $(NVIM_BIN) --clean -l scripts/bench.lua

# print what the next release would add to CHANGELOG.md
changelog-draft:
	@$(TOWNCRIER) build --draft --version Unreleased

# make changelog VERSION=0.1.0
changelog:
	@test -n "$(VERSION)" || { echo "usage: make changelog VERSION=x.y.z" >&2; exit 1; }
	$(TOWNCRIER) build --yes --version "$(VERSION)"
