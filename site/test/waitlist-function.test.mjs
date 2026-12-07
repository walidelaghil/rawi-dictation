import test from 'node:test';
import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
import { onRequestPost, ALLOWED, COLUMNS } from '../../functions/api/waitlist.js';

const W = createRequire(import.meta.url)('../waitlist.js');
const ORIGIN = 'https://rawi.waleedelaghil.com';

/* A stand-in for the D1 binding: records the SQL and the bound values. */
function fakeDb({ fail = false } = {}) {
  const runs = [];
  return {
    runs,
    prepare(sql) {
      return { bind: (...values) => ({ run: async () => { if (fail) throw new Error('d1 down'); runs.push({ sql, values }); return { success: true }; } }) };
    },
  };
}
const asRow = run => Object.fromEntries(COLUMNS.map((c, i) => [c, run.values[i]]));

function call(body, { db = fakeDb(), env, headers = {}, raw } = {}) {
  const request = new Request(ORIGIN + '/api/waitlist', {
    method: 'POST',
    headers: { 'content-type': 'application/json', origin: ORIGIN, ...headers },
    body: raw ?? JSON.stringify(body),
  });
  return onRequestPost({ request, env: env ?? { DB: db } }).then(async res => ({ res, db, json: await res.json() }));
}

test('the form and the server agree on every option key', () => {
  for (const q of W.QUESTIONS) assert.deepEqual(ALLOWED[q.id], q.keys, q.id);
});

test('rejects an invalid email with 400 and writes nothing', async () => {
  const { res, db } = await call({ email: 'nope' });
  assert.equal(res.status, 400);
  assert.equal(db.runs.length, 0);
});

test('a filled honeypot looks like success but writes nothing', async () => {
  const { res, db, json } = await call({ email: 'a@b.co', company: 'Acme' });
  assert.equal(res.status, 200);
  assert.equal(json.ok, true);
  assert.equal(db.runs.length, 0);
});

test('503 when the DB binding is missing, so the page never claims a lost signup worked', async () => {
  const { res } = await call({ email: 'a@b.co' }, { env: {} });
  assert.equal(res.status, 503);
});

test('step 1 saves email, first name, language and country', async () => {
  const { res, db } = await call({ email: ' A@B.co ', firstName: '  Walid  ', uiLanguage: 'ar', stage: 'contact' }, { headers: { 'cf-ipcountry': 'CA' } });
  assert.equal(res.status, 200);
  assert.equal(db.runs.length, 1);
  assert.deepEqual(asRow(db.runs[0]), {
    email: 'a@b.co', first_name: 'Walid', ui_language: 'ar', country: 'CA',
    price_feel: null, current_tool: null, dictation_language: null, dictation_use: null,
  });
});

test('saving is an upsert on email that never wipes earlier answers with empty ones', async () => {
  const { db } = await call({ email: 'a@b.co' });
  const sql = db.runs[0].sql;
  assert.match(sql, /INSERT INTO signups/);
  assert.match(sql, /ON CONFLICT\(email\) DO UPDATE/);
  assert.match(sql, /price_feel\s*=\s*COALESCE\(excluded\.price_feel,\s*price_feel\)/);
});

test('the answers step saves the survey and joins multi-select values', async () => {
  const { db } = await call({ email: 'a@b.co', stage: 'answers', answers: { price: 'fair', tool: 'wispr', language: 'both', use: ['work', 'ai'] } });
  const r = asRow(db.runs[0]);
  assert.equal(r.price_feel, 'fair');
  assert.equal(r.current_tool, 'wispr');
  assert.equal(r.dictation_language, 'both');
  assert.equal(r.dictation_use, 'work,ai');
});

test('unknown answer values are dropped instead of stored', async () => {
  const { db } = await call({ email: 'a@b.co', answers: { price: '<script>', tool: 'wispr', use: ['work', 'evil'] } });
  const r = asRow(db.runs[0]);
  assert.equal(r.price_feel, null);
  assert.equal(r.current_tool, 'wispr');
  assert.equal(r.dictation_use, 'work');
});

test('first name is capped at 60 characters', async () => {
  const { db } = await call({ email: 'a@b.co', firstName: 'x'.repeat(200) });
  assert.equal(asRow(db.runs[0]).first_name.length, 60);
});

test('a database error returns 500 so the page can show a retry', async () => {
  const { res, json } = await call({ email: 'a@b.co' }, { db: fakeDb({ fail: true }) });
  assert.equal(res.status, 500);
  assert.equal(json.ok, false);
});

test('requests from other sites are refused; the site, previews and no-Origin pass', async () => {
  assert.equal((await call({ email: 'a@b.co' }, { headers: { origin: 'https://evil.example' } })).res.status, 403);
  assert.equal((await call({ email: 'a@b.co' }, { headers: { origin: 'https://rawi-dictation.pages.dev' } })).res.status, 200);
  assert.equal((await call({ email: 'a@b.co' }, { headers: { origin: 'https://abc123.rawi-dictation.pages.dev' } })).res.status, 200);
  assert.equal((await call({ email: 'a@b.co' }, { headers: { origin: 'http://localhost:8787' } })).res.status, 200);
});

test('oversized and malformed bodies are rejected', async () => {
  assert.equal((await call(null, { raw: 'x'.repeat(5000) })).res.status, 413);
  assert.equal((await call(null, { raw: '{not json' })).res.status, 400);
});
