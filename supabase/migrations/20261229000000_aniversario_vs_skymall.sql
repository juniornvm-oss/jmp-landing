-- Aniversário VS Gold Sky Mall (23/01/2027): inscrições da LP /aniversario-vs-skymall.
-- Projeto: tqrolbngnvbqomymtnhj (o mesmo do app JM Treino).
-- NÃO APLICADA. Só aplicar em produção com o ok do Junior.
--
-- Régua:
--   • o visitante só INSERE inscrição; não lê, não altera e não apaga nada;
--   • só admin (public.eh_admin()) lê as inscrições;
--   • o limite de vagas vale no banco (gatilho com trava), não na tela;
--   • `vagas` nula = inscrição daquela aula ainda não aberta. Ninguém entra sem limite por engano.

create table public.aniversario_vs_aulas (
  id text primary key,
  nome text not null,
  vagas integer check (vagas >= 0),
  encerra_em timestamptz not null,
  ordem smallint not null default 0
);
comment on table public.aniversario_vs_aulas is
  'Aulas do aniversário VS Gold Sky Mall. `vagas` nula = inscrição ainda não aberta; 0 = esgotada.';

insert into public.aniversario_vs_aulas (id, nome, vagas, encerra_em, ordem) values
  ('yoga',         'Aula especial estilo yoga', null, '2027-01-23 11:30-03', 1),
  ('alongamento',  'Alongamento e mobilidade',  null, '2027-01-23 11:30-03', 2),
  ('danca',        'Aula de dança',             null, '2027-01-23 17:30-03', 3);

create table public.aniversario_vs_inscricoes (
  id uuid primary key default gen_random_uuid(),
  criado_em timestamptz not null default now(),
  nome text not null check (length(btrim(nome)) between 3 and 120),
  whatsapp text not null check (whatsapp ~ '^55[1-9][0-9]9[0-9]{8}$'),
  aluno_vs_gold boolean not null,
  aulas text[] not null check (cardinality(aulas) between 1 and 10)
);
comment on table public.aniversario_vs_inscricoes is
  'Inscrições da LP /aniversario-vs-skymall. Visitante só insere; leitura só admin.';

-- A mesma pessoa não ocupa duas vagas; a família pode dividir o mesmo WhatsApp.
create unique index aniversario_vs_inscricoes_pessoa
  on public.aniversario_vs_inscricoes (whatsapp, lower(nome));

-- Contar e gravar é um passo só: a trava na linha da aula enfileira quem disputa a última vaga.
create function public.aniversario_vs_confere_vagas()
returns trigger
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $$
declare
  v_aula record;
  v_achadas integer := 0;
  v_esgotadas text[] := '{}';
begin
  new.criado_em := now();
  new.nome := regexp_replace(btrim(new.nome), '\s+', ' ', 'g');
  new.aulas := array(select distinct a from unnest(new.aulas) a where a is not null order by a);

  -- Quem repete o envio recebe "já inscrito", mesmo que a aula tenha lotado depois.
  if exists (select 1 from public.aniversario_vs_inscricoes i
              where i.whatsapp = new.whatsapp and lower(i.nome) = lower(new.nome)) then
    raise exception 'ja_inscrito' using errcode = 'PT409';
  end if;

  -- Ordem fixa de trava: duas inscrições com várias aulas não se travam mutuamente.
  for v_aula in
    select * from public.aniversario_vs_aulas a
     where a.id = any (new.aulas) order by a.id for update
  loop
    v_achadas := v_achadas + 1;
    if v_aula.vagas is null or v_aula.encerra_em <= now() then
      raise exception 'aula_fechada' using errcode = 'PT409', detail = v_aula.id;
    end if;
    if (select count(*) from public.aniversario_vs_inscricoes i
         where v_aula.id = any (i.aulas)) >= v_aula.vagas then
      v_esgotadas := v_esgotadas || v_aula.id;
    end if;
  end loop;

  if v_achadas = 0 or v_achadas <> cardinality(new.aulas) then
    raise exception 'aula_invalida' using errcode = 'PT400';
  end if;
  if cardinality(v_esgotadas) > 0 then
    raise exception 'aula_esgotada'
      using errcode = 'PT409', detail = array_to_string(v_esgotadas, ',');
  end if;
  return new;
end $$;
revoke execute on function public.aniversario_vs_confere_vagas() from public, anon, authenticated;

create trigger aniversario_vs_confere_vagas
  before insert on public.aniversario_vs_inscricoes
  for each row execute function public.aniversario_vs_confere_vagas();

-- A página precisa saber o que esgotou sem ler inscrição: sai só a contagem.
create function public.aniversario_vs_vagas()
returns table (id text, situacao text, restantes integer)
language sql
stable
security definer
set search_path to 'public', 'pg_temp'
as $$
  select a.id,
         case when a.encerra_em <= now() then 'encerrada'
              when a.vagas is null then 'em_breve'
              when c.total >= a.vagas then 'esgotada'
              else 'aberta' end,
         case when a.vagas is not null then greatest(a.vagas - c.total, 0) end
    from public.aniversario_vs_aulas a
    cross join lateral (
      select count(*)::integer as total
        from public.aniversario_vs_inscricoes i where a.id = any (i.aulas)
    ) c
   order by a.ordem;
$$;
revoke execute on function public.aniversario_vs_vagas() from public;
grant execute on function public.aniversario_vs_vagas() to anon, authenticated;

alter table public.aniversario_vs_aulas enable row level security;
alter table public.aniversario_vs_inscricoes enable row level security;

revoke all on public.aniversario_vs_aulas, public.aniversario_vs_inscricoes from anon, authenticated;
grant insert (nome, whatsapp, aluno_vs_gold, aulas)
  on public.aniversario_vs_inscricoes to anon, authenticated;
grant select on public.aniversario_vs_aulas, public.aniversario_vs_inscricoes to authenticated;

create policy aniversario_vs_inscricoes_envio on public.aniversario_vs_inscricoes
  for insert to anon, authenticated with check (true); -- quem valida é o gatilho e os CHECKs
create policy aniversario_vs_inscricoes_leitura_admin on public.aniversario_vs_inscricoes
  for select to authenticated using ((select public.eh_admin()));
create policy aniversario_vs_aulas_leitura_admin on public.aniversario_vs_aulas
  for select to authenticated using ((select public.eh_admin()));

-- Trava padrão do app para toda tabela nova com policy.
create policy conta_desativada_nao_entra on public.aniversario_vs_inscricoes
  as restrictive to authenticated using ((select public.minha_role()) <> 'inativo');
create policy conta_desativada_nao_entra on public.aniversario_vs_aulas
  as restrictive to authenticated using ((select public.minha_role()) <> 'inativo');
