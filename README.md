# Magpie

![Magpie's Explore screen, a wall of saved things: a toy lamb, orange tape, gold hairpins, a scarf and clothes](images/magpie.jpg)

Magpie is a Mac app for collecting things that catch your eye: clothes, jewelry, things for the home. Paste a link from a shop, and it saves the item with its photos, price and your notes. Then you can browse everything you've gathered in one place, instead of across tabs, bookmarks and lists.

It's named after the magpie, the bird that collects shiny things. Maggie is both the magpie you see in the app and the AI agent that reads shop pages and fills in the details.

Everything is stored on your Mac. There's no server and no account.

## Design philosophy

- **Collecting comes before buying.** Magpie is a collection of things you like, and buying them is optional. There are no reminders, expiry dates or prompts to purchase.
- **Let the objects shine.** The objects supply the color and character. The interface is paper, thin ink lines and type, and stays quiet so they are what you notice.
- **Let AI organize, keep the taste.** AI keeps the collection in order, and you can correct anything it gets wrong. What goes in is always your decision, so the app doesn't rank, score or recommend.

The full version is in [DESIGN.md](DESIGN.md).

## Build and run it

You need:

- A Mac with macOS 26 or later
- [Xcode](https://developer.apple.com/xcode/) 26.3 or later, which is free. Open it once after installing, so it can finish setting up

You don't need a paid Apple developer account.

### Get the code

```
git clone https://github.com/vivqu/magpie.git
cd magpie
```

While the repo is private, you need an invitation first.

### With Xcode

1. Open `Magpie.xcodeproj`.
2. Click the blue Magpie project at the top of the sidebar, then the **Magpie** target, then **Signing & Capabilities**.
3. Set **Team** to **None** and **Signing Certificate** to **Sign to Run Locally**. The project is set to its owner's Apple team, which only works on their Mac.
4. Press Cmd+R.

### With Terminal

This does the same without changing the project:

```
xcodebuild -project Magpie.xcodeproj -scheme Magpie -derivedDataPath build CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= build
open build/Build/Products/Debug/Magpie.app
```

### Keep it

The built app is in the project's `build` folder if you used Terminal. Copy `Magpie.app` to Applications to open it like any other app.

To update, run `git pull`, build again and replace the copy. Your collection is stored separately, so it stays.

## Next

Magpie starts empty. [GETTING_STARTED.md](GETTING_STARTED.md) explains how to add a Claude key, import a list you already have and move a collection to another Mac.

## What it does

- **Explore:** a wall of images of everything you've saved. What you own is on Collection.
- **Saved:** the things you want in a grid, filtered by category, price and where to buy it.
- **Collection:** the things you own, as a wall of pictures, by type or by color, filtered by category and sorted by when you bought them or what you paid.
- **Item page:** photos, price, notes, who recommended it, and related items.
- **Add:** paste a link, check the details, save. Say whether you want it or own it.
- **I bought it:** moves something you saved to your Collection.
- **Prices in dollars:** other currencies are converted at that day's rate, and the original price is kept.
- **CSV file:** export the whole collection as one table, or import one. An import only adds items, and never changes one that's there.
- **Backup:** a folder with the collection and every photo, made and restored from Settings.

## Working on the code

Cmd+U runs the app's tests. The page reading, price and CSV tests run without the app: `cd MagpieCore && swift test`.

To try things without touching your real collection, start the app with `-CollectionFolder <an empty folder>`. `-HoldLoading YES` keeps the loading screen up.

Two things are built and switched off. They come on with these commands, and go off with `NO`:

- Maggie checking each new item for related ones: `defaults write com.vivqu.Magpie LinksNewItems -bool YES`
- Removing the background from new photos: `defaults write com.vivqu.Magpie CutsOutNewPhotos -bool YES`

More to read:

- [PLAN.md](PLAN.md): how it was built, in seven milestones, and what's left.
- [DESIGN.md](DESIGN.md): colors, type, components and UX principles. Follow it for anything on screen.
- `mocks/`: pictures of the screens.

## License

Copyright (C) 2026 Vivian Qu

Magpie is licensed under the [GNU General Public License, version 3 only](LICENSE). You can use, change and share it. If you share your version, you need to share its source code under the same license. It comes with no warranty.

Product photos shown in the pictures of the app belong to their owners and aren't covered by this license.
