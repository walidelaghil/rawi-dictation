/* Rawi waiting-list pop-up: form logic and UI.
   One question per screen. Email and first name first (the email is saved right away),
   then four optional questions. Copy lives in copy.js (WL). The server side is
   functions/api/waitlist.js, which saves to the D1 database. */
(function (root, factory) {
  var api = factory();
  if (typeof module === 'object' && module.exports) module.exports = api;
  else root.RawiWaitlist = api;
})(this, function () {
'use strict';

/* Order matters: it is the order people see. Keys are stable machine values, never translated;
   functions/api/waitlist.js accepts exactly these. */
var QUESTIONS = [
  { id: 'price',    type: 'radio',    keys: ['easy', 'fair', 'think', 'toomuch'] },
  { id: 'tool',     type: 'radio',    keys: ['apple', 'wispr', 'macwhisper', 'google', 'none'] },
  { id: 'language', type: 'radio',    keys: ['ar', 'en', 'both'] },
  { id: 'use',      type: 'checkbox', keys: ['work', 'writing', 'ai', 'study', 'other'] }
];
var STEPS = ['contact', 0, 1, 2, 3, 'done'];
var LAST = STEPS.length - 2; /* index of the last question step */

function validEmail(v) { return /^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/.test(String(v == null ? '' : v).trim()); }
function progress(i) { return Math.min(100, Math.round((i + 1) / (STEPS.length - 1) * 100)); }

function contactPayload(s) {
  var p = { email: String(s.email || '').trim() };
  var name = String(s.name || '').trim();
  if (name) p.firstName = name;
  p.uiLanguage = s.ui;
  p.company = s.company || '';
  p.stage = 'contact';
  return p;
}
function answersPayload(s) {
  var p = { email: String(s.email || '').trim() };
  var name = String(s.name || '').trim();
  if (name) p.firstName = name;
  p.uiLanguage = s.ui;
  p.company = s.company || '';
  p.stage = 'answers';
  var answers = {};
  QUESTIONS.forEach(function (q) {
    var picked = ((s.a && s.a[q.id]) || []).map(function (j) { return q.keys[j]; }).filter(Boolean);
    if (!picked.length) return;
    answers[q.id] = q.type === 'checkbox' ? picked : picked[0];
  });
  p.answers = answers;
  return p;
}
function hasAnswers(s) { return QUESTIONS.some(function (q) { return s.a && s.a[q.id] && s.a[q.id].length; }); }

/* ====================== UI ====================== */
function esc(s) { return String(s).replace(/[&<>"]/g, function (c) { return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]; }); }
var LET = 'ABCDEFGH';

/* opts: { copy: function()->WL copy for the current language, lang: function()->'ar'|'en',
           endpoint: string, onClose: function(), reducedMotion: boolean } */
function mount(host, opts) {
  var S, timer = null, saving = false;
  function fresh() { return { i: 0, email: '', name: '', company: '', ui: opts.lang(), a: { price: [], tool: [], language: [], use: [] }, sent: false }; }
  S = fresh();
  var RM = !!opts.reducedMotion;
  var c = function () { return opts.copy(); };

  host.innerHTML = '<div class="wl-bar" aria-hidden="true"><i></i></div>' +
    '<button class="wl-back" type="button" hidden><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M15 6l-6 6 6 6"/></svg></button>' +
    '<form class="wl-stage" novalidate></form>';
  var stage = host.querySelector('.wl-stage'), bar = host.querySelector('.wl-bar i'), back = host.querySelector('.wl-back');

  function post(payload) {
    return fetch(opts.endpoint, { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(payload), keepalive: true })
      .then(function (r) { return r.ok; }, function () { return false; });
  }
  function capture() {
    var em = stage.querySelector('#wlEm'), nm = stage.querySelector('#wlNm'), co = stage.querySelector('#wlCo');
    if (em) S.email = em.value; if (nm) S.name = nm.value; if (co) S.company = co.value;
    var step = STEPS[S.i];
    if (typeof step === 'number') {
      S.a[QUESTIONS[step].id] = Array.prototype.map.call(stage.querySelectorAll('.wl-o input:checked'), function (x) { return +x.value; });
    }
  }
  function render(dir, focus) {
    var t = c(), step = STEPS[S.i], h = '', go = (RM || dir === 0) ? '' : ' go';
    S.ui = opts.lang();
    bar.style.width = progress(S.i) + '%';
    back.hidden = (S.i === 0 || step === 'done');
    back.setAttribute('aria-label', t.back);
    if (step === 'contact') {
      h = '<div class="wl-step' + go + '" style="--d:' + dir + '"><h2 class="wl-t" id="wlQt" tabindex="-1">' + t.ttl + '</h2><p class="wl-sub">' + esc(t.sub) + '</p>' +
        '<div class="wl-fields"><div class="wl-f"><label for="wlEm">' + esc(t.email) + '</label><input id="wlEm" type="email" inputmode="email" autocomplete="email" dir="ltr" value="' + esc(S.email) + '"></div>' +
        '<div class="wl-f"><label for="wlNm">' + esc(t.name) + '<i>' + esc(t.opt) + '</i></label><input id="wlNm" type="text" autocomplete="given-name" value="' + esc(S.name) + '"></div>' +
        '<div class="wl-hp" aria-hidden="true"><label>Company<input id="wlCo" type="text" tabindex="-1" autocomplete="off" value="' + esc(S.company) + '"></label></div>' +
        '<p class="wl-err" id="wlErr" role="alert"></p></div>' +
        '<div class="wl-foot"><button class="btn pri" id="wlGo" type="submit">' + esc(t.next) + '</button><p class="wl-note">' + esc(t.req) + ' ' + esc(t.consent) + '</p></div></div>';
    } else if (step === 'done') {
      h = '<div class="wl-step wl-done' + go + '" style="--d:' + dir + '"><div class="wl-tick" aria-hidden="true">&#10003;</div><h2 class="wl-t" id="wlQt" tabindex="-1">' + esc(t.dT) + '</h2><p class="wl-sub">' + esc(t.dP) + '</p><button class="btn" id="wlFin" type="button">' + esc(t.close) + '</button></div>';
    } else {
      var q = QUESTIONS[step], qc = t.q[step];
      h = '<div class="wl-step' + go + '" style="--d:' + dir + '"><p class="wl-eyebrow">' + esc(t.qn(step + 1, QUESTIONS.length)) + ' · ' + esc(t.opt) + '</p><h2 class="wl-t" id="wlQt" tabindex="-1">' + esc(qc.t) + '</h2>' +
        '<p class="wl-note" style="margin-block-start:-8px">' + esc(q.type === 'radio' ? t.one : t.many) + '</p><div class="wl-opts" role="' + (q.type === 'radio' ? 'radiogroup' : 'group') + '" aria-labelledby="wlQt">';
      q.keys.forEach(function (k, j) {
        h += '<label class="wl-o"><input type="' + q.type + '" name="wlq" value="' + j + '"' + (S.a[q.id].indexOf(j) > -1 ? ' checked' : '') + '><span class="wl-c"><kbd dir="ltr">' + LET[j] + '</kbd><b>' + esc(qc.o[j]) + '</b></span></label>';
      });
      h += '</div><div class="wl-foot"><button class="btn" id="wlGo" type="submit"></button></div></div>';
    }
    stage.innerHTML = h;
    if (typeof step === 'number') syncGo();
    if (focus !== false) {
      var f = step === 'contact' ? stage.querySelector('#wlEm') : (stage.querySelector('.wl-o input:checked') || stage.querySelector('#wlQt'));
      if (f) f.focus({ preventScroll: true });
    }
  }
  function syncGo() {
    var step = STEPS[S.i], b = stage.querySelector('#wlGo'), t = c();
    if (!b || typeof step !== 'number') return;
    var any = stage.querySelectorAll('.wl-o input:checked').length > 0, last = S.i === LAST;
    b.textContent = last ? t.join : (any ? t.next : t.skip);
    b.className = 'btn' + ((last || any) ? ' pri' : ' ghost');
  }
  function go(d) { clearTimeout(timer); capture(); S.i = Math.max(0, Math.min(STEPS.length - 1, S.i + d)); render(d); }
  function flushAnswers() {
    if (S.sent || !validEmail(S.email) || !hasAnswers(S)) return;
    S.sent = true;
    post(answersPayload(S));
  }
  function next() {
    var step = STEPS[S.i], t = c();
    if (step === 'contact') {
      if (saving) return;
      capture();
      var err = stage.querySelector('#wlErr'), btn = stage.querySelector('#wlGo');
      if (!validEmail(S.email)) { err.textContent = t.emErr; stage.querySelector('#wlEm').focus(); return; }
      err.textContent = ''; saving = true; btn.disabled = true;
      post(contactPayload(S)).then(function (ok) {
        saving = false;
        if (!ok) { btn.disabled = false; err.textContent = t.saveErr; return; }
        go(1);
      });
      return;
    }
    if (S.i === LAST) { capture(); flushAnswers(); }
    go(1);
  }
  stage.addEventListener('submit', function (e) { e.preventDefault(); next(); });
  stage.addEventListener('input', function (e) { if (e.target.id === 'wlEm') { var er = stage.querySelector('#wlErr'); if (er) er.textContent = ''; } });
  stage.addEventListener('change', function () {
    var step = STEPS[S.i]; if (typeof step !== 'number') return;
    syncGo();
    /* a single choice moves on by itself; the last question waits for the Join button */
    if (QUESTIONS[step].type === 'radio' && S.i !== LAST) { clearTimeout(timer); timer = setTimeout(function () { go(1); }, RM ? 0 : 280); }
  });
  stage.addEventListener('click', function (e) { if (e.target.id === 'wlFin') opts.onClose(); });
  back.addEventListener('click', function () { go(-1); });
  host.addEventListener('keydown', function (e) {
    var step = STEPS[S.i];
    if (typeof step !== 'number' || e.ctrlKey || e.metaKey || e.altKey || !e.key || e.key.length !== 1) return;
    var j = LET.indexOf(e.key.toUpperCase()), inputs = stage.querySelectorAll('.wl-o input');
    if (j > -1 && j < inputs.length) { e.preventDefault(); inputs[j].click(); inputs[j].focus(); }
  });

  return {
    render: function () { capture(); render(0, false); },
    open: function () { render(0); },
    /* called when the pop-up closes: send any answers not yet sent, then start over */
    reset: function () { clearTimeout(timer); capture(); flushAnswers(); saving = false; S = fresh(); render(0, false); }
  };
}

return { QUESTIONS: QUESTIONS, STEPS: STEPS, LAST: LAST, validEmail: validEmail, progress: progress,
         contactPayload: contactPayload, answersPayload: answersPayload, hasAnswers: hasAnswers, mount: mount };
});
