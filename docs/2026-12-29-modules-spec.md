# 2026-12-29 — Spec: Modules

Status: phase 1 is built, behind `FEATURES=modules`. This covers how modules are sold,
switched on and shown.

## Goal

An owner can add a **module** to a site for a monthly price, for example Ecommerce for
€10 a month. It then appears in that site's sidebar and works on the public site.

**Primary metric:** paid modules per 100 active sites.

Non-goals: modules by outside developers, a price per sale, trials, and roles that limit
who may buy.

## Decisions

| # | Question | Decision |
|---|---|---|
| 1 | Who makes modules? | Only Masthead. They are code in the release, switched on per site. |
| 2 | Is a site license needed first? | No. A free site can buy a module. |
| 3 | How is a site billed? | One subscription per site; the license and every module are lines on it. |
| 4 | Billing period | The whole subscription is monthly or yearly. Yearly is ten months' price. |
| 5 | Trial? | No, pay first. |
| 6 | After cancelling or a failed payment | Off, with all data kept for as long as the site exists. |
| 7 | Who may buy and cancel? | Every member, as with the license today. All members get an email. |
| 8 | Products and Ecommerce | Products costs €5 and is included in Ecommerce. |

Decision 6 has a consequence: modules can hold personal data of visitors, such as form
messages. Keeping it without an end date is hard to defend under the GDPR, so owners must
always be able to delete messages, **also when the module is off**, and the privacy page
has to say how long data is kept. Get advice on this before launch.

## Catalogue

| Module | Per month | Per year | Status |
|---|---|---|---|
| Forms | free, 50 messages a month; unlimited with a site license | | phase 1 |
| Products | €5 | €50 | phase 1 |
| Ecommerce (includes Products) | €10 | €100 | built, behind `ecommerce` |
| Bookings | €5 | €50 | proof of concept, behind `bookings` |

A module that is "coming soon" is listed, but can't be bought. Prices are set per
deployment, like the license: `MODULE_PRODUCTS_PRICE_MONTHLY_CENTS` and so on.

## Context — what exists today

| Need | Today | Gap |
|---|---|---|
| Selling | Stripe Checkout for one line: the license | checkout for a module |
| Changing a subscription | only the Stripe portal | add and remove lines ourselves: the portal can't update a subscription with several products, only cancel all of it |
| State | `sites.license_*`, overwritten by webhooks | state per module |
| Webhook | any event for a site *is* the license | tell apart which lines a subscription has |
| Sidebar | fixed list | a section for the site's modules |
| Public output | frozen renderers | show module content in every existing theme |
| Feature flag | `Masthead.Features` (`FEATURES`) | add `modules` |

## Definitions

- **On:** a free module that was added, or a paid one with status `active` or `canceling`
  and an end date in the future. `Modules.on?/2` is the only place that decides this. With
  the feature flag off, every module is off.
- **Attached:** the license or module is a line on the site's running subscription.
- **Canceling:** no longer attached, but on until the paid period ends.

## Data model

`site_modules`, one row per site and module, never deleted:

| Column | Meaning |
|---|---|
| `site_id`, `module` | unique together |
| `status` | `active`, `canceling`, `past_due`, `canceled` |
| `plan`, `expires_at` | period and end; both empty for a free module |
| `subscription_id` | the subscription it is a line on; empty when not attached |
| `settings` | jsonb, per module |

- `sites.license_subscription_id`: the same for the license, so that a gifted license is
  never ended by a module's subscription.
- `site_module_events`: append-only history (`started`, `renewed`, `canceling`,
  `canceled`, `past_due`, `reactivated`, `granted`) with amount. History can't be
  recovered later, so it is recorded from day one.
- `module_usage`: a counter per site, module and month. Counting messages instead would
  let someone delete messages to get past the limit.

## Billing

**First purchase:** Stripe Checkout starts the subscription.

**Next purchase:** the line is added to the running subscription. The rest of the current
period is charged at once, pro rata. The module goes on only when that payment succeeds
(`payment_behavior=pending_if_incomplete`); if the bank asks for approval, the owner is
sent to Stripe's payment page.

**Cancelling:** the line is removed without a refund, and the module stays on until the end
of the period. Stripe can't let a single line end later, so Masthead keeps that date. When
it was the last line, the subscription itself is set to end.

**Changing your mind** before the end puts the line back without a charge.

**Payment failed:** the license and all attached modules go off together, as the license
does today. Buying is blocked until the card is updated in the billing portal.

**Subscription set to end:** buying something new is blocked until it is resumed in the
billing portal; otherwise the new module would end with the rest.

**Webhooks stay the source of truth.** Each one overwrites the state of every line it
names, so a repeated delivery is harmless. A line that is missing was cancelled.

Lines are recognised by a fixed Stripe product per module, `masthead_module_<name>`,
created on first use. Any other product is the license, which keeps existing
subscriptions working unchanged.

## Admin

- **Modules** in the sidebar's "Manage" dropdown, with Theme, Users and Settings: the catalogue, with price, state, and add or
  cancel.
- A module that is on gets its own item in the sidebar, below Uploads.
- A dialog states what is charged, and when, before anything is bought.
- Opening a module that is off leads to the catalogue.

## Public site

The theme makes all HTML of a module; Masthead hands it the data. That takes a theme with
`render_version` `v2`, which is `v1` plus the following. Older themes render as they did and
can't show modules.

**Support is declared.** `"modules": ["forms", "products", "ecommerce", "bookings"]` in the manifest.
Without the templates of a module it lists, a theme can't be uploaded.

| Module | Templates | Addresses |
|---|---|---|
| Forms | `form` | `/forms/<slug>` |
| Products | `products`, `product` | `/products`, `/products/<slug>` |
| Ecommerce | `cart`, `order` | `/cart`, `/orders/<token>` |
| Bookings | `services`, `times`, `booking_form`, `booking` | `/book`, `/book/<service>`, `/bookings/<token>` |

These pages exist as soon as the module is on. A page the owner already has at `/products`
`/cart` or `/book` keeps that address.

**A module and a theme have to fit.** A module can't be added, bought or gifted while the
site's theme doesn't support it, such a theme can't be chosen while the module is on, and a
theme's new version can't drop a module that a site uses. `Masthead.Themes.Support` decides
all of this. One gap is left open on purpose: a payment that comes through after the theme
was changed does turn the module on, since it was paid for, and the admin then says that the
theme doesn't show it. Themes can be filtered by module.

**Fields place things.** The types `form`, `product`, `products` (all, or a category) and `service` go
where `text` and `file` do: tokens, page and post options, and inside `object` and `list`.
The owner picks from a menu; what is gone or switched off is empty in the template. There
are no shortcodes. `form_options`, `product_options` and `service_options` are fields of the theme for
every form, product or service.

**Tags wrap what a visitor sends:** `{% form %}`, `{% add_to_cart %}`, `{% update_cart %}`,
`{% checkout %}`, `{% book %}` and `{% cancel_booking %}`. Masthead writes the `<form>`, its address and the hidden inputs; what is
inside is the theme's.

**Texts** are the theme's too, as tokens. For what Masthead says itself, such as a required
field, there are English defaults in `Masthead.Themes.Messages`.

What a theme gets is described in `Masthead.CLI.Instructions`, which `masthead guide` prints. The
built-in Default theme supports every module and is the example.

## Modules in phase 1

**Forms.** Text, email, phone, long text, choice, date, number and checkbox fields.
Messages in the admin, by email to members with a confirmed address, and as CSV. Against spam: a hidden field, a
signed form that can't be sent within two seconds, and five messages per visitor per ten
minutes. Above the monthly limit visitors are told that the form can't take messages now,
so that no message disappears unnoticed.

**Products.** Name, photos, price, category, description, sold out, order. An optional
"order" button, a token of the theme, leads to one of the site's forms.

## Ecommerce

Behind a feature of its own, `FEATURES=modules,ecommerce`; without it the module stays
"coming soon".

**Money.** Each shop connects a Stripe account of its own (Connect, Accounts v2, with
Stripe's full dashboard). Payments are direct charges on that account: the shop is the
seller, pays Stripe's fees and carries refunds and disputes. Masthead takes no share.

**Buying.** `/cart` holds the cart, in the visitor's session. "Order and pay" makes the
order and sends the customer to Stripe Checkout, which asks for name, email, phone and
address. `/orders/<token>` then says how the order stands, without personal details.

**Stock** is optional per product. It is reserved while someone pays, for half an hour, and
comes back when they don't. One visitor can have five unpaid orders.

**No order may get lost.** The payment is written down by whichever comes first: Stripe's
webhook, the customer returning, or a job that asks Stripe after 35 minutes.

**Orders** (`/<site>/orders`): what to send to whom, mark as sent or ready, refund in full,
delete. Members and customers get emails; the customer's come in the shop's name and are
answered to the shop. Orders stay readable when the module is off.

**On the bill** Ecommerce replaces Products: that line goes, and its unused days are taken off.

**Not in it yet:** VAT and invoices, discounts, product variants, shipping costs per country
or weight, partial refunds from Masthead (one made at Stripe is noted), and an order export.

**Before the first real shop:** go through it with Stripe in test mode, including a shop's
own registration; turn on iDEAL for connected accounts; get advice on the terms, on Masthead
processing customers' data for the shops, and on how long orders are kept.

## Bookings

A proof of concept, behind `FEATURES=modules,bookings`.

**Visitors** choose a service at `/book` (or a page that shows them), a free time and
fill in their name and email. `/bookings/<token>` is the appointment's own page, to cancel it
or add it to a calendar; it doesn't show personal details. Emails: a confirmation, a reminder
the day before, and one when it is cancelled.

**Owners** set services with a duration, hours per weekday, days off, how late and how far
ahead one can book. Appointments are in `/<site>/bookings`, also when the module is off.

**One agenda.** A site has one appointment at a time, whatever the service. Two visitors
can't take the same time: the site's row is locked while the time is checked again.

**Time.** Hours are by the clock on the site's wall, bookings are moments. Postgres does the
conversion, summer time included.

**To decide before it is sold:** several people or rooms with an agenda each, paying in
advance through Ecommerce, syncing with Google or Outlook, moving an appointment, blocking
part of a day, and how long customers' details are kept.

## CLI

`list_modules`, and tools for forms and products, only offered when the flag is on. Buying,
cancelling and reading visitors' messages stay with a person. So do a shop's Stripe account,
orders and refunds; `get_shop` and `update_shop` do its settings.

## Phases

1. Module layer, Forms, Products
2. Try it with real Stripe in test mode, then a few pilot sites
3. Ecommerce: Stripe Connect, checkout, orders, refunds, and
   swapping Products for Ecommerce (built, not tried with real Stripe)
4. Bookings (proof of concept)
5. Module revenue on the growth dashboard

## Trying it locally

`FEATURES=modules,ecommerce,bookings mix phx.server`. In development, checkout and the billing portal are pages
of the app itself (`Masthead.Payments.Local`): they can also fail a payment, renew and end a
subscription. No money moves.

## Before the flag goes on in production

- Test buying, adding, cancelling and a failed payment against Stripe's test mode.
- Decide what happens with payment methods that don't support pending updates; SEPA direct
  debit, and with it iDEAL, isn't on Stripe's list.
- Update the pricing page, terms (they only name the site license) and privacy page.
- Decide how self-hosted installs without Stripe get paid modules. For now an operator
  can gift one for a number of months in `/admin`, under Sites → Pro and modules.
