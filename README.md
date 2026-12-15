# Van ruilen komt huilen

Een kleine web-app (PWA) waarmee twee vaste personen dingen met elkaar ruilen, naar
voorbeeld van het ruilvenster uit OldSchool RuneScape. Asynchroon: je ziet wijzigingen
van de ander zodra je de app opent of op ↻ drukt.

**Stack:** Vue 3 + TypeScript + Vite · Supabase (Postgres + Auth) · GitHub Pages · vite-plugin-pwa

---

## Hoe het werkt

### Dingen

In de code en database heten ze `labels`; in de app altijd "ding" / "dingen".

- Gedeelde lijst, beide gebruikers beheren hem (toevoegen, wijzigen, verwijderen), ook direct vanuit een voorstel via "+ Ding".
- Tekst van maximaal 50 tekens, optioneel één emoji. Een tekst mag maar één keer voorkomen.
- Volgorde: zoals ze zijn toegevoegd.
- Een ding in een voorstel is een kopie: als je het ding later wijzigt of verwijdert,
  blijft het in bestaande voorstellen staan zoals het was.

### Voorstellen

In de code en database heten ze `trades`; in de app altijd "voorstel" / "voorstellen".

- De maker kiest een naam (maximaal 25 tekens). Er kunnen meerdere voorstellen tegelijk lopen.
- Links staat altijd het aanbod van degene die het voorstel heeft aangemaakt. Je eigen aanbod
  heet "Aanbod van ⟨jouw voornaam⟩", dat van de ander "Aanbod van Babe".
- Hetzelfde ding nogmaals toevoegen verhoogt het aantal. Een aantal boven 1 wordt als `3x` getoond.
- Eén kant mag leeg zijn; een volledig lege deal kan niet worden voorgesteld.
- Alleen de maker kan een voorstel verwijderen (in elke status, na bevestiging).

### Statussen en beurten

| Status | Wie mag wijzigen | 'Deal!' | 'Geen deal...' | 'Intrekken' |
|---|---|---|---|---|
| Deal in opzet | wie aan de beurt is (eerst de maker); zie *klaarzetten* | wie aan de beurt is: voorstellen | – | – |
| Deal voorgesteld | niemand | ontvanger: accepteren | ontvanger: afwijzen | voorsteller |
| Deal afgewezen | de afwijzer (tegenbod) | – | – | voorsteller |
| Deal bereikt | niemand (definitief) | – | – | – |

- **Klaarzetten:** zolang een voorstel nog nooit is voorgesteld, mag de niet-maker alvast dingen
  aan zijn eigen kant toevoegen, aanpassen en weghalen. De maker blijft aan de beurt. De niet-maker
  kan dan ook voorstellen met de knop **'Deal voorstellen'**; daarna beslist de maker.
- Elke wijziging zet de status terug op **Deal in opzet**, met de wijziger aan de beurt.
- Intrekken zet de status terug op **Deal in opzet**, met de voorsteller aan de beurt.
- Kleuren: groen = bereikt, rood = afgewezen, oranje = de rest.
- Het overzicht toont per voorstel "Jij bent aan de beurt", "Babe is aan de beurt" of "Deal!".

De regels worden afgedwongen in de database (`supabase/01_schema.sql`); de app gebruikt
dezelfde regels alleen om knoppen aan of uit te zetten (`src/lib/tradeRules.ts`).

---

## Eenmalige installatie

### 1. Supabase
1. **SQL Editor** → New query → plak de inhoud van `supabase/01_schema.sql` → **Run**.
2. **Authentication → Sign In / Providers**: zet *Allow new users to sign up* **uit**.
3. **Authentication → Users → Add user → Create new user**: maak beide accounts aan
   (e-mail + wachtwoord, vink *Auto Confirm User* aan).
4. Vul in `supabase/02_profielen.sql` de e-mailadressen en voornamen in en voer het uit in de
   SQL Editor. De laatste query moet twee rijen tonen.
5. Noteer onder **Project Settings → API Keys / Data API**: de *Project URL* en de
   *publishable key* (of de legacy *anon key*). Die zijn bedoeld om in een browser-app te staan;
   de toegang wordt geregeld door inloggen en Row Level Security.

### 2. GitHub
1. **Settings → Pages → Build and deployment → Source**: kies **GitHub Actions**.
2. **Settings → Secrets and variables → Actions → tab Variables**: maak aan:
   - `SUPABASE_URL` = de Project URL
   - `SUPABASE_KEY` = de publishable key
3. Push naar `main`. De workflow draait de databasetests, bouwt de app en zet hem op
   `https://ferdieqo.github.io/VanRuilenKomtHuilen/`.

### 3. Op de telefoons
Open de URL in Chrome op Android → menu (⋮) → **App installeren** (of *Toevoegen aan
startscherm*) → log in. Je blijft daarna ingelogd.

---

## Lokaal ontwikkelen

```bash
cp .env.example .env.local   # vul URL en key in
npm install
npm run dev                  # http://localhost:5173/VanRuilenKomtHuilen/
npm run test:db              # tests van de ruilregels (PGlite, geen Supabase nodig)
npm run build
```

## Projectstructuur

```
supabase/01_schema.sql     tabellen, Row Level Security en functies met de ruilregels
supabase/02_profielen.sql  voornamen koppelen aan de accounts
tests/                     databasetests (node:test + PGlite)
src/lib/api.ts             alle Supabase-aanroepen
src/lib/tradeRules.ts      statusteksten, kleuren en welke knoppen actief zijn
src/lib/session.ts         ingelogde gebruiker en profielen
src/views/                 Inloggen, Voorstellen, Ruilvenster, Dingen
```

## Goed om te weten
- **Gratis Supabase pauzeert na een week zonder gebruik.** Je krijgt vooraf een mail. In de app
  zie je dan "Kan geen verbinding maken met de database." Zet het project weer aan via het
  Supabase-dashboard (*Resume project*); er gaat geen data verloren.
- Een voornaam wijzigen: pas `02_profielen.sql` aan en voer het opnieuw uit.
