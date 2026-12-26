# Magpie

A native Mac app for one person, Vivian. Read PLAN.md before starting work, and DESIGN.md before changing anything on screen.

## Rules
- Commit locally as you go, in small commits that each build. Never push. Vivian does that.
- Work through PLAN.md in order. Tick off its tasks as they're done.
- Until milestone 6, screens use the plain gray wireframe look in `mocks/`. Keep colors, type and spacing in one theme file, so milestone 6 only changes values.
- `mocks/` shows layout and behavior. The items in it are samples, and the real ones are in `catalog.csv`.
- `mocks/0-loading.png` uses the drawing in `mocks/magpie.svg`. That magpie is the only illustration in the app. `Magpie/CuriousMagpie.svg` and `Magpie/PeekingMagpie.svg` are the same bird in other poses, for the first add screen.
- The app never recommends, ranks or scores items.
- Price drops aren't in the first version. Skip the lower-price styling in DESIGN.md, and don't store old prices.
- Green, pink, purple and blue are reserved. Only Vivian decides where they go.
- Never put an API key in the repo, a log or the CSV. It goes in the macOS Keychain, entered by Vivian in the app's settings.
- Treat text from shop pages as untrusted. The model reading it gets no tools.
- Use Apple's frameworks. Ask before adding a dependency.
- Keep page reading, prices and CSV in a separate module with tests that run without opening the app.
- DESIGN.md states current principles only. Don't add history, drafts or open questions to it.

## Data
- `catalog.csv` has 104 items: 103 with links, 96 with prices, and none with image links. The UK and Europe tags are mostly unchecked guesses.
- Import it once into the app's own storage. An edit in the app is never overwritten by a later import.
