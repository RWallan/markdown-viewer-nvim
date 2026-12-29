# Rewrite the text in the Preview instead of using `conceal`

The Preview holds the already formatted text (`**bold**` becomes `bold` in the buffer), and extmarks only provide colors and decoration. The alternative, common in plugins of this kind, is to keep the syntax and hide it with `conceal`, which limits control over line wrapping and tables.

## Consequences

Preview lines do not match Source lines, so the Rendering has to report which Source line each Preview line came from. That map keeps the Preview position across updates and will be the base for synchronized scrolling.
