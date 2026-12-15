// Tests voor supabase/01_schema.sql met PGlite (Postgres in-process).
// Draaien: npm run test:db
import { test, before } from 'node:test'
import assert from 'node:assert/strict'
import { readFile } from 'node:fs/promises'
import { PGlite } from '@electric-sql/pglite'

const FERDIE = '11111111-1111-1111-1111-111111111111'
const BABE = '22222222-2222-2222-2222-222222222222'

// Nabootsing van wat Supabase standaard heeft: rollen, auth.users en auth.uid().
const SUPABASE_STUB = `
  create role anon nologin;
  create role authenticated nologin;
  create schema auth;
  grant usage on schema auth to anon, authenticated;
  create table auth.users (id uuid primary key, email text);
  create function auth.uid() returns uuid language sql stable as $$
    select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid
  $$;
  grant execute on function auth.uid() to anon, authenticated;
  grant usage on schema public to anon, authenticated;
`

let db

before(async () => {
  db = new PGlite()
  await db.exec(SUPABASE_STUB)
  await db.exec(await readFile(new URL('../supabase/01_schema.sql', import.meta.url), 'utf8'))
  await db.exec(`
    insert into auth.users (id, email) values ('${FERDIE}', 'f@x.nl'), ('${BABE}', 'b@x.nl');
    insert into public.profiles (id, first_name) values ('${FERDIE}', 'Ferdie'), ('${BABE}', 'Partner');
  `)
})

/** Voert SQL uit als ingelogde gebruiker (rol authenticated). */
async function as(userId, sql, params = []) {
  await db.exec(`reset role; select set_config('request.jwt.claim.sub', '${userId}', false); set role authenticated;`)
  try {
    return await db.query(sql, params)
  } finally {
    await db.exec('reset role;')
  }
}

async function expectError(promise, fragment) {
  await assert.rejects(promise, (err) => {
    assert.match(err.message, new RegExp(fragment))
    return true
  })
}

async function trade(id) {
  const { rows } = await db.query('select * from public.trades where id = $1', [id])
  return rows[0]
}

async function lines(id) {
  const { rows } = await db.query('select * from public.trade_lines where trade_id = $1 order by id', [id])
  return rows
}

async function newLabel(userId, text, emoji = null) {
  const { rows } = await as(userId, 'insert into public.labels (text, emoji) values ($1, $2) returning id', [text, emoji])
  return rows[0].id
}

async function newTrade(userId, name = 'Test') {
  const { rows } = await as(userId, 'select public.create_trade($1) as id', [name])
  return rows[0].id
}

test('anon kan niets lezen of aanroepen', async () => {
  await db.exec(`set role anon;`)
  try {
    await expectError(db.query('select * from public.labels'), 'permission denied')
    await expectError(db.query(`select public.create_trade('x')`), 'permission denied')
  } finally {
    await db.exec('reset role;')
  }
})

test('labels: toevoegen, unieke tekst (hoofdletterongevoelig), max 50 tekens', async () => {
  await newLabel(FERDIE, 'Afwas doen', '🍽️')
  await expectError(newLabel(BABE, 'afwas DOEN'), 'duplicate key|labels_text_unique')
  await expectError(newLabel(BABE, 'x'.repeat(51)), 'check constraint')
  await newLabel(BABE, 'Zonder emoji')
})

test('labels: directe schrijfacties op sessies zijn niet toegestaan', async () => {
  await expectError(
    as(FERDIE, `insert into public.trades (name, created_by) values ('hack', '${FERDIE}')`),
    'permission denied',
  )
})

test('sessie aanmaken: naam verplicht en max 25 tekens', async () => {
  await expectError(newTrade(FERDIE, '   '), 'Geef het voorstel een naam')
  await expectError(newTrade(FERDIE, 'x'.repeat(26)), 'maximaal 25 tekens')
  const id = await newTrade(FERDIE, 'Weekend')
  const t = await trade(id)
  assert.equal(t.status, 'draft')
  assert.equal(t.turn_user_id, FERDIE)
  assert.equal(t.created_by, FERDIE)
})

test('volledige flow: voorstellen, afwijzen, tegenbod, accepteren', async () => {
  const pizza = await newLabel(FERDIE, 'Pizza kiezen', '🍕')
  const was = await newLabel(FERDIE, 'Was doen', '🧺')
  const id = await newTrade(FERDIE, 'Vrijdag')

  // De niet-maker mag niet aan de kant van de maker komen.
  await expectError(as(BABE, 'select public.add_trade_line($1, $2, $3)', [id, pizza, FERDIE]), 'eigen kant')

  // Lege deal kan niet worden voorgesteld.
  await expectError(as(FERDIE, 'select public.propose_trade($1)', [id]), 'minstens één ding')

  // Ferdie vult beide kanten; hetzelfde label nogmaals = aantal +1.
  await as(FERDIE, 'select public.add_trade_line($1, $2, $3)', [id, pizza, FERDIE])
  await as(FERDIE, 'select public.add_trade_line($1, $2, $3)', [id, pizza, FERDIE])
  await as(FERDIE, 'select public.add_trade_line($1, $2, $3)', [id, was, BABE])
  let l = await lines(id)
  assert.equal(l.length, 2)
  assert.equal(l[0].quantity, 2)

  await as(FERDIE, 'select public.propose_trade($1)', [id])
  let t = await trade(id)
  assert.equal(t.status, 'proposed')
  assert.equal(t.turn_user_id, BABE)
  assert.equal(t.proposed_by, FERDIE)

  // Tijdens een voorstel mag niemand wijzigen; Ferdie kan niet zelf accepteren.
  await expectError(as(BABE, 'select public.add_trade_line($1, $2, $3)', [id, pizza, BABE]), 'Wijs hem eerst af')
  await expectError(as(FERDIE, 'select public.accept_trade($1)', [id]), 'niet aan de beurt')
  await expectError(as(FERDIE, 'select public.reject_trade($1)', [id]), 'niet aan de beurt')

  // Babe wijst af en blijft aan de beurt.
  await as(BABE, 'select public.reject_trade($1)', [id])
  t = await trade(id)
  assert.equal(t.status, 'rejected')
  assert.equal(t.turn_user_id, BABE)

  // Na afwijzen mag Ferdie niets aanpassen en kan Babe niet direct opnieuw voorstellen.
  await expectError(as(FERDIE, 'select public.add_trade_line($1, $2, $3)', [id, pizza, FERDIE]), 'niet aan de beurt')
  await expectError(as(BABE, 'select public.propose_trade($1)', [id]), 'kan nu niet worden voorgesteld')

  // Babe doet een tegenbod: aantal pizza terug naar 1 => status 'draft', Babe aan de beurt.
  l = await lines(id)
  await as(BABE, 'select public.set_trade_line_quantity($1, $2)', [l[0].id, 1])
  t = await trade(id)
  assert.equal(t.status, 'draft')
  assert.equal(t.turn_user_id, BABE)
  assert.equal(t.proposed_by, null)

  // Ferdie kan het oude voorstel nu niet meer intrekken.
  await expectError(as(FERDIE, 'select public.withdraw_trade($1)', [id]), 'geen deal om in te trekken')

  await as(BABE, 'select public.propose_trade($1)', [id])
  t = await trade(id)
  assert.equal(t.turn_user_id, FERDIE)
  assert.equal(t.proposed_by, BABE)

  // Ferdie accepteert: bereikt en vergrendeld.
  await as(FERDIE, 'select public.accept_trade($1)', [id])
  t = await trade(id)
  assert.equal(t.status, 'accepted')
  assert.equal(t.turn_user_id, null)
  await expectError(as(FERDIE, 'select public.add_trade_line($1, $2, $3)', [id, pizza, FERDIE]), 'al bereikt')
  await expectError(as(BABE, 'select public.withdraw_trade($1)', [id]), 'geen deal om in te trekken')
})

test('intrekken: alleen de voorsteller, bij voorgesteld en afgewezen', async () => {
  const label = await newLabel(FERDIE, 'Boodschappen', '🛒')
  const id = await newTrade(FERDIE, 'Intrekken')
  await as(FERDIE, 'select public.add_trade_line($1, $2, $3)', [id, label, FERDIE])
  await as(FERDIE, 'select public.propose_trade($1)', [id])

  await expectError(as(BABE, 'select public.withdraw_trade($1)', [id]), 'Alleen degene die de deal voorstelde')
  await as(FERDIE, 'select public.withdraw_trade($1)', [id])
  let t = await trade(id)
  assert.equal(t.status, 'draft')
  assert.equal(t.turn_user_id, FERDIE)

  await as(FERDIE, 'select public.propose_trade($1)', [id])
  await as(BABE, 'select public.reject_trade($1)', [id])
  await as(FERDIE, 'select public.withdraw_trade($1)', [id])
  t = await trade(id)
  assert.equal(t.status, 'draft')
  assert.equal(t.turn_user_id, FERDIE)
})

test('aantal op 0 verwijdert de regel; label blijft als kopie staan', async () => {
  const label = await newLabel(FERDIE, 'Stofzuigen', '🧹')
  const id = await newTrade(FERDIE, 'Kopie')
  await as(FERDIE, 'select public.add_trade_line($1, $2, $3)', [id, label, BABE])
  await as(FERDIE, 'select public.add_trade_line($1, $2, $3)', [id, label, FERDIE])

  // Label hernoemen en daarna verwijderen: de sessie houdt de oude tekst.
  await as(BABE, `update public.labels set text = 'Dweilen' where id = $1`, [label])
  await as(BABE, 'delete from public.labels where id = $1', [label])
  let l = await lines(id)
  assert.equal(l.length, 2)
  assert.equal(l[0].label_text, 'Stofzuigen')
  assert.equal(l[0].label_id, null)

  await as(FERDIE, 'select public.set_trade_line_quantity($1, $2)', [l[0].id, 0])
  l = await lines(id)
  assert.equal(l.length, 1)

  await expectError(as(FERDIE, 'select public.set_trade_line_quantity($1, $2)', [l[0].id, 1000]), 'tussen 0 en 999')
})

test('verwijderen: alleen de maker, ook na een bereikte deal', async () => {
  const label = await newLabel(BABE, 'Koken', '🍳')
  const id = await newTrade(BABE, 'Verwijderen')
  await as(BABE, 'select public.add_trade_line($1, $2, $3)', [id, label, BABE])
  await as(BABE, 'select public.propose_trade($1)', [id])
  await as(FERDIE, 'select public.accept_trade($1)', [id])

  await expectError(as(FERDIE, 'select public.delete_trade($1)', [id]), 'Alleen degene die het voorstel heeft aangemaakt')
  await as(BABE, 'select public.delete_trade($1)', [id])
  assert.equal(await trade(id), undefined)
  assert.equal((await lines(id)).length, 0)
  await expectError(as(BABE, 'select public.propose_trade($1)', [id]), 'bestaat niet meer')
})

test('gebruiker zonder profiel kan niets doen', async () => {
  await db.exec(`insert into auth.users (id, email) values ('33333333-3333-3333-3333-333333333333', 'z@x.nl')`)
  await expectError(newTrade('33333333-3333-3333-3333-333333333333'), 'Je profiel ontbreekt')
})

test('klaarzetten: niet-maker vult eigen kant en stelt voor zolang nooit voorgesteld', async () => {
  const fiets = await newLabel(FERDIE, 'Fiets maken', '🚲')
  const thee = await newLabel(BABE, 'Thee zetten', '🍵')
  const id = await newTrade(FERDIE, 'Klaarzetten')
  await as(FERDIE, 'select public.add_trade_line($1, $2, $3)', [id, fiets, FERDIE])

  // Babe zet klaar aan haar eigen kant; Ferdie blijft aan de beurt.
  await as(BABE, 'select public.add_trade_line($1, $2, $3)', [id, thee, BABE])
  await as(BABE, 'select public.add_trade_line($1, $2, $3)', [id, thee, BABE])
  let t = await trade(id)
  assert.equal(t.status, 'draft')
  assert.equal(t.turn_user_id, FERDIE)
  let l = await lines(id)
  const babeLine = l.find((x) => x.offered_by === BABE)
  assert.equal(babeLine.quantity, 2)

  // Eigen aantallen aanpassen mag, die van Ferdie niet.
  await as(BABE, 'select public.set_trade_line_quantity($1, $2)', [babeLine.id, 1])
  const ferdieLine = l.find((x) => x.offered_by === FERDIE)
  await expectError(as(BABE, 'select public.set_trade_line_quantity($1, $2)', [ferdieLine.id, 3]), 'eigen kant')
  assert.equal((await trade(id)).turn_user_id, FERDIE)

  // Babe stelt voor ('Deal voorstellen'); Ferdie beslist.
  await as(BABE, 'select public.propose_trade($1)', [id])
  t = await trade(id)
  assert.equal(t.status, 'proposed')
  assert.equal(t.proposed_by, BABE)
  assert.equal(t.turn_user_id, FERDIE)
  assert.equal(t.ever_proposed, true)

  // Na intrekken staat het weer 'in opzet', maar klaarzetten kan niet meer.
  await as(BABE, 'select public.withdraw_trade($1)', [id])
  t = await trade(id)
  assert.equal(t.status, 'draft')
  assert.equal(t.turn_user_id, BABE)
  await expectError(as(FERDIE, 'select public.add_trade_line($1, $2, $3)', [id, fiets, FERDIE]), 'niet aan de beurt')
  await expectError(as(FERDIE, 'select public.propose_trade($1)', [id]), 'niet aan de beurt')
})
