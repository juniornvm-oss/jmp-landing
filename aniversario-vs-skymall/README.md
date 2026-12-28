# LP: aniversário VS Gold Sky Mall (23/01/2027)

Página estática em `/aniversario-vs-skymall`, no padrão de `/ateosim` e `/outubrorosa`. As inscrições vão
para o Supabase do app (`tqrolbngnvbqomymtnhj`).

## Vagas

Ficam na tabela `aniversario_vs_aulas`, coluna `vagas` (Supabase → Table Editor). Mudou lá, a página muda
na próxima abertura, sem deploy.

- vazia (`NULL`): "Em breve", o banco recusa inscrição. É assim que a migration nasce.
- número: limite. Ao encher, a página mostra "Esgotado" e o banco recusa.
- `encerra_em`: hora em que a inscrição daquela aula fecha sozinha.

Os nomes exibidos ficam no `index.html`; o `value` de cada opção é o `id` da tabela.

## Inscrições

Tabela `aniversario_vs_inscricoes`. Visitante só insere; só admin lê. A mesma pessoa (nome + WhatsApp)
entra uma vez. Para trocar de aula, edite ou apague a linha no Table Editor. Edição por lá não passa
pelo limite de vagas.

Sem captcha: alguém mal-intencionado pode ocupar vagas com nomes falsos. Confira a lista antes do evento.

## Publicar (nesta ordem, com o ok do Junior)

1. Aplicar `supabase/migrations/20261229000000_aniversario_vs_skymall.sql`.
2. Preencher `vagas` das três aulas.
3. Em `app-treino`: copiar esta pasta (sem o README) para `public/`, criar os dois rewrites em
   `vercel.json` (antes do pega-tudo) e incluir a pasta em `globIgnores` e `navigateFallbackDenylist` do
   `vite.config.js`. `tests/lpsDeCampanha.test.js` confere. Copiar também a migration.

O merge neste repositório publica só no projeto Vercel `jmp-landing`; o domínio `jmtreino.com.br` é do
`app-treino`.

## Teste do banco

`bash supabase/testes/aniversario_vs_skymall.sh` sobe um Postgres local descartável; não toca no Supabase.
