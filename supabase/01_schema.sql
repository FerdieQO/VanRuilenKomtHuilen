-- =============================================================================
-- Van ruilen komt huilen - databaseschema
-- Uitvoeren in Supabase: SQL Editor > New query > plakken > Run.
-- Het script is bedoeld voor een lege database (eenmalig uitvoeren).
-- =============================================================================
-- Opzet:
--   * profiles     : de twee gebruikers (voornaam), gekoppeld aan auth.users
--   * labels       : gedeelde lijst met ruilbare labels (tekst + optionele emoji)
--   * trades       : ruilsessies met status en wie er aan de beurt is
--   * trade_lines  : regels in een sessie; offered_by = wie het label weggeeft
--
-- Labels worden direct via de Data API beheerd (RLS: alleen ingelogde gebruikers).
-- Sessies en regels zijn alleen leesbaar via de Data API; elke wijziging loopt via
-- een functie hieronder, zodat de ruilregels in de database worden afgedwongen.
-- =============================================================================

create type public.trade_status as enum ('draft', 'proposed', 'rejected', 'accepted');

create table public.profiles (
  id         uuid primary key references auth.users (id) on delete cascade,
  first_name text not null check (char_length(trim(first_name)) between 1 and 50)
);

create table public.labels (
  id         bigint generated always as identity primary key,
  text       text not null check (char_length(text) between 1 and 50 and text = trim(text)),
  emoji      text check (emoji is null or char_length(emoji) between 1 and 16),
  created_at timestamptz not null default now()
);

-- Dezelfde labeltekst mag maar één keer voorkomen (hoofdletterongevoelig).
create unique index labels_text_unique on public.labels (lower(text));

create table public.trades (
  id           bigint generated always as identity primary key,
  name         text not null check (char_length(name) between 1 and 25 and name = trim(name)),
  status       public.trade_status not null default 'draft',
  created_by   uuid not null references public.profiles (id),
  turn_user_id uuid references public.profiles (id),  -- null zodra de deal bereikt is
  proposed_by  uuid references public.profiles (id),  -- gevuld bij 'proposed' en 'rejected'
  ever_proposed boolean not null default false,        -- al eens voorgesteld?
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now()
);

create table public.trade_lines (
  id          bigint generated always as identity primary key,
  trade_id    bigint not null references public.trades (id) on delete cascade,
  offered_by  uuid not null references public.profiles (id),
  label_id    bigint references public.labels (id) on delete set null,
  -- Kopie van het label op het moment van toevoegen: latere wijzigingen of
  -- verwijderingen van het label veranderen bestaande sessies niet.
  label_text  text not null,
  label_emoji text,
  quantity    integer not null default 1 check (quantity between 1 and 999),
  created_at  timestamptz not null default now()
);

create index trade_lines_trade_id_idx on public.trade_lines (trade_id);

-- -----------------------------------------------------------------------------
-- Toegang: Row Level Security + expliciete grants
-- -----------------------------------------------------------------------------
alter table public.profiles    enable row level security;
alter table public.labels      enable row level security;
alter table public.trades      enable row level security;
alter table public.trade_lines enable row level security;

revoke all on public.profiles, public.labels, public.trades, public.trade_lines from anon, authenticated;
grant select on public.profiles, public.trades, public.trade_lines to authenticated;
grant select, insert, update, delete on public.labels to authenticated;

create policy "ingelogd mag profielen lezen" on public.profiles
  for select to authenticated using (true);

create policy "ingelogd mag labels lezen" on public.labels
  for select to authenticated using (true);
create policy "ingelogd mag labels toevoegen" on public.labels
  for insert to authenticated with check (true);
create policy "ingelogd mag labels wijzigen" on public.labels
  for update to authenticated using (true) with check (true);
create policy "ingelogd mag labels verwijderen" on public.labels
  for delete to authenticated using (true);

create policy "ingelogd mag sessies lezen" on public.trades
  for select to authenticated using (true);
create policy "ingelogd mag sessieregels lezen" on public.trade_lines
  for select to authenticated using (true);

-- -----------------------------------------------------------------------------
-- Interne hulpfuncties (niet via de API bereikbaar)
-- -----------------------------------------------------------------------------
create schema private;
revoke all on schema private from public, anon, authenticated;

-- Fouten met een Nederlandse melding; de app toont deze tekst letterlijk.
create function private.fail(p_message text)
returns void
language plpgsql
as $$
begin
  raise exception using errcode = 'P0001', message = p_message;
end;
$$;

-- De ingelogde gebruiker; faalt als er geen profiel is.
create function private.current_user_id()
returns uuid
language plpgsql
stable
set search_path = ''
as $$
declare
  v_id uuid := auth.uid();
begin
  if v_id is null or not exists (select 1 from public.profiles where id = v_id) then
    perform private.fail('Je profiel ontbreekt. Voeg je voornaam toe in Supabase.');
  end if;
  return v_id;
end;
$$;

-- De andere gebruiker van de twee.
create function private.other_user_id(p_me uuid)
returns uuid
language plpgsql
stable
set search_path = ''
as $$
declare
  v_other uuid;
begin
  select id into v_other from public.profiles where id <> p_me limit 1;
  if v_other is null then
    perform private.fail('Er is nog geen tweede gebruiker.');
  end if;
  return v_other;
end;
$$;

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

-- Haalt een sessie op en vergrendelt de rij tot het einde van de transactie.
create function private.lock_trade(p_trade_id bigint)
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

-- -----------------------------------------------------------------------------
-- API-functies (aan te roepen via supabase.rpc)
-- -----------------------------------------------------------------------------

-- Nieuwe sessie: status 'draft', maker is aan de beurt.
create function public.create_trade(p_name text)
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

-- Voegt een label toe aan de kant van p_offered_by.
-- Staat hetzelfde label (zelfde tekst en emoji) daar al, dan gaat het aantal +1.
create function public.add_trade_line(p_trade_id bigint, p_label_id bigint, p_offered_by uuid)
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
create function public.set_trade_line_quantity(p_line_id bigint, p_quantity integer)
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
create function public.propose_trade(p_trade_id bigint)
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

-- 'Deal!' bij 'proposed': de ontvanger accepteert.
create function public.accept_trade(p_trade_id bigint)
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

-- 'Geen deal...' bij 'proposed': de ontvanger wijst af en mag daarna een tegenbod doen.
create function public.reject_trade(p_trade_id bigint)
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

-- 'Intrekken': de voorsteller trekt een voorgestelde of afgewezen deal in.
create function public.withdraw_trade(p_trade_id bigint)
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

-- Verwijderen: alleen de maker, in elke status.
create function public.delete_trade(p_trade_id bigint)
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

revoke all on function public.create_trade(text)                         from public, anon;
revoke all on function public.add_trade_line(bigint, bigint, uuid)       from public, anon;
revoke all on function public.set_trade_line_quantity(bigint, integer)   from public, anon;
revoke all on function public.propose_trade(bigint)                      from public, anon;
revoke all on function public.accept_trade(bigint)                       from public, anon;
revoke all on function public.reject_trade(bigint)                       from public, anon;
revoke all on function public.withdraw_trade(bigint)                     from public, anon;
revoke all on function public.delete_trade(bigint)                       from public, anon;

grant execute on function public.create_trade(text)                       to authenticated;
grant execute on function public.add_trade_line(bigint, bigint, uuid)     to authenticated;
grant execute on function public.set_trade_line_quantity(bigint, integer) to authenticated;
grant execute on function public.propose_trade(bigint)                    to authenticated;
grant execute on function public.accept_trade(bigint)                     to authenticated;
grant execute on function public.reject_trade(bigint)                     to authenticated;
grant execute on function public.withdraw_trade(bigint)                   to authenticated;
grant execute on function public.delete_trade(bigint)                     to authenticated;
