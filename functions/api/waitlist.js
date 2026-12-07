/* Cloudflare Pages Function: POST /api/waitlist
   Saves a waiting-list signup to Loops (https://loops.so). Needs one secret, LOOPS_API_KEY,
   set in the Pages project: Settings, Variables and Secrets. See docs/waitlist-setup.md.

   The page calls this twice: once after the email step (stage "contact") and once at the end
   (stage "answers"). Both are upserts, so the email is saved even if someone quits halfway. */

/* Allowed answer keys. site/waitlist.js holds the same lists; a test keeps them in step. */
export const ALLOWED = {
  price: ['easy', 'fair', 'think', 'toomuch'],
  tool: ['apple', 'wispr', 'macwhisper', 'google', 'none'],
  language: ['ar', 'en', 'both'],
  use: ['work', 'writing', 'ai', 'study', 'other'],
};

const LOOPS_UPDATE = 'https://app.loops.so/api/v1/contacts/update';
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

const pick = (value, list) => (typeof value === 'string' && list.includes(value) ? value : undefined);

export async function onRequestPost({ request, env, fetchImpl }) {
  const doFetch = fetchImpl || fetch;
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

  if (!env || !env.LOOPS_API_KEY) return json({ ok: false, error: 'not_configured' }, 503);

  const props = { email, source: 'rawi-waitlist', userGroup: 'waitlist' };
  const name = typeof body.firstName === 'string' ? body.firstName.trim().slice(0, 60) : '';
  if (name) props.firstName = name;
  if (body.uiLanguage === 'ar' || body.uiLanguage === 'en') props.uiLanguage = body.uiLanguage;
  const country = request.headers.get('cf-ipcountry');
  if (country && /^[A-Z]{2}$/.test(country)) props.country = country;

  const a = body.answers && typeof body.answers === 'object' ? body.answers : {};
  const price = pick(a.price, ALLOWED.price); if (price) props.priceFeel = price;
  const tool = pick(a.tool, ALLOWED.tool); if (tool) props.currentTool = tool;
  const lang = pick(a.language, ALLOWED.language); if (lang) props.dictationLanguage = lang;
  if (Array.isArray(a.use)) {
    const use = [...new Set(a.use.filter(v => ALLOWED.use.includes(v)))];
    if (use.length) props.dictationUse = use.join(',');
  }

  let res;
  try {
    res = await doFetch(LOOPS_UPDATE, {
      method: 'PUT',
      headers: { Authorization: 'Bearer ' + env.LOOPS_API_KEY, 'Content-Type': 'application/json' },
      body: JSON.stringify(props),
    });
  } catch { return json({ ok: false, error: 'upstream' }, 502); }
  if (!res.ok) return json({ ok: false, error: 'upstream' }, 502);
  return json({ ok: true });
}

export function onRequest({ request }) {
  /* Anything but POST: a plain 405, so the endpoint is not a browsable page. */
  return new Response('Method not allowed', { status: 405, headers: { allow: 'POST' } });
}
