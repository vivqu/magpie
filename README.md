# Magpie

A personal Mac app for collecting things I might want to buy: clothes, jewelry and things for the home. It's a place to browse my own collection, and it doesn't recommend anything.

Maggie is the agent inside the app. Maggie reads shop pages, fills in and tags new items, and suggests which ones are related.

## Status

Milestones 1 to 3 are built: the list of 104 items with filters and sorting by price, the item page with photos, Edit, adding an item from a link with Maggie filling in what's missing, and Settings. Explore and the loading screen are built too. Cutouts come next.

## Opening it

Open `Magpie.xcodeproj` in Xcode and press Cmd+R. Items and photos are stored in `~/Library/Application Support/Magpie`. The catalog is imported the first time only.

To try things without touching the real collection, start the app with `-CollectionFolder <an empty folder>`.

`-LoadingAnimation columns` shows the other loading animation, and `-HoldLoading YES` keeps the loading screen up.

Photos aren't in this repo. On a new Mac, use Download missing photos in Settings.

Cmd+U runs the app's tests. The page reading, price and CSV tests run without the app: `cd MagpieCore && swift test`.

## What the first version does

- **Explore:** a wall of images from the collection.
- **All:** every item in a grid, filtered by category, price and where to buy it.
- **Item page:** photos, price, notes, who recommended it, and related items.
- **Add:** paste a link, check the details, save.
- **Prices in dollars:** pounds and euros are converted at that day's rate, and the original price is kept.
- **CSV export:** the whole collection in one file.

Everything is stored on this Mac. There's no server and no account.

## Documents

- [PLAN.md](PLAN.md): how it gets built, in seven milestones.
- [LINK-TEST.md](LINK-TEST.md): what the 103 shop links gave when read automatically.
- [DESIGN.md](DESIGN.md): colors, type, components and UX principles. Follow it for anything on screen.
- [Mocks](https://claude.ai/artifact/UcN3q9wGMeXjW8d6E1YzDv#page-page-kffqic): every screen in the first version (private link).
