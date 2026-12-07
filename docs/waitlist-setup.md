# Waiting list: setup

The pop-up on rawi.waleedelaghil.com saves signups to **Loops** through one Cloudflare Pages Function
(`functions/api/waitlist.js`). Loops is the list: every signup is a contact there, with the answers as properties.

## Where the data lives

| Data | Where |
|---|---|
| Email, first name | Loops contact (`email`, `firstName`) |
| Group and source | Loops `userGroup = waitlist`, `source = rawi-waitlist` |
| Page language, country | Loops properties `uiLanguage` (ar or en), `country` (from Cloudflare) |
| Answers | Loops properties `priceFeel`, `currentTool`, `dictationLanguage`, `dictationUse` |

The page saves twice: right after the email step (so a lead is never lost to a long form) and again at the end
or when the pop-up is closed, with whatever was answered. Both are upserts, so one person is one contact.

## One-time setup (about 15 minutes)

1. **Loops API key.** Loops, Settings, API, generate a key.
2. **Add it to Cloudflare.** Workers & Pages, the Rawi Pages project, Settings, Variables and Secrets, add a
   **secret** named `LOOPS_API_KEY` for **Production** (and Preview if you want preview deploys to save too). Redeploy once.
3. **Create the contact properties in Loops** (Settings, Contact properties), all type *string*, names exactly:
   `uiLanguage`, `country`, `priceFeel`, `currentTool`, `dictationLanguage`, `dictationUse`.
   Loops rejects a request that names a property it does not know.
4. **Sending domain.** Loops, Settings, Domain: add the DNS records Loops shows you (SPF, DKIM, DMARC) in the
   Cloudflare DNS of waleedelaghil.com. Without this the welcome email lands in spam or does not send.
5. **Welcome email.** Loops, Loops, new loop. Trigger: **Contact added**, filter `userGroup` is `waitlist`.
   Make two loops, one per language, filtered on `uiLanguage` = `ar` or `en`. Copy below.
6. **Test.** Open the site, sign up with your own address. The contact should appear in Loops within seconds
   with all properties, and the welcome email should arrive.

If `LOOPS_API_KEY` is missing the endpoint answers 503 and the pop-up shows "We could not save your email".
The page never pretends a signup worked when it did not.

## Welcome email (draft, we ask for feedback)

Send from your own name, plain text style, no images. Reply-to is your real inbox, because the feedback ask is "reply to this email".

**English** (subject: `You're on the Rawi list`)

> Hi {{firstName}},
>
> You're on the list. Rawi is Arabic and English dictation for Mac, built so one sentence can switch between
> the two without breaking. I'm aiming to open it by the end of December and I'll write to you the day it does.
>
> While you wait, one question, and a one-line answer is plenty. Just reply to this email:
>
> **What is the one thing you would want dictation to get right for you?**
>
> I read every reply and it decides what I fix first.
>
> A reminder: Rawi needs a Mac with Apple silicon and macOS 14 or newer.
>
> Waleed

**Arabic** (subject: `أنت في قائمة راوي`)

> هلا {{firstName}}،
>
> أنت الحين في القائمة. راوي إملاء بالعربي والإنجليزي للماك، مبني عشان تتكلم بالاثنين في الجملة الواحدة
> وما يخرب شي. أستهدف الافتتاح نهاية ديسمبر، وأكتب لك يوم يفتح.
>
> وأنت تنتظر، سؤال واحد، وسطر واحد يكفي. بس رد على هذا الإيميل:
>
> **وش الشي الوحيد اللي تبي الإملاء يضبطه لك؟**
>
> أقرأ كل رد، وهو اللي يحدد وش أصلح أول.
>
> للتذكير: راوي يحتاج جهاز Mac بمعالج Apple silicon ونظام macOS 14 أو أحدث.
>
> وليد

Replace this with the Videx welcome email wording if you prefer it; the feedback ask is the part that matters.
If the `{{firstName}}` is empty (name is optional), set a fallback in Loops such as "there" / "صديقي".

## Email verification

Not built. A confirm-your-email step (double opt-in) cuts fake signups but also cuts real ones, and needs a
transactional template in Loops plus a signed confirm link. Today the protections are: a hidden honeypot field,
server-side validation, an Origin check, and Loops bouncing invalid addresses. Add Cloudflare Turnstile or
double opt-in only if junk signups show up in the list.

## Local test without Loops

```bash
node --test site/test/*.mjs
python3 -m http.server 8787 --directory site   # the form will show the save error: no function runs here
```
