#!/usr/bin/env bash
# Testa a migration num Postgres LOCAL e descartável. Não toca no Supabase.
# Uso: bash supabase/testes/aniversario_vs_skymall.sh
set -euo pipefail
RAIZ="$(cd "$(dirname "$0")/../.." && pwd)"
BIN="$(ls -d /usr/lib/postgresql/*/bin | tail -1)"
DIR="$(mktemp -d)"; chmod 755 "$DIR"
COMO=(); [ "$(id -u)" = 0 ] && { chown postgres "$DIR"; COMO=(runuser -u postgres --); }
fim() { "${COMO[@]}" "$BIN/pg_ctl" -D "$DIR/d" -m immediate stop >/dev/null 2>&1 || true; rm -rf "$DIR"; }
trap fim EXIT
"${COMO[@]}" "$BIN/initdb" -D "$DIR/d" -U postgres -A trust >/dev/null
"${COMO[@]}" "$BIN/pg_ctl" -D "$DIR/d" -w -l "$DIR/log" -o "-k $DIR -c listen_addresses=" start >/dev/null
q() { "$BIN/psql" -h "$DIR" -U postgres -XqAt -v ON_ERROR_STOP=1 "$@"; }

# Imitação mínima do Supabase. eh_admin/minha_role aqui são dublês controlados pelo teste.
q <<'SQL'
create role anon; create role authenticated;
alter default privileges in schema public grant all on tables to authenticated;
alter default privileges in schema public grant execute on functions to anon, authenticated;
create function public.minha_role() returns text language sql stable as $$ select coalesce(current_setting('teste.role', true), '') $$;
create function public.eh_admin() returns boolean language sql stable as $$ select public.minha_role() = 'admin' $$;
SQL
q -f "$RAIZ"/supabase/migrations/20261229000000_aniversario_vs_skymall.sql

FALHAS=0
confere() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "ERRO $1: esperado [$3], veio [$2]"; FALHAS=1; fi; }
como() { q -c "set role $1; $2" 2>&1 | sed -n 's/^ERROR: *//p' | head -1; }
insere() { echo "insert into aniversario_vs_inscricoes(nome,whatsapp,aluno_vs_gold,aulas) values ('$1','$2',true,'$3')"; }
situ() { q -c "set role anon; select situacao||coalesce(':'||restantes,'') from aniversario_vs_vagas() where id='$1'"; }

confere "vagas indefinidas: em breve" "$(situ yoga)" "em_breve"
confere "vagas indefinidas: banco recusa" "$(como anon "$(insere 'Ana Um' 5543999990001 '{yoga}')")" "aula_fechada"
q -c "update aniversario_vs_aulas set vagas = case id when 'yoga' then 2 else 5 end"
confere "visitante se inscreve em duas aulas" "$(como anon "$(insere 'Ana Um' 5543999990001 '{yoga,danca,yoga}')")" ""
confere "contagem desce uma vez" "$(situ yoga)$(situ danca)" "aberta:1aberta:4"
confere "mesma pessoa não repete" "$(como anon "$(insere '  ana  UM ' 5543999990001 '{alongamento}')")" "ja_inscrito"
confere "outra pessoa, mesmo WhatsApp" "$(como anon "$(insere 'Bia Dois' 5543999990001 '{yoga}')")" ""
confere "esgotou" "$(situ yoga)" "esgotada:0"
confere "esgotada recusa" "$(como anon "$(insere 'Caio' 5543999990003 '{yoga,danca}')")" "aula_esgotada"
confere "recusa não grava parcial" "$(situ danca)" "aberta:4"
confere "aula inexistente" "$(como anon "$(insere 'Caio' 5543999990003 '{xis}')")" "aula_invalida"
confere "sem aula" "$(como anon "$(insere 'Caio' 5543999990003 '{}')")" "aula_invalida"
case "$(como anon "$(insere 'Caio' 123 '{danca}')")" in *check\ constraint*) r=sim;; *) r=nao;; esac
confere "WhatsApp inválido recusado" "$r" "sim"
for alvo in "select * from aniversario_vs_inscricoes" "update aniversario_vs_inscricoes set nome='x'" "delete from aniversario_vs_inscricoes"; do
  confere "visitante barrado: ${alvo%% *}" "$(como anon "$alvo")" "permission denied for table aniversario_vs_inscricoes"
done
confere "visitante não muda vagas" "$(como anon "update aniversario_vs_aulas set vagas=99")" "permission denied for table aniversario_vs_aulas"
confere "logado não muda vagas" "$(como authenticated "update aniversario_vs_aulas set vagas=99")" "permission denied for table aniversario_vs_aulas"
le() { q -c "set teste.role='$1'; set role authenticated; select count(*) from aniversario_vs_inscricoes"; }
confere "aluno logado não lê" "$(le user)" "0"
confere "professor não lê" "$(le professor)" "0"
confere "admin lê" "$(le admin)" "2"
q -c "update aniversario_vs_aulas set encerra_em = now() - interval '1 minute' where id='danca'"
confere "encerrada" "$(situ danca)$(como anon "$(insere 'Caio' 5543999990003 '{danca}')")" "encerrada:4aula_fechada"

# Corrida: 30 envios simultâneos para 5 vagas.
for i in $(seq 10 39); do q -c "set role anon; $(insere "Pessoa $i" "55439888800$i" '{alongamento}')" >/dev/null 2>&1 & P[$i]=$!; done
for p in "${P[@]}"; do wait "$p" || true; done
confere "corrida: 30 envios, 5 vagas" "$(q -c "select count(*) from aniversario_vs_inscricoes where 'alongamento'=any(aulas)")" "5"
exit $FALHAS
