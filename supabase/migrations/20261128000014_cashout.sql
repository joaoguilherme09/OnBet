-- =====================================================================
-- ON BETS — Cashout (encerrar a aposta antes do fim)
-- ---------------------------------------------------------------------
-- Aposta simples: devolve o valor apostado, desde que a partida ainda
-- não tenha começado (evento sem partida: enquanto aceita palpites).
--
-- Múltipla: só enquanto nenhum palpite dela foi perdido e ainda há
-- palpite pendente. O valor é o apostado × as odds dos palpites que já
-- bateram (anulados valem 1,00):
--   * nenhum bateu ainda      → devolve o valor apostado
--   * 1 bateu (odd 1,80)      → valor × 1,80
--   * 2 bateram (1,80 e 2,10) → valor × 1,80 × 2,10
--
-- A aposta fica com status 'cashout' e não é mais apurada. Os palpites
-- da múltipla continuam recebendo o resultado (só para exibição).
--
-- Obs.: o valor novo do enum não pode ser usado como constante nesta
-- mesma transação, por isso as checagens comparam status::text.
-- =====================================================================

alter type public.prediction_status add value if not exists 'cashout';

-- ---------------------------------------------------------------------
-- Estados válidos com cashout
-- ---------------------------------------------------------------------
alter table public.predictions drop constraint predictions_payout_state;
alter table public.predictions add constraint predictions_payout_state check (
  (status::text = 'pending' and payout = 0 and settled_at is null)
  or (status::text = 'lost'    and payout = 0 and settled_at is not null)
  or (status::text = 'won'     and payout = potential_payout and settled_at is not null)
  or (status::text = 'void'    and payout = stake and settled_at is not null)
  or (status::text = 'cashout' and payout = stake and settled_at is not null)
);

alter table public.parlays drop constraint parlays_payout_state;
alter table public.parlays add constraint parlays_payout_state check (
  (status::text = 'pending' and payout = 0 and settled_at is null)
  or (status::text = 'lost'    and payout = 0 and settled_at is not null)
  or (status::text = 'won'     and payout > 0 and payout <= potential_payout and settled_at is not null)
  or (status::text = 'void'    and payout = stake and settled_at is not null)
  or (status::text = 'cashout' and payout >= stake and payout <= potential_payout and settled_at is not null)
);

-- ---------------------------------------------------------------------
-- Cashout da aposta simples
-- ---------------------------------------------------------------------
create or replace function public.cashout_prediction(p_prediction_id uuid)
returns public.predictions
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid   uuid := auth.uid();
  v_pred  public.predictions;
  v_event public.prediction_events;
  v_match public.matches;
begin
  if v_uid is null then
    raise exception 'Entre na sua conta para fazer o cashout';
  end if;

  select * into v_pred from public.predictions where id = p_prediction_id;
  if not found or v_pred.user_id <> v_uid then
    raise exception 'Aposta não encontrada';
  end if;

  -- mesma ordem da apuração (evento antes do palpite): evita corrida e deadlock
  select * into v_event from public.prediction_events where id = v_pred.event_id for share;
  select * into v_pred from public.predictions where id = p_prediction_id for update;

  if v_pred.status <> 'pending' then
    raise exception 'Esta aposta já foi encerrada';
  end if;
  if v_event.status not in ('open', 'closed') then
    raise exception 'O resultado deste evento já saiu';
  end if;

  if v_event.match_id is not null then
    select * into v_match from public.matches where id = v_event.match_id;
    if v_match.status <> 'scheduled'
       or (v_match.scheduled_at is not null and now() >= v_match.scheduled_at) then
      raise exception 'A partida já começou: cashout indisponível';
    end if;
  elsif v_event.status <> 'open' or now() >= v_event.closes_at then
    raise exception 'O evento já fechou: cashout indisponível';
  end if;

  update public.predictions
    set status = 'cashout', payout = v_pred.stake, settled_at = now()
    where id = v_pred.id
    returning * into v_pred;

  perform public._wallet_move(v_uid, 'credit', 'refund', v_pred.stake,
    'Cashout: ' || v_event.title, v_pred.id, null);

  return v_pred;
end;
$$;

-- ---------------------------------------------------------------------
-- Cashout da múltipla
-- ---------------------------------------------------------------------
create or replace function public.cashout_parlay(p_parlay_id uuid)
returns public.parlays
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid      uuid := auth.uid();
  v_parlay   public.parlays;
  v_event_id uuid;
  v_lost     int;
  v_pending  int;
  v_won      int;
  v_odds     numeric := 1;
  v_leg_odds numeric;
  v_value    bigint;
begin
  if v_uid is null then
    raise exception 'Entre na sua conta para fazer o cashout';
  end if;

  select * into v_parlay from public.parlays where id = p_parlay_id;
  if not found or v_parlay.user_id <> v_uid then
    raise exception 'Múltipla não encontrada';
  end if;

  -- trava os eventos antes da múltipla (mesma ordem da apuração)
  for v_event_id in
    select event_id from public.parlay_legs where parlay_id = p_parlay_id order by event_id
  loop
    perform 1 from public.prediction_events where id = v_event_id for share;
  end loop;

  select * into v_parlay from public.parlays where id = p_parlay_id for update;
  if v_parlay.status <> 'pending' then
    raise exception 'Esta múltipla já foi encerrada';
  end if;

  select count(*) filter (where status = 'lost'),
         count(*) filter (where status = 'pending'),
         count(*) filter (where status = 'won')
    into v_lost, v_pending, v_won
  from public.parlay_legs where parlay_id = p_parlay_id;

  if v_lost > 0 then
    raise exception 'Um palpite da múltipla já perdeu: cashout indisponível';
  end if;
  if v_pending = 0 then
    raise exception 'Todos os palpites já têm resultado: cashout indisponível';
  end if;

  -- valor apostado × odds que já bateram (mesmo arredondamento da apuração)
  for v_leg_odds in
    select odds_snapshot from public.parlay_legs where parlay_id = p_parlay_id and status = 'won'
  loop
    v_odds := v_odds * v_leg_odds;
  end loop;
  v_odds := round(v_odds, 2);
  v_value := least(greatest(floor(v_parlay.stake * v_odds)::bigint, v_parlay.stake), v_parlay.potential_payout);

  update public.parlays
    set status = 'cashout', payout = v_value, settled_at = now()
    where id = p_parlay_id
    returning * into v_parlay;

  if v_won = 0 then
    perform public._wallet_move(v_uid, 'credit', 'refund', v_value,
      'Cashout da múltipla: valor devolvido', p_parlay_id, null);
  else
    perform public._wallet_move(v_uid, 'credit', 'payout', v_value,
      'Cashout da múltipla: ' || v_won || ' acerto(s) @ ' || v_odds, p_parlay_id, null);
  end if;

  return v_parlay;
end;
$$;

revoke execute on function public.cashout_prediction(uuid), public.cashout_parlay(uuid) from public, anon;
grant execute on function public.cashout_prediction(uuid), public.cashout_parlay(uuid) to authenticated;

-- ---------------------------------------------------------------------
-- Estatísticas: cashout conta como aposta encerrada com retorno
-- ---------------------------------------------------------------------
create or replace function public.get_my_stats()
returns json
language sql
stable
security definer
set search_path = ''
as $$
  with mine as (
    select status::text as status, stake, payout, odds_snapshot as odds from public.predictions where user_id = auth.uid()
    union all
    select status::text, stake, payout, total_odds from public.parlays where user_id = auth.uid()
  )
  select json_build_object(
    'total',    count(*),
    'pending',  count(*) filter (where status = 'pending'),
    'won',      count(*) filter (where status = 'won'),
    'lost',     count(*) filter (where status = 'lost'),
    'void',     count(*) filter (where status = 'void'),
    'cashout',  count(*) filter (where status = 'cashout'),
    'staked',   coalesce(sum(stake), 0),
    'staked_settled', coalesce(sum(stake) filter (where status <> 'pending'), 0),
    'returned', coalesce(sum(payout) filter (where status in ('won', 'void', 'cashout')), 0),
    'hit_rate', case when count(*) filter (where status in ('won', 'lost')) = 0 then null
                     else round(100.0 * count(*) filter (where status = 'won')
                                / count(*) filter (where status in ('won', 'lost')), 1) end,
    'best_odds_won', max(odds) filter (where status = 'won')
  )
  from mine;
$$;
