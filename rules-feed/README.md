# rules-feed

Banco versionado de assinaturas do Firewall Agent.

## Contrato

- `manifest.json` aponta para arquivos em `signatures/`.
- Cada assinatura tem `id`, `category`, `pattern`, `matchType`, `targets`, `severity`, `suggestedAction` e `description`.
- `matchType`: `exact`, `prefix`, `contains`, `regex`.
- O agente valida schema e regex antes do hot-reload. Se a validação falhar, o feed anterior permanece ativo.

## Publicação

1. Crie um repositório Git com este conteúdo.
2. Faça commit das assinaturas.
3. No painel, informe a URL e a branch e use **Atualizar do Git**.

Overrides locais (desativar, mudar ação ou incluir assinatura própria) ficam no SQLite do agente e não são sobrescritos pelo `git pull`.

`examples/verification.json` alimenta o testador do painel.
