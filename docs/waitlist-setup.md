# Waiting list: setup

The pop-up on rawi.waleedelaghil.com saves signups to a **Cloudflare D1 database** called `rawi-waitlist`
through one Pages Function (`functions/api/waitlist.js`). No email tool is connected: at launch you ask for the
list and send the emails yourself.

## Where the data lives

| | |
|---|---|
| Database | D1 `rawi-waitlist` (id `d0228bfc-4e93-45b1-a3c2-27c6490ce1b1`), table `signups` |
| One row per email | `email` (unique), `first_name`, `ui_language`, `country` |
| Answers | `price_feel`, `current_tool`, `dictation_language`, `dictation_use` |
| Times | `created_at`, `updated_at` (UTC) |

The page saves twice: right after the email step (so a lead is never lost to a long form) and again at the end or
when the pop-up is closed, with whatever was answered. Both are upserts on email, so one person is one row and a
later save never blanks an earlier answer.

## One thing to do in Cloudflare (1 minute)

The function reaches the database through a **binding** that has to be added to the Pages project once:

1. Cloudflare dashboard, Workers & Pages, the Rawi Pages project.
2. Settings, Bindings, Add, **D1 database**.
3. Variable name: `DB` (exactly). Database: `rawi-waitlist`. Save. Add it for **Production** (and Preview if you want preview deploys to save too).
4. Redeploy (Deployments, the latest one, Retry). Bindings only apply to the next deployment.

Until the binding exists the endpoint answers 503 and the pop-up shows "We could not save your email". The page
never pretends a signup worked when it did not.

## Getting the emails at launch

Ask Claude: "share the waiting list". It reads the table through the Cloudflare connection and gives you the emails
with the answers. Or in the dashboard: Storage & Databases, D1, `rawi-waitlist`, Console:

```sql
SELECT email, first_name, ui_language, country, price_feel, current_tool, dictation_language, dictation_use, created_at
FROM signups ORDER BY created_at;
```

## Sending the launch email yourself

- People agreed to "receive launch emails from Rawi" (the line under the first step). Send one launch email, not a newsletter.
- Put **BCC** only, never a visible To list, and give a one-line way to opt out (reply "stop"). Canada's anti-spam law (CASL) expects both.
- Write to Arabic and English signups in their own language: `ui_language` is `ar` or `en`.
- Ask for feedback in that email, as you did for Videx.

## Protections

Hidden honeypot field, server-side validation of every value, an Origin check, and a cap on body size. No email
verification: a confirm-your-email step cuts fake signups but also real ones. Add Cloudflare Turnstile only if junk
signups show up in the table.

## Local test

```bash
node --test site/test/*.mjs
python3 -m http.server 8787 --directory site   # the form will show the save error: no function runs here
```
