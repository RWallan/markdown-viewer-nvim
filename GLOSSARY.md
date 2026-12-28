# Markdown Viewer

Visualização de Markdown dentro do Neovim, ao lado do texto em edição, no estilo do preview do VS Code.

## Language

**Fonte**:
O buffer Markdown em edição, incluindo o que ainda não foi salvo.
_Avoid_: Original, arquivo

**Preview**:
O buffer somente leitura que mostra a Fonte já formatada. Há no máximo um por aba, e ele acompanha a Fonte ativa.
_Avoid_: Visualização, viewer

**Renderização**:
A transformação do conteúdo da Fonte no conteúdo do Preview.
_Avoid_: Conversão, formatação
