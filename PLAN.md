# Plan

Build Magpie as a native SwiftUI app that stores everything on the Mac. It covers the screens in the [mocks](https://claude.ai/artifact/UcN3q9wGMeXjW8d6E1YzDv#page-page-kffqic): the loading screen, Explore, All, the item page, Add and Edit, plus CSV export.

Start by importing the existing list. It has 104 items, 103 of them with links, so there is real data to test against from the first milestone.

**Not in the first version:** boards, clothes I already own, more filters and sorting. Recommendations aren't planned at all.

## Milestones

Each one leaves a working app.

| Milestone | What gets built | Done when |
|---|---|---|
| 1. The list in a window | Xcode project, storage, CSV import, All grid with Category, Price and Buy in filters | All 104 items show up and filter correctly |
| 2. Item page and Edit | Item layout, photo row, editing every field, uploading an image | Any item can be fixed without touching the CSV |
| 3. Add from a link | Page reading, price conversion, UK and Europe tags, duplicate check, every state of the save form | A new link becomes a saved item, and a page that can't be read can still be saved by hand |
| 4. Cutouts and Explore | Background removal, picking the best photo, the image wall, the loading screen | Tiles on Explore are confirmed with real product images, or changed |
| 5. Related items | Linking by hand, the eye icon and its animation, then links suggested by Maggie | Images show and hide smoothly, and any link Maggie made can be removed |
| 6. Design pass | DESIGN.md applied to every screen | Each screen is approved against the mocks |
| 7. Export and generated images | CSV export, backup, generating a flat image when no good photo exists | The exported CSV imports back without losing anything |

In milestone 4, explore two animations for the loading screen. Either the grid fades in gently and scrolls slowly, as if scrolling through the app, or each item fades in at its own moment to show the loading progress.

Milestones 1 to 5 use the plain wireframe look. Colors, type and spacing live in one theme file from the start, so the design pass changes values instead of rebuilding screens.

## Technical choices

| Part | Choice | Why |
|---|---|---|
| Interface | SwiftUI, macOS 26 or later, built with Xcode 26.3 | Native controls, SF Pro and New York, built-in animation |
| Storage | SwiftData, with images as files in the app's folder | Enough for hundreds of items and one person |
| Product details | The page's structured product data first (JSON-LD, Shopify product JSON), then Maggie for the rest | Many shops already publish name, image, price and currency |
| Maggie | Claude API over HTTPS | Only called when the app can't read something itself |
| Exchange rates | [Frankfurter](https://frankfurter.dev), limited to European Central Bank rates | Free, no key, and has past dates |
| Cutouts | Apple's Vision framework | Runs on the Mac, so nothing is uploaded |
| API key | macOS Keychain | Never stored in this repo or the CSV |

Page reading, prices and CSV go in a separate module that can be tested without opening the app.

Text from shop pages is untrusted. Maggie gets no tools when reading a page, and can only return the form's fields.

## What the app stores

- **Item:** name, brand, type, category, link, description, notes, recommended by (name and link), Buy in (UK, Europe or anywhere), date added.
- **Price:** original amount and currency, exchange rate, rate date, US dollars, and the previous price if it dropped.
- **Image:** the original file, the cutout, its order, and whether it was generated.
- **Link between two items:** who made it, me or Maggie.

## First tasks

- [ ] Create the Xcode project, theme file and test target
- [ ] Add the item, price, image and link models
- [ ] Import `catalog.csv` and report any row that fails
- [ ] Build the window header with Explore, All and the plus button
- [ ] Build the All grid
- [ ] Add the Category, Price and Buy in filters
- [ ] Test page reading on all 103 links and write up the results

The last task doesn't depend on any screen, so it can run alongside the others.

## Risks

| Risk | How to find out early | Fallback |
|---|---|---|
| Shops block the app or hide their data | Run all 103 links through a small test | Drag in an image and fill in the form by hand |
| Cutouts look rough on jewelry, straps and white items | Try 20 real photos before milestone 4 | Keep the original photo, or upload a better one |
| Type and UK or Europe tags are wrong | Compare with the 104 items. Most tags in the current CSV are unchecked guesses | Every tag can be edited, and an edit is never overwritten |
| Data is lost when storage changes | Back up before each update, and test a CSV export and re-import | Restore from the backup |

## Still to decide

- Can Maggie send shop page text to the Claude API? It needs an API key, billed separately from a claude.ai plan. (Milestone 3)
- Where do price drops come from? Suggested: editing the price by hand, or a CSV sent back by deal agents. (Milestone 3)
- Which service generates flat images? Claude can't generate photos, so this needs a second provider. (Milestone 7)
