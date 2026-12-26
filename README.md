# Magpie

A personal Mac app for collecting things I might want to buy: clothes, jewelry and things for the home. It's a place to browse my own collection, and it doesn't recommend anything.

Maggie is the agent inside the app. Maggie reads shop pages, fills in and tags new items, and suggests which ones are related.

## Status

The first version is built, apart from generating images. All seven milestones are in [PLAN.md](PLAN.md), with what's left.

## Opening it

Open `Magpie.xcodeproj` in Xcode and press Cmd+R. Items and photos are stored in `~/Library/Application Support/Magpie`. The catalog is imported the first time only.

To try things without touching the real collection, start the app with `-CollectionFolder <an empty folder>`.

`-LoadingAnimation columns` shows the other loading animation, and `-HoldLoading YES` keeps the loading screen up.

Photos aren't in this repo. To move to a new Mac, make a backup in Settings and restore it there. Without one, Download missing photos gets back the photos that came from shops.

Two things are built and switched off. They come on with these commands, and go off with `NO`:

- Maggie checking each new item for related ones: `defaults write com.vivqu.Magpie LinksNewItems -bool YES`
- Removing the background from new photos: `defaults write com.vivqu.Magpie CutsOutNewPhotos -bool YES`

Cmd+U runs the app's tests. The page reading, price and CSV tests run without the app: `cd MagpieCore && swift test`.

## What the first version does

- **Explore:** a wall of images from the collection.
- **All:** every item in a grid, filtered by category, price and where to buy it.
- **Item page:** photos, price, notes, who recommended it, and related items.
- **Add:** paste a link, check the details, save.
- **Prices in dollars:** pounds and euros are converted at that day's rate, and the original price is kept.
- **CSV file:** export the whole collection as one table, or import one. An import only adds items, and never changes one that's there.
- **Backup:** a folder with the collection and every photo, made and restored from Settings.

Everything is stored on this Mac. There's no server and no account.

## Documents

- [PLAN.md](PLAN.md): how it gets built, in seven milestones.
- [LINK-TEST.md](LINK-TEST.md): what the 103 shop links gave when read automatically.
- [DESIGN.md](DESIGN.md): colors, type, components and UX principles. Follow it for anything on screen.
- [Mocks](https://claude.ai/artifact/UcN3q9wGMeXjW8d6E1YzDv#page-page-kffqic): every screen in the first version (private link).
