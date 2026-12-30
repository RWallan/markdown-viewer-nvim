# Meeting the 50 ms goal on a dense 1,000-line paragraph

The Rendering is not optimized for a single paragraph of 1,000 lines formatted all over.

## Why this is out of scope

The goal of the spec (#1) is 50 ms for a 1,000-line **file**. One paragraph of that size is an artificial worst case, not a document people write. `make bench` keeps timing it, to catch large regressions.

The goal is also out of reach by tuning the plugin's own code. In one profiled run of about 106 ms:

| Part | Time |
| --- | --- |
| Tree-sitter block parse | ~20 ms |
| Tree-sitter inline parse | ~50 ms |
| Rest of `inline.format` | ~30 ms |
| `wrap.words` | ~6 ms |

The two parsers alone are above 50 ms. Getting under it would take a change in how the parser is called, such as incremental parsing, which the spec only considers if the goal is missed for a file.

Times vary between runs, from 85 to 150 ms for this case. A real document of 1,000 lines missing the goal is a different request: it belongs to #13.

## Prior requests

- #19: "Rendering a dense 1,000-line paragraph takes longer than the 50 ms goal"
