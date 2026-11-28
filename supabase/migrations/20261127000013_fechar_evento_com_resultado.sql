-- =====================================================================
-- ON BETS — Resultado da partida fecha os eventos dela
-- ---------------------------------------------------------------------
-- Assim que a partida fica "finalizada" (resultado colocado), todos os
-- eventos abertos dela passam para "fechado" sozinhos. E enquanto a
-- partida estiver finalizada, nenhum evento dela pode ser aberto (nem
-- reaberto, nem criado já aberto).
--
-- A apuração continua igual: settle_event/void_event aceitam evento
-- aberto ou fechado.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. Partida finalizada → fecha os eventos abertos dela
-- ---------------------------------------------------------------------
create or replace function public.close_events_on_match_finished()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.status = 'finished' then
    update public.prediction_events
      set status = 'closed'
      where match_id = new.id and status = 'open';
  end if;
  return null;
end;
$$;

revoke execute on function public.close_events_on_match_finished() from public, anon, authenticated;

create trigger matches_close_events
  after insert or update of status on public.matches
  for each row execute function public.close_events_on_match_finished();

-- ---------------------------------------------------------------------
-- 2. Evento de partida finalizada não pode ficar aberto
-- ---------------------------------------------------------------------
create or replace function public.guard_event_open_after_result()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.status = 'open'
  and new.match_id is not null
  and exists (select 1 from public.matches m where m.id = new.match_id and m.status = 'finished') then
    raise exception 'O resultado desta partida já foi colocado: o evento fica fechado' using errcode = 'P0001';
  end if;
  return new;
end;
$$;

create trigger prediction_events_open_after_result
  before insert or update of status, match_id on public.prediction_events
  for each row execute function public.guard_event_open_after_result();

-- ---------------------------------------------------------------------
-- 3. Fecha o que já está aberto em partidas que já têm resultado
-- ---------------------------------------------------------------------
update public.prediction_events e
  set status = 'closed'
  from public.matches m
  where m.id = e.match_id and m.status = 'finished' and e.status = 'open';
