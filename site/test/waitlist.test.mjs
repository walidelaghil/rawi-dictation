import test from 'node:test';
import assert from 'node:assert/strict';
import { createRequire } from 'node:module';

const W = createRequire(import.meta.url)('../waitlist.js');

test('validEmail accepts normal addresses and rejects junk', () => {
  for (const ok of ['a@b.co', 'walid@gmail.com', ' x.y+z@mail.example.org ']) assert.equal(W.validEmail(ok), true, ok);
  for (const bad of ['', 'a', 'a@b', 'a@b.', '@b.co', 'a b@c.co', 'a@@b.co']) assert.equal(W.validEmail(bad), false, bad);
});

test('questions run in the agreed order: price, tool, language, use', () => {
  assert.deepEqual(W.QUESTIONS.map(q => q.id), ['price', 'tool', 'language', 'use']);
  assert.equal(W.QUESTIONS.find(q => q.id === 'use').type, 'checkbox');
  for (const q of W.QUESTIONS.filter(q => q.id !== 'use')) assert.equal(q.type, 'radio', q.id);
});

test('progress bar fills as the person moves through the steps', () => {
  assert.equal(W.STEPS.length, 6);
  assert.equal(W.progress(0), 20);
  assert.equal(W.progress(4), 100);
  assert.equal(W.progress(5), 100);
});

test('contactPayload carries only the email-step fields', () => {
  const p = W.contactPayload({ email: ' A@B.co ', name: ' Walid ', ui: 'ar', company: '' });
  assert.deepEqual(p, { email: 'A@B.co', firstName: 'Walid', uiLanguage: 'ar', company: '', stage: 'contact' });
});

test('answersPayload maps option positions to stable keys and skips unanswered questions', () => {
  const p = W.answersPayload({
    email: 'a@b.co', name: '', ui: 'en', company: '',
    a: { price: [1], tool: [], language: [2], use: [0, 2] },
  });
  assert.equal(p.stage, 'answers');
  assert.deepEqual(p.answers, { price: 'fair', language: 'both', use: ['work', 'ai'] });
  assert.equal(p.firstName, undefined);
});

test('every question option has a stable key and the keys are unique within a question', () => {
  for (const q of W.QUESTIONS) {
    assert.ok(q.keys.length >= 3, q.id);
    assert.equal(new Set(q.keys).size, q.keys.length, q.id);
  }
});
