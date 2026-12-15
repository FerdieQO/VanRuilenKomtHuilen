-- =============================================================================
-- Voornamen koppelen aan de twee accounts.
-- 1. Maak eerst beide accounts aan: Authentication > Users > Add user > Create new user
--    (vink "Auto Confirm User" aan).
-- 2. Vervang hieronder de e-mailadressen en voornamen en voer dit script uit
--    in de SQL Editor. Je kunt het later opnieuw uitvoeren om een naam te wijzigen.
-- =============================================================================

insert into public.profiles (id, first_name)
select id, 'Ferdie' from auth.users where email = 'jouw-email@voorbeeld.nl'
on conflict (id) do update set first_name = excluded.first_name;

insert into public.profiles (id, first_name)
select id, 'VoornaamPartner' from auth.users where email = 'partner-email@voorbeeld.nl'
on conflict (id) do update set first_name = excluded.first_name;

-- Controle: hier moeten precies twee rijen uitkomen.
select p.first_name, u.email
from public.profiles p
join auth.users u on u.id = p.id;
