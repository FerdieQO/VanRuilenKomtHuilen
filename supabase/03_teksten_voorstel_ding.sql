-- =============================================================================
-- Migratie 03: teksten in foutmeldingen ("sessie" -> "voorstel", "label" -> "ding").
-- Alleen nodig voor een database waarin 01_schema.sql al eerder is uitgevoerd.
-- Uitvoeren in de SQL Editor (hele bestand kopiëren, niet uit een diff-weergave).
-- Rechten blijven behouden: 'create or replace' verandert alleen de functie-inhoud.
-- =============================================================================

create or replace function private.lock_trade(p_trade_id bigint)
returns public.trades
language plpgsql
set search_path = ''
as $$
declare
  v_trade public.trades;
begin
  select * into v_trade from public.trades where id = p_trade_id for update;
  if not found then
    perform private.fail('Dit voorstel bestaat niet meer.');
  end if;
  return v_trade;
end;
$$;

create or replace function public.create_trade(p_name text)
returns bigint
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_me   uuid := private.current_user_id();
  v_name text := trim(coalesce(p_name, ''));
  v_id   bigint;
begin
  if char_length(v_name) = 0 then
    perform private.fail('Geef het voorstel een naam.');
  elsif char_length(v_name) > 25 then
    perform private.fail('De naam mag maximaal 25 tekens zijn.');
  end if;

  insert into public.trades (name, status, created_by, turn_user_id)
  values (v_name, 'draft', v_me, v_me)
  returning id into v_id;

  return v_id;
end;
$$;

create or replace function public.add_trade_line(p_trade_id bigint, p_label_id bigint, p_offered_by uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_me    uuid := private.current_user_id();
  v_trade public.trades := private.lock_trade(p_trade_id);
  v_label public.labels;
  v_line  public.trade_lines;
begin
  perform private.assert_can_edit(v_trade, v_me);

  if not exists (select 1 from public.profiles where id = p_offered_by) then
    perform private.fail('Onbekende gebruiker.');
  end if;

  select * into v_label from public.labels where id = p_label_id;
  if not found then
    perform private.fail('Dit ding bestaat niet meer.');
  end if;

  select * into v_line
    from public.trade_lines
   where trade_id = p_trade_id
     and offered_by = p_offered_by
     and label_id = v_label.id
     and label_text = v_label.text
     and label_emoji is not distinct from v_label.emoji
   limit 1;

  if found then
    if v_line.quantity >= 999 then
      perform private.fail('Het maximale aantal is 999.');
    end if;
    update public.trade_lines set quantity = quantity + 1 where id = v_line.id;
  else
    insert into public.trade_lines (trade_id, offered_by, label_id, label_text, label_emoji)
    values (p_trade_id, p_offered_by, v_label.id, v_label.text, v_label.emoji);
  end if;

  perform private.mark_changed(p_trade_id, v_me);
end;
$$;

create or replace function public.set_trade_line_quantity(p_line_id bigint, p_quantity integer)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_me       uuid := private.current_user_id();
  v_trade_id bigint;
  v_trade    public.trades;
begin
  select trade_id into v_trade_id from public.trade_lines where id = p_line_id;
  if v_trade_id is null then
    perform private.fail('Deze regel bestaat niet meer. Vernieuw het voorstel.');
  end if;

  v_trade := private.lock_trade(v_trade_id);
  perform private.assert_can_edit(v_trade, v_me);

  if p_quantity is null or p_quantity < 0 or p_quantity > 999 then
    perform private.fail('Het aantal moet tussen 0 en 999 liggen.');
  elsif p_quantity = 0 then
    delete from public.trade_lines where id = p_line_id;
  else
    update public.trade_lines set quantity = p_quantity where id = p_line_id;
  end if;

  perform private.mark_changed(v_trade_id, v_me);
end;
$$;

create or replace function public.propose_trade(p_trade_id bigint)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_me    uuid := private.current_user_id();
  v_trade public.trades := private.lock_trade(p_trade_id);
begin
  if v_trade.status <> 'draft' then
    perform private.fail('Deze deal kan nu niet worden voorgesteld.');
  elsif v_trade.turn_user_id is distinct from v_me then
    perform private.fail('Je bent niet aan de beurt.');
  elsif not exists (select 1 from public.trade_lines where trade_id = p_trade_id) then
    perform private.fail('Een deal moet minstens één ding bevatten.');
  end if;

  update public.trades
     set status = 'proposed',
         proposed_by = v_me,
         turn_user_id = private.other_user_id(v_me),
         updated_at = now()
   where id = p_trade_id;
end;
$$;

create or replace function public.accept_trade(p_trade_id bigint)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_me    uuid := private.current_user_id();
  v_trade public.trades := private.lock_trade(p_trade_id);
begin
  if v_trade.status <> 'proposed' then
    perform private.fail('Er staat geen deal open om te accepteren.');
  elsif v_trade.turn_user_id is distinct from v_me then
    perform private.fail('Je bent niet aan de beurt.');
  end if;

  update public.trades
     set status = 'accepted', turn_user_id = null, updated_at = now()
   where id = p_trade_id;
end;
$$;

create or replace function public.reject_trade(p_trade_id bigint)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_me    uuid := private.current_user_id();
  v_trade public.trades := private.lock_trade(p_trade_id);
begin
  if v_trade.status <> 'proposed' then
    perform private.fail('Er staat geen deal open om af te wijzen.');
  elsif v_trade.turn_user_id is distinct from v_me then
    perform private.fail('Je bent niet aan de beurt.');
  end if;

  update public.trades
     set status = 'rejected', updated_at = now()  -- afwijzer blijft aan de beurt
   where id = p_trade_id;
end;
$$;

create or replace function public.withdraw_trade(p_trade_id bigint)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_me    uuid := private.current_user_id();
  v_trade public.trades := private.lock_trade(p_trade_id);
begin
  if v_trade.status not in ('proposed', 'rejected') then
    perform private.fail('Er is geen deal om in te trekken.');
  elsif v_trade.proposed_by is distinct from v_me then
    perform private.fail('Alleen degene die de deal voorstelde kan hem intrekken.');
  end if;

  update public.trades
     set status = 'draft', turn_user_id = v_me, proposed_by = null, updated_at = now()
   where id = p_trade_id;
end;
$$;

create or replace function public.delete_trade(p_trade_id bigint)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_me    uuid := private.current_user_id();
  v_trade public.trades := private.lock_trade(p_trade_id);
begin
  if v_trade.created_by <> v_me then
    perform private.fail('Alleen degene die het voorstel heeft aangemaakt kan het verwijderen.');
  end if;

  delete from public.trades where id = p_trade_id;
end;
$$;
