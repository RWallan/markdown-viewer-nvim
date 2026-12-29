NVIM_BIN ?= nvim
MINI_TEST_REF ?= v0.19.0
RUN = $(NVIM_BIN) --headless --noplugin -u scripts/minimal_init.lua
LUALS_CHECK = VIMRUNTIME="$$($(NVIM_BIN) --clean --headless -c 'lua io.write(vim.env.VIMRUNTIME)' -c q)" \
	lua-language-server --check . --checklevel=Warning

.PHONY: deps test lint format typecheck check render

deps: deps/mini.test

deps/mini.test:
	git clone --depth 1 --branch $(MINI_TEST_REF) https://github.com/nvim-mini/mini.test $@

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
typecheck: deps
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
