NVIM_BIN ?= nvim
MINI_TEST_REF ?= v0.19.0
RUN = $(NVIM_BIN) --headless --noplugin -u scripts/minimal_init.lua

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

typecheck: deps
	VIMRUNTIME="$$($(NVIM_BIN) --clean --headless -c 'lua io.write(vim.env.VIMRUNTIME)' -c q)" \
		lua-language-server --check . --checklevel=Warning

check: lint typecheck test

# make render WIDTH=90
# make render FILE=README.md
render:
	@FILE="$(FILE)" WIDTH="$(WIDTH)" $(NVIM_BIN) --clean -l scripts/render.lua
