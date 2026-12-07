/* Cloudflare Pages Function: POST /api/waitlist
   Saves a waiting-list signup to the D1 database "rawi-waitlist" (table `signups`).
   Needs one binding on the Pages project, named DB. See docs/waitlist-setup.md.

   The page calls this twice: once after the email step (stage "contact") and once at the end
   (stage "answers"). Both are upserts on email, so the email is saved even if someone quits halfway. */

/* Allowed answer keys. site/waitlist.js holds the same lists; a test keeps them in step. */
export const ALLOWED = {
  price: ['easy', 'fair', 'think', 'toomuch'],
  tool: ['apple', 'wispr', 'macwhisper', 'google', 'none'],
  language: ['ar', 'en', 'both'],
  use: ['work', 'writing', 'ai', 'study', 'other'],
};

/* Column order of the bound values below. */
export const COLUMNS = ['email', 'first_name', 'ui_language', 'country', 'price_feel', 'current_tool', 'dictation_language', 'dictation_use'];

/* Upsert: a later save only fills in what it knows; it never blanks an earlier answer. */
const SAVE_SQL =
  'INSERT INTO signups (' + COLUMNS.join(', ') + ') VALUES (' + COLUMNS.map((_, i) => '?' + (i + 1)).join(', ') + ') ' +
  'ON CONFLICT(email) DO UPDATE SET ' +
  COLUMNS.slice(1).map(c => c + ' = COALESCE(excluded.' + c + ', ' + c + ')').join(', ') +
  ", updated_at = strftime('%Y-%m-%dT%H:%M:%SZ','now')";

const MAX_BODY = 4096;
const EMAIL = /^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/;

function json(body, status = 200) {
  return new Response(JSON.stringify(body), { status, headers: { 'content-type': 'application/json', 'cache-control': 'no-store' } });
}

function originAllowed(origin) {
  if (!origin) return true; // non-browser callers, curl, tests
  try {
    const u = new URL(origin);
    if (u.hostname === 'localhost' || u.hostname === '127.0.0.1') return true;
    if (u.protocol !== 'https:') return false;
    return u.hostname === 'rawi.waleedelaghil.com' || u.hostname === 'rawi-dictation.pages.dev' || u.hostname.endsWith('.rawi-dictation.pages.dev');
  } catch { return false; }
}

const pick = (value, list) => (typeof value === 'string' && list.includes(value) ? value : null);

export async function onRequestPost({ request, env }) {
  if (!originAllowed(request.headers.get('origin'))) return json({ ok: false, error: 'origin' }, 403);

  const text = await request.text();
  if (text.length > MAX_BODY) return json({ ok: false, error: 'too_large' }, 413);
  let body;
  try { body = JSON.parse(text); } catch { return json({ ok: false, error: 'bad_json' }, 400); }
  if (!body || typeof body !== 'object') return json({ ok: false, error: 'bad_json' }, 400);

  /* Honeypot: a real person never sees this field. Pretend it worked so bots learn nothing. */
  if (typeof body.company === 'string' && body.company.trim() !== '') return json({ ok: true });

  const email = typeof body.email === 'string' ? body.email.trim().toLowerCase() : '';
  if (!EMAIL.test(email) || email.length > 254) return json({ ok: false, error: 'email' }, 400);

  if (!env || !env.DB) return json({ ok: false, error: 'not_configured' }, 503);

  const name = typeof body.firstName === 'string' ? body.firstName.trim().slice(0, 60) : '';
  const country = request.headers.get('cf-ipcountry');
  const a = body.answers && typeof body.answers === 'object' ? body.answers : {};
  const use = Array.isArray(a.use) ? [...new Set(a.use.filter(v => ALLOWED.use.includes(v)))] : [];

  const values = [
    email,
    name || null,
    body.uiLanguage === 'ar' || body.uiLanguage === 'en' ? body.uiLanguage : null,
    country && /^[A-Z]{2}$/.test(country) ? country : null,
    pick(a.price, ALLOWED.price),
    pick(a.tool, ALLOWED.tool),
    pick(a.language, ALLOWED.language),
    use.length ? use.join(',') : null,
  ];

  try {
    await env.DB.prepare(SAVE_SQL).bind(...values).run();
  } catch (e) {
    console.error('waitlist save failed', e && e.message);
    return json({ ok: false, error: 'storage' }, 500);
  }
  return json({ ok: true });
}

export function onRequest() {
  /* Anything but POST: a plain 405, so the endpoint is not a browsable page. */
  return new Response('Method not allowed', { status: 405, headers: { allow: 'POST' } });
}
