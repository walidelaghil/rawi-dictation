# Switching the site back to payments

The pre-sale offer pop-up is still in the code. The site decides which one to show with one line in `site/app.js`:

```js
var MODE='waitlist';   // 'waitlist' = waiting-list pop-up, 'checkout' = pre-sale offer with the buy button
```

## When the payment license and gateway are ready

1. **Decide the price first.** The waiting list says **$60**. The preserved offer still says **$29, was $40,
   first 10 buyers**. Do not flip the switch until these agree. Places to change:
   - `site/copy.js`: `get`, `ofBadge`, `ofNote`, `ofBuy`, `first10` (Arabic and English).
   - `site/app.js`: the offer markup (`aria-label="$29, was $40"`, `.now` 29, `.was` $40) and the calculator
     (`d-29` in `upd()`), inside the `if(MODE==='checkout')` block.
2. **Connect the buy button.** In `site/app.js` the offer button is `href="#buy"` with `aria-disabled`. Put the
   checkout link there, remove `aria-disabled` and the `#buy` branch of the click handler.
3. **Set `MODE='checkout'`.** The hero button, the nav button and the pop-up go back to the pre-sale offer.
4. **Keep the list.** The signups stay in the D1 table `signups`. Email the waiting list when the checkout opens (see `docs/waitlist-setup.md`).
5. **Retire or keep `functions/api/waitlist.js`.** It does nothing in checkout mode and can stay.
