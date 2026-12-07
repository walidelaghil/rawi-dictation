import test from 'node:test';
import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
import { onRequestPost, ALLOWED } from '../../functions/api/waitlist.js';

const W = createRequire(import.meta.url)('../waitlist.js');
const ORIGIN = 'https://rawi.waleedelaghil.com';

function call(body, { env = { LOOPS_API_KEY: 'k_test' }, headers = {}, loops = { status: 200, json: { success: true } }, raw } = {}) {
  const calls = [];
  const fetchImpl = async (url, init) => {
    calls.push({ url, init, body: JSON.parse(init.body) });
    return new Response(JSON.stringify(loops.json), { status: loops.status });
  };
  const request = new Request(ORIGIN + '/api/waitlist', {
    method: 'POST',
    headers: { 'content-type': 'application/json', origin: ORIGIN, ...headers },
    body: raw ?? JSON.stringify(body),
  });
  return onRequestPost({ request, env, fetchImpl }).then(async res => ({ res, calls, json: await res.json() }));
}

test('the form and the server agree on every option key', () => {
  for (const q of W.QUESTIONS) assert.deepEqual(ALLOWED[q.id], q.keys, q.id);
});

test('rejects an invalid email with 400 and never calls Loops', async () => {
  const { res, calls } = await call({ email: 'nope' });
  assert.equal(res.status, 400);
  assert.equal(calls.length, 0);
});

test('a filled honeypot looks like success but sends nothing', async () => {
  const { res, calls, json } = await call({ email: 'a@b.co', company: 'Acme' });
  assert.equal(res.status, 200);
  assert.equal(json.ok, true);
  assert.equal(calls.length, 0);
});

test('503 when the Loops key is not configured', async () => {
  const { res, calls } = await call({ email: 'a@b.co' }, { env: {} });
  assert.equal(res.status, 503);
  assert.equal(calls.length, 0);
});

test('step 1 upserts the contact in Loops with source, group and language only', async () => {
  const { res, calls } = await call({ email: ' A@B.co ', firstName: '  Walid  ', uiLanguage: 'ar', stage: 'contact' }, { headers: { 'cf-ipcountry': 'CA' } });
  assert.equal(res.status, 200);
  assert.equal(calls.length, 1);
  const c = calls[0];
  assert.equal(c.url, 'https://app.loops.so/api/v1/contacts/update');
  assert.equal(c.init.method, 'PUT');
  assert.equal(c.init.headers.Authorization, 'Bearer k_test');
  assert.deepEqual(c.body, { email: 'a@b.co', firstName: 'Walid', source: 'rawi-waitlist', userGroup: 'waitlist', uiLanguage: 'ar', country: 'CA' });
});

test('the answers step sends the survey properties and joins multi-select values', async () => {
  const { calls } = await call({ email: 'a@b.co', stage: 'answers', answers: { price: 'fair', tool: 'wispr', language: 'both', use: ['work', 'ai'] } });
  assert.equal(calls[0].body.priceFeel, 'fair');
  assert.equal(calls[0].body.currentTool, 'wispr');
  assert.equal(calls[0].body.dictationLanguage, 'both');
  assert.equal(calls[0].body.dictationUse, 'work,ai');
});

test('unknown answer values are dropped instead of forwarded', async () => {
  const { calls } = await call({ email: 'a@b.co', answers: { price: '<script>', tool: 'wispr', use: ['work', 'evil'] } });
  assert.equal(calls[0].body.priceFeel, undefined);
  assert.equal(calls[0].body.currentTool, 'wispr');
  assert.equal(calls[0].body.dictationUse, 'work');
});

test('first name is capped at 60 characters', async () => {
  const { calls } = await call({ email: 'a@b.co', firstName: 'x'.repeat(200) });
  assert.equal(calls[0].body.firstName.length, 60);
});

test('Loops failing returns 502 so the page can show a retry', async () => {
  const { res, json } = await call({ email: 'a@b.co' }, { loops: { status: 500, json: { success: false } } });
  assert.equal(res.status, 502);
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
