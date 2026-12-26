# Link test

Tried all 103 links in `catalog.csv` once on 2026-12-26, with one plain request each, and read only the product data the page publishes for machines. No browser, no Maggie.

| Found | Links |
|---|---|
| Name | 77 of 103 |
| Price | 75 of 103 |
| Currency | 75 of 103 |
| Image | 77 of 103 |
| All four | 75 of 103 |
| Nothing | 26 of 103 |

## What it means

- **Nearly half the links that gave nothing aren't product pages.** Of the 26, two shops refused the request (Sephora and Anthropologie), ten are Amazon, which publishes no product data, and two are product pages with none (Meyn and Mor, Roterfaden). The other twelve open a homepage, a collection, an article or a password page.
- **Amazon is the biggest gap.** Its pages did load, so Maggie could read them in milestone 3.
- **James Street's shop is behind a password page,** so its track jacket can't be reached.
- **Many shops answered in euros,** because they guess the country from the connection. The price Magpie saves depends on where the Mac is.
- **Negative Underwear publishes prices in cents, and Electric Picks can name the wrong currency.** The reader now checks one source against another to catch both.
- A Shopify shop also has a separate product JSON address. It wasn't tried, because that would have been a second request. The Shopify row below counts only product data inside the page.
- This read the pages without running their scripts. A page loaded in a real browser view may give more.

## Where it came from

| Source | Pages that had it | Gave all four by itself |
|---|---|---|
| JSON-LD | 73 | 73 |
| Shopify product JSON | 62 | 11 |
| Meta tags | 65 | 56 |

## Links that gave nothing

| Item | Shop | What happened |
|---|---|---|
| item-002 | sephora.com | HTTP 403 |
| item-005 | amazon.com | Page loaded, but with no product data |
| item-006 | amazon.com | Page loaded, but with no product data |
| item-015 | littlerooms.com | Page loaded, but with no product data |
| item-022 | meynandmor.com | Page loaded, but with no product data |
| item-031 | anthropologie.com | HTTP 403 |
| item-043 | jamesstreetco.com | Page loaded, but with no product data |
| item-052 | umawang.com | Page loaded, but with no product data |
| item-053 | ao-yes.com | Page loaded, but with no product data |
| item-054 | ziggychen.com | Page loaded, but with no product data |
| item-055 | withnothingunderneath.com | Page loaded, but with no product data |
| item-071 | elselingerie.com | Page loaded, but with no product data |
| item-076 | remio.substack.com | Page loaded, but with no product data |
| item-077 | roterfaden.de | Page loaded, but with no product data |
| item-078 | heyoasis.com | Page loaded, but with no product data |
| item-079 | daylightcomputer.com | Page loaded, but with no product data |
| item-084 | amazon.co.uk | Page loaded, but with no product data |
| item-086 | kestrelshop.com | Page loaded, but with no product data |
| item-087 | amzn.eu | Page loaded, but with no product data |
| item-088 | amzn.eu | Page loaded, but with no product data |
| item-089 | amzn.eu | Page loaded, but with no product data |
| item-092 | amazon.com | Page loaded, but with no product data |
| item-093 | amazon.com | Page loaded, but with no product data |
| item-094 | amazon.com | Page loaded, but with no product data |
| item-098 | bluskilletironware.com | Page loaded, but with no product data |
| item-100 | amazon.com | Page loaded, but with no product data |

## Links missing something

| Item | Shop | Missing |
|---|---|---|
| item-075 | target.com | price, currency |
| item-082 | thepoplight.com | price, currency |
