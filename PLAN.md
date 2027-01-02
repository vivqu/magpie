# Plan

Build Magpie as a native SwiftUI app that stores everything on the Mac. It covers the screens in the [mocks](https://claude.ai/artifact/UcN3q9wGMeXjW8d6E1YzDv#page-page-kffqic): the loading screen, Explore, All, the item page, Add and Edit, plus CSV export.

Start by importing my own list of 104 items, 103 of them with links, so there is real data to test against from the first milestone. The list stays on my Mac and isn't in this repo. A new copy of the app starts empty, see [GETTING_STARTED.md](GETTING_STARTED.md).

**Not in the first version:** price drops, boards, more filters, sorting by anything but price. Recommendations aren't planned at all.

## Milestones

Each one leaves a working app.

| Milestone | What gets built | Done when |
|---|---|---|
| 1. The list in a window | Xcode project, storage, CSV import, All grid with Category, Price and Buy in filters | All 104 items show up and filter correctly |
| 2. Item page and Edit | Item layout, photo row, editing every field, uploading an image, app icon, photos and missing prices for the existing items, sorting by price, the USA tag | Any item can be fixed without touching the CSV |
| 3. Add from a link | Page reading, price conversion, UK, Europe, USA, China and Korea tags, duplicate check, every state of the save form, Settings rows for the shop page switch and the month's estimated cost | A new link becomes a saved item, and a page that can't be read can still be saved by hand |
| 4. Cutouts and Explore | Background removal, picking the best photo, the image wall, the loading screen | Tiles on Explore are confirmed with real product images, or changed |
| 5. Related items | Linking by hand, the eye icon and its animation, then links suggested by Maggie | Images show and hide smoothly, and any link Maggie made can be removed |
| 6. Design pass | DESIGN.md applied to every screen | Each screen is approved against the mocks |
| 7. Export and generated images | CSV export, backup, their Settings rows, creating a flat cover photo from an item's photos | The exported CSV imports back without losing anything |

On the loading screen, each item fades in at its own moment to show the loading progress.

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

- **Item:** name, brand, type, category, link, description, notes, recommended by (name and link), Buy in (UK, Europe, USA, China, Korea or anywhere), date added.
- **Price:** original amount and currency, exchange rate, rate date, US dollars once converted, and whether I entered it.
- **Owned item:** whether it's owned, size, how it fits, date bought. What was paid is its price, and where it was bought is its Buy in.
- **Image:** the original file, the cutout, its order, and whether it was generated or uploaded.
- **Link between two items:** who made it, me or Maggie.

## First tasks

- [x] Create the Xcode project, theme file and test target
- [x] Add the item, price, image and link models
- [x] Import the list from a CSV file and report any row that fails
- [x] Build the window header with Explore, All and the plus button
- [x] Build the All grid
- [x] Add the Category, Price and Buy in filters
- [x] Test page reading on all 103 links

The last task doesn't depend on any screen, so it can run alongside the others.

## Milestone 2 tasks

- [x] Add the app icon
- [x] Build the item page with its photo row
- [x] Build Edit for every field, with uploading and dropping in an image
- [x] Fetch photos for the existing items from their shop pages
- [x] Put a × on each photo in Edit, and drag photos to reorder them. The first is the main photo everywhere
- [x] Look up the missing prices on the shops' own pages
- [x] Sort by price from the Price menu
- [x] Add USA to Buy in, for US brands and items sold only in the US
- [x] Add China to Buy in, for brands based in China and items sold mainly there
- [x] Add Korea to Buy in, for brands based in Korea and items sold mainly there

## Milestone 3 tasks

- [x] Delete an item from Edit, after a confirmation that names it
- [x] Read a pasted link's page, and convert its price at the latest European Central Bank rate
- [x] Have Maggie fill in only what's missing, with every value checked
- [x] Have Maggie say where the brand is originally from, to fill in Buy in when the brand's saved items have no place
- [x] Build every state of the add form, including pages that can't be read and links already saved
- [x] Add the Settings rows for the shop page switch and this month's estimated cost
- [x] Try 10 real links in a separate collection
- [x] Check the existing items with links for US-only shops, and tag the 5 that say so

## Milestone 4 tasks

- [x] Build Explore, a wall of the collection's photos that keeps its layout between launches
- [x] Build the loading screen, with two animations to choose between
- [x] Measure opening and scrolling with 2,000 made-up items
- [x] Choose a loading animation, and remove the other
- [x] Remove photo backgrounds with Vision, and try it on 20 real photos
- [x] Put cutouts on five light shades on Explore
- [x] Keep one photo for each angle and one of a person, or a front and a back for clothes shown only on a person. The save screen offers the rest until the item is saved, and then they're deleted
- [x] Use only square and portrait tiles on Explore
- [x] Shuffle Explore by pulling it down, or with View > Shuffle Explore. The order stays the same until the next pull

## Milestone 5 tasks

- [x] Link items by hand in Edit and on the save screen. A link works both ways
- [x] Show the numbered list on the item page, with the eye that shows and hides the pictures
- [x] Skip every animation when Reduce Motion is on
- [x] Have Maggie suggest links across the collection once. A link the user removes never comes back
- [x] Check each new item saved from a link for related items, after it's saved (built, and off until Maggie's links have been looked over)

## Milestone 6 tasks

- [x] Put the colors, type, spacing and lines from DESIGN.md on every screen
- [x] Show a square ink outline on what has the keyboard
- [x] Get approval for each screen

## Milestone 7 tasks

- [x] Keep each photo's web address and order in the CSV file, main photo first
- [x] Add "Download missing photos" to Settings, for moving to a new Mac. It never replaces a photo, can be stopped and carried on, and lists the ones it couldn't get
- [x] Include the photo files in the automatic backup made before a storage change
- [x] Export the collection as CSV from Settings, with photo addresses and related items
- [x] Import a CSV file from Settings. It only adds items that aren't in the collection, and never changes one that is
- [x] Back up to a folder from Settings, photo files included. Photos added by hand have no web address, so only a backup can bring them back
- [x] Restore a backup from Settings. The collection it replaces is kept in Backups
- [x] Keep the categories and types in `categories.json`, next to the collection, so each person can change them. A new collection starts with the standard set
- [x] Show how to start on the empty Explore, All and Search screens, with a way to import a list and words to give Claude
- [x] Explain what's wrong with a file that can't be imported, the same on Explore and in Settings. From 40% unreadable rows, nothing is added
- [x] Save new photos that have a background as JPEG when that's smaller, once they're kept with an item. Photos that are see-through anywhere stay as they are
- [x] Create a flat cover photo from an item's photos with OpenAI, when adding or editing it. Only on a click, and offered until the first photo is one without a background
- [x] Go back from an item's page with a two-finger swipe, as the back arrow does. Nothing happens in a form
- [x] Move an item's page with the fingers during that swipe, over the page it goes back to

## Version 2: Collection

Things already owned get a tab of their own, next to the ones only saved.

- [x] Store whether an item is owned, its size, how it fits and when it was bought, and add them to the CSV file
- [x] Rename All to Saved, and add Collection with its grid, filters, search and empty screen
- [x] Add "I bought it" on a saved item, "I own it" on the add page, and "Move to Saved" in Edit
- [x] Give owned items their own details, with a prompt for each empty one, and read a product page pasted in Edit
- [x] Show Collection by type and by color
- [x] Show which related items are owned, and the sizes and fit of owned items like the one being looked at

## Settings

| Row | Milestone |
|---|---|
| Claude API key | Done |
| Shop page switch | Done |
| This month's estimated cost, from the token counts in Claude's replies | Done |
| Download missing photos | Done |
| CSV import, CSV export, backup and restore | Done |
| Number of items collected | Done |

## Risks

| Risk | How to find out early | Fallback |
|---|---|---|
| Shops block the app or hide their data | Run all 103 links through a small test | Drag in an image and fill in the form by hand |
| Cutouts look rough on jewelry, straps and white items | Try 20 real photos before milestone 4 | Keep the original photo, or upload a better one |
| Type and UK or Europe tags are wrong | Compare with the 104 items. Most tags in the current CSV are unchecked guesses | Every tag can be edited, and an edit is never overwritten |
| Data is lost when storage changes | Back up before each update, and test a CSV export and re-import | Restore from the backup |
