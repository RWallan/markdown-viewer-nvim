# Markdown Viewer

Viewing Markdown inside Neovim, next to the text being edited, like the VS Code preview does.

## Language

**Source**:
The Markdown buffer being edited, unsaved changes included. Called _Fonte_ in issues #1–#13.
_Avoid_: Original, file

**Preview**:
The read-only buffer that shows the formatted Source. There is at most one per tab, and it follows the active Source.
_Avoid_: Visualization, viewer

**Rendering**:
The transformation of the Source content into the Preview content. Called _Renderização_ in issues #1–#13.
_Avoid_: Conversion, formatting
