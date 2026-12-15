-- =============================================================================
-- Migratie 04: de niet-maker mag alvast dingen aan zijn eigen kant klaarzetten
-- en voorstellen, zolang het voorstel nog nooit is voorgesteld.
-- Alleen nodig voor een database waarin 01_schema.sql al eerder is uitgevoerd.
-- Uitvoeren in de SQL Editor (hele bestand kopiëren, niet uit een diff-weergave).
-- =============================================================================

alter table public.trades add column ever_proposed boolean not null default false;

-- Bestaande voorstellen die niet meer 'in opzet' staan, zijn al eens voorgesteld.
update public.trades set ever_proposed = true where status <> 'draft';

drop function private.assert_can_edit(public.trades, uuid);
drop function private.mark_changed(bigint, uuid);

-- Mag p_me (de niet-maker) alvast klaarzetten en voorstellen?
create function private.can_prepare(p_trade public.trades, p_me uuid)
returns boolean
language sql
immutable
as $$
  select p_trade.status = 'draft'
     and not p_trade.ever_proposed
     and p_trade.created_by <> p_me;
$$;

-- Controleert of jij een regel aan de kant van p_offered_by nu mag aanpassen.
-- * Wie aan de beurt is mag bij 'draft' en 'rejected' beide kanten aanpassen.
-- * Zolang het voorstel nog nooit is voorgesteld, mag de niet-maker alvast dingen
--   aan zijn eigen kant klaarzetten; de maker blijft dan aan de beurt.
-- Geeft true terug bij zo'n klaarzet-wijziging (de beurt verandert dan niet).
create function private.assert_can_edit(p_trade public.trades, p_me uuid, p_offered_by uuid)
returns boolean
language plpgsql
set search_path = ''
as $$
begin
  if p_trade.status = 'accepted' then
    perform private.fail('Deze deal is al bereikt en kan niet meer worden aangepast.');
  elsif p_trade.status = 'proposed' then
    perform private.fail('Deze deal is voorgesteld. Wijs hem eerst af (of trek hem in) voordat je iets aanpast.');
  elsif p_trade.turn_user_id = p_me then
    return false;
  elsif private.can_prepare(p_trade, p_me) then
    if p_offered_by is distinct from p_me then
      perform private.fail('Je kunt alleen dingen aan je eigen kant klaarzetten.');
    end if;
    return true;
  else
    perform private.fail('Je bent niet aan de beurt.');
  end if;
  return false;
end;
$$;

-- Na elke wijziging aan de regels: terug naar 'draft' met de wijziger aan de beurt.
-- Bij klaarzetten (p_prepare) verandert alleen updated_at.
create function private.mark_changed(p_trade_id bigint, p_me uuid, p_prepare boolean)
returns void
language sql
set search_path = ''
as $$
  update public.trades
     set status = 'draft',
         turn_user_id = case when p_prepare then turn_user_id else p_me end,
         proposed_by = case when p_prepare then proposed_by else null end,
         updated_at = now()
   where id = p_trade_id;
$$;

revoke all on all functions in schema private from public, anon, authenticated;

-- Voegt een label toe aan de kant van p_offered_by.
-- Staat hetzelfde label (zelfde tekst en emoji) daar al, dan gaat het aantal +1.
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
  v_prepare boolean := private.assert_can_edit(v_trade, v_me, p_offered_by);
begin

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

  perform private.mark_changed(p_trade_id, v_me, v_prepare);
end;
$$;

-- Zet het aantal van een regel; 0 verwijdert de regel.
create or replace function public.set_trade_line_quantity(p_line_id bigint, p_quantity integer)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_me       uuid := private.current_user_id();
  v_trade_id   bigint;
  v_offered_by uuid;
  v_trade      public.trades;
  v_prepare    boolean;
begin
  select trade_id, offered_by into v_trade_id, v_offered_by from public.trade_lines where id = p_line_id;
  if v_trade_id is null then
    perform private.fail('Deze regel bestaat niet meer. Vernieuw het voorstel.');
  end if;

  v_trade := private.lock_trade(v_trade_id);
  v_prepare := private.assert_can_edit(v_trade, v_me, v_offered_by);

  if p_quantity is null or p_quantity < 0 or p_quantity > 999 then
    perform private.fail('Het aantal moet tussen 0 en 999 liggen.');
  elsif p_quantity = 0 then
    delete from public.trade_lines where id = p_line_id;
  else
    update public.trade_lines set quantity = p_quantity where id = p_line_id;
  end if;

  perform private.mark_changed(v_trade_id, v_me, v_prepare);
end;
$$;

-- 'Deal!' bij 'draft': voorstellen door wie aan de beurt is (de laatste wijziger).
-- 'Deal voorstellen': zolang het nog nooit is voorgesteld, mag ook de niet-maker voorstellen.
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
  elsif v_trade.turn_user_id is distinct from v_me and not private.can_prepare(v_trade, v_me) then
    perform private.fail('Je bent niet aan de beurt.');
  elsif not exists (select 1 from public.trade_lines where trade_id = p_trade_id) then
    perform private.fail('Een deal moet minstens één ding bevatten.');
  end if;

  update public.trades
     set status = 'proposed',
         proposed_by = v_me,
         ever_proposed = true,
         turn_user_id = private.other_user_id(v_me),
         updated_at = now()
   where id = p_trade_id;
end;
$$;
