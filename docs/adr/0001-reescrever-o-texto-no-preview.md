# Reescrever o texto no Preview em vez de usar `conceal`

O Preview contém o texto já formatado (`**negrito**` vira `negrito` no buffer), e extmarks servem só para cores e decoração. A alternativa, comum em plugins do gênero, é manter a sintaxe e escondê-la com `conceal`, o que limita o controle sobre quebras de linha e tabelas.

## Consequences

As linhas do Preview não correspondem às da Fonte, então a Renderização precisa informar de qual linha da Fonte veio cada linha do Preview. Esse mapa mantém a posição do Preview nas atualizações e será a base da rolagem sincronizada.
