# Design language

## Name

The app is **Magpie**, named after the magpie, a bird that collects shiny things. The app does the same: it's a place to gather things that catch your eye. The name is short, plain and a little playful.

The agent that powers it is **Maggie**, a nickname for Magpie. Use Maggie for the work AI does in the app, and Magpie for the app itself.

## Feel
A warm paper catalog of things you might buy. The items carry the color and personality; the app is paper, thin ink lines and type. It should feel like a high-end app made by Apple: few controls, exact alignment, nothing decorative.

## Color
| Token | Hex | Use | Contrast on `paper` |
|---|---|---|---|
| `paper` | #FDFBF7 | Window, Saved and Collection, forms | |
| `tile` | #F4EEE1 | Explore tiles, large image areas, drop areas | |
| `line` | #DED6C3 | Header line, form row lines. Never the only sign of a control | 1.4:1 |
| `edge` | #8C877E | Dashed drop areas. Never text | 3.5:1 |
| `ink-soft` | #5F5B55 | Labels, unselected tab, old prices | 6.5:1 |
| `ink` | #1D1D1F | Text, Ledger lines, solid buttons | 16.3:1 |
| `yellow` | #FEE079 | The accent. Behind a price that has dropped | |
| `tile-1` | #F8F5EE | Behind cutouts on Explore | |
| `tile-2` | #F5F0E6 | Behind cutouts on Explore | |
| `tile-3` | #F8F3E3 | Behind cutouts on Explore. The warmest | |
| `tile-4` | #EEEAE1 | Behind cutouts on Explore | |
| `tile-5` | #F3F3F5 | Behind cutouts on Explore. A light gray | |
| `photo-back` | #E3E3E4 | Behind the small photos in the item form. A gray | |
| `red` | #C62F21 | A box around a photo that OpenAI couldn't change | |
| `green` | #03725A | Reserved | 5.7:1 |
| `pink` | #ECB5BC | Reserved | |
| `purple` | #9CACD7 | Reserved | |
| `blue` | #0299DB | Reserved | 3.1:1 |

- Text uses `ink` or `ink-soft` only. Both pass 4.5:1 on `paper` and `tile`. On `yellow`, use `ink` only.
- `yellow` is the only accent in use. Use `ink` for all other emphasis, buttons included.
- `tile-1` to `tile-5` go behind cutouts on Explore, and behind the boxes of Collection's By color. Nowhere else. Tiles side by side, or one above the other, never share one, and `tile-1` never touches `tile-2`. All five appear about equally, in no visible order, with the gray spread out. The large two-column squares use only `tile-2`, `tile-4` or `tile-5`, because color looks stronger over a big area. `tile-1` to `tile-3` are close, so `tile-4` or `tile-5` goes between them where there's room. Where there's a choice, a product isn't on the shade closest to its own color: white products go on `tile-3` or `tile-4` first, then `tile-5`, and yellow products avoid `tile-3`.
- `green`, `pink`, `purple` and `blue` are reserved and have no use anywhere. Don't use one, or suggest it in a mock, until this file gives it a use.
- Light appearance only.

## Type
Two families, both built into macOS. Use the system font APIs and don't bundle either one off Apple platforms. Check the licences before shipping.

- **SF Pro** for everything on Explore, Saved, Collection and in forms. In web views: `-apple-system, BlinkMacSystemFont, "SF Pro Text", Inter, system-ui, sans-serif`.
- **New York**, the system serif, for Question and Title only. In web views: `ui-serif, "New York", Georgia, serif`. Browsers that can't reach New York show Georgia.

| Style | Size / line | Weight | Use |
|---|---|---|---|
| Question | 40 / 44 | 400, New York | First add screen only |
| Title | 26 / 31 | 400, New York | Screen title |
| Price | 18 / 24 | 400 | Ledger price; 600 on the save form |
| Body | 15 / 22 | 400 | Fields, buttons, notes |
| Filter | 13 / 18 | 400 | Filter bar and search on Saved and Collection |
| Control | 14 / 20 | 400, 600 when selected | Tabs, field labels |
| Caption | 13 / 17 | 400 | Maker and name in the Ledger |
| Notice | 14 / 20 | 400, italic | Messages about what's happening or went wrong |
| Tag | 11 / 14 | 600 | UK, EU, US, CN and KR tags. Nothing smaller |

Sentence case everywhere. Prices use tabular figures in columns.

## Space, lines, corners
- Spacing steps: 4, 8, 12, 16, 20, 28, 40, 56. Window margin on Explore: 20.
- Design window: 1280 x 800. Header: 52 high. Content scrolls under a fixed header.
- Lines are 1 px: `ink` in the Ledger, `line` elsewhere.
- Corners are square inside the window. macOS rounds the window itself.
- No shadows or gradients.

## Images
- Items are flat cutouts, front on, evenly lit, with the background removed.
- On Saved and Collection, cutouts sit directly on `paper`. On Explore, they sit on `tile-1` to `tile-5`. A photo with a plain background of its own sits on `tile`.
- Cutouts need a transparent background. A white box around an item shows on warm paper.
- Photos of an item being worn or in a room fill their tile edge to edge. Never put text over them.
- Never stretch or recolor a product. Mark generated images as generated.

## Components
- **Loading screen:** a small ink drawing of a magpie standing in front of two centered columns of saved items, six in all, on tiles. As they fade in, it tilts its head up once to watch them, and blinks. With Reduce Motion on, it stands still. No header, text or spinner, and lots of empty space around it. It stays for about three seconds, or longer if the app isn't ready. With nothing saved, the magpie is alone in the middle.
- **Header:** window controls left, Explore, Saved and Collection centered, plus button right. Selected tab is `ink` 600, the others `ink-soft` 400. No underline or pill. The line under the header is `line` on every screen.
- **Mood wall (Explore):** saved things only, never owned ones. Four columns at 1280, 20 gaps. Every tile is a square or a portrait, never wider than it is tall. A few squares span two columns. Pulling the wall down past the top shuffles it: a small ring fills in the space above the tiles and opens into the magpie's eye, which looks around and blinks for as long as the wall is held, and for at least two seconds. With Reduce Motion on, it stays a ring. Then the new order fades in. Nothing else changes the order. Clicking Explore again scrolls up to the top, or jumps there with Reduce Motion on. Image only, with maker and name available to VoiceOver.
- **Ledger (Saved):** everything saved and not owned. Five columns at 1280, shared 1 px `ink` lines. Maker left, name right, cutout centered, price bottom left. A lower price goes first, on `yellow`, with the old one struck through in `ink-soft`.
- **Collection:** everything owned, newest bought or added first. Squares with 1 px `ink` lines, six across at 1280 and more in a wider window, with the cutout centered and no text or price. The name shows when a picture is pointed at, and VoiceOver reads it.
- **Filter bar (Saved and Collection):** on Saved three wide filters, Category, Price and Buy in (Anywhere, UK, Europe, USA, China, Korea). On Collection three, Category, Sort and View. Sort is a plain list, Newest first, Oldest first, Price, low to high and Price, high to low, by the day bought and what was paid. What has neither goes last both ways, and in By type and By color it orders the things in each box. Each spans more than one grid column so the bar doesn't read as part of the grid: 44 high, 13 text. Label left in `ink-soft`, value right in `ink`, both at regular weight even when a filter is set, so the tabs stay the stronger element. The menus mark the current choice with a check. The Price menu also sorts, low to high or high to low, under a "Sort by" heading. No size control. Clicking the tab again while its list is showing clears the filters and scrolls to the top. Sorting stays on both, and the View goes back to Browse. On Explore, the same click scrolls to the top without changing the order.
- **By type and By color (Collection):** boxes ruled in `ink`, without labels. Only VoiceOver says what each one is. Pictures start at the left of their box, 16 apart and 24 from its edge. Clear space around a cutout isn't counted, and every picture in a row of boxes has the same height, from 120 to 200. Each row fills the width. A box with more than fits on a line takes a row of its own, with as many lines as it needs.
  - By type is on `paper`, with a box for each category. A category with more than eight things has a box for each type, and so does a category chosen in the filter.
  - By color has a box for White, Cream and pink, Yellow and orange, Red, Brown, Green, Blue, Purple, Gray and Black, in that order, then one for things without a cutout. Boxes that touch never share a shade. Gold is with yellow, olive with brown and navy with blue.
- **Search (Saved and Collection):** Command-F puts a search field with the cursor in it in place of the filters, in a bar of exactly the same height and text size, so the list under it never moves. The text starts where "Category" does, with the number of items in `ink-soft` and a × at the right. The list stays as it is until something is typed. Then it shows matches from everything on that tab, title matches first. Matches on Collection look like the Ledger without the price. Singulars and plurals count as the same, and a small slip in a longer word is forgiven when nothing has the word as typed. When the title and brand don't show the match, up to two lines of 13 text in `ink-soft` above the price say where it is, with the matched words at 600. With no match, "Nothing collected yet.", under a small magpie that leans over an empty, dashed spot, looks up and looks again. With Reduce Motion on, it stays leaning over the spot. Closing it goes back to the same place.
- **Empty collection:** on Explore, Saved, Collection and Search, a small magpie stands still, looks down and blinks now and then, except with Reduce Motion on. Under it, "Nothing collected yet." ("Nothing saved yet." on Saved), one line in `ink-soft` and, except on Search, an outlined "Add your first find" ("Add something you own" on Collection). On Saved and Collection the filters stay in place, dimmed. Explore also has a 560 wide part under a thin line about bringing in a list: words to copy for Claude in a box with 12 monospaced text, and "Import CSV…". One item is enough for the usual screens, except that Explore needs a saved one.
- **Import results:** when a file can't be added as it is, the result takes the place of the list part on Explore and nothing above it moves. In Settings the same result is a sheet. It says what's wrong in one title and one line, then gives words for Claude to fix the file, or lists the rows that can't be read, each with its number and a plain reason. From 40% unreadable rows, nothing is added.
- **Item page:** large cutout on `paper` with a row of small photos at the bottom left; the one showing has a 2 px `ink` outline. Once items are linked, a numbered "Related items" list always shows under the details. A small eye icon beside its label hides or shows their images on the left: crossed out when hidden, open when shown. Shown images sit loose around a smaller cutout, with numbers that match the list. If the main cutout needs to move or resize when images are shown or hidden, it animates to its new position. With Reduce Motion on, it goes straight there. Clicking a related item opens it, and Back returns. A two-finger swipe also goes back: the page moves with the fingers, on `paper` with a 1 px `line` at its left edge, over the page it goes back to. Let go past half the width, or with a flick, and it goes on. Otherwise it slides back into place. The header stays still. With Reduce Motion on, a swipe goes back at once. Over a row of photos that's too long to show at once, a swipe scrolls the row. At most eight images show; the list always has every item. The list has what's owned first, under "In my collection" with a filled dot, then "Saved" with an open one. The same dots are beside the numbers of the images. At the right of each row is "Bought 2024", or the price of something saved. With none linked, the whole section is gone. Details on the right, actions at the bottom right: Edit, an outlined "I bought it" on something saved, and "Open in shop". "Recommended by" is hidden when empty and added through Edit.
- **Sizes to compare with:** something saved has a section "Boots I own", named after its type, when something owned of that type has a size or a note on how it fits. Each has a 52 image, its name with the size, and the note in `ink-soft`, and clicking it opens it. The app never suggests a size.
- **Page of something owned:** the same page, with rows in place of the price and sections: Size, Fit, Product page, Bought, Bought in, Type, Notes, Description and Recommended by. Only the filled ones show, and the rest are added through Edit. Label column 128 wide, `line` between rows. The day and the price share one row, "1 January 2027 for $313". The row of photos ends with a dashed "Add" box, and the user's own photos come before the shop's. "Open product page" is outlined.
- **"I bought it":** a 480 wide sheet on `paper` with the photo, the name and four rows: Paid, Bought, Size and Photo. Paid starts as the saved price. The rest is optional. While they're empty, Bought and Size ask the same questions in `ink-soft` as in the form. Bought opens a calendar with 30 × 27 days, here and in the form. Its month is in 15 semibold and the weekdays are regular. The picked day is on `line`, today is semibold, and days after today are faded and can't be picked. "Move to Collection" is the solid button, and the item then shows on its page under Collection.
- **First add screen:** a switch, "I want it" or "I own it", then the question, the link field and the photo box. The switch is two 44 high boxes side by side, and the chosen one is solid `ink`. It starts on "I own it" when opened from Collection, and then the question is "What do you own?". The same ink magpie stands on the bottom edge of the box, looking up at the link. While there are photos in the box, it peeks out from behind the box's left side instead. It blinks now and then, except with Reduce Motion on. Photos stay in one centered row, whole, each with a small ×, and only Continue goes on. From four photos on, each has a 96 square. Five show at most, and the rest are counted beside them: "+ 3 more".
- **Item form:** the same when adding and editing: Name, Brand, Buy in, Price, Type, Link, Recommended by, Description, Notes, Related items (search your collection). When adding, what the shop's page gives is filled in and can be changed. Buy in is filled in from the brand's newest saved item. When that item says Anywhere or there isn't one, it's where Maggie says the brand is originally from, or else what the shop's page gives. Label column 128 wide, value beside it, `line` between rows. No boxed inputs. Related items has a box under its search field that is always four rows high and scrolls when there are more, with the linked items below it, so searching and linking never move the form. Left of Upload, a dashed box of the same size reads "Create cover" on two lines under a sparkle, until the first photo is one without a background. When removing a background or creating a cover fails, a 2 px `red` box goes around that photo or box until the next try, and pointing at it says why. Matches that are linked have a check mark at the right, and choosing one turns its link on or off.
- **Form of something owned:** has Size, Fit and Bought too, each with a question in `ink-soft` while it's empty, such as "How does it fit?". Price, Buy in and Link read Paid, Bought in and Product page. Pasting a product page into one that has none reads it, fills in only what's empty, puts the shop's photos last, and says under the link what came from there. Paid and Bought in are never filled from a shop's page, when adding or editing.
- **Buttons:** 44 high, square. One solid `ink` button per screen; the rest have a 1 px `ink` outline or are plain text.
- **Tag:** 1 px `ink` outline, 11 text at 600: UK, EU, US, CN or KR.
- **Notice:** one line in `ink-soft`, in the Notice style. A few words, 40 letters or so. In the form it sits between Delete and Cancel, on two lines if it has to, and stays there while the form scrolls. In the narrowest windows it's above the buttons. While a background is being removed or a cover created, it says so and Save is off.
- **Focus:** 2 px `ink` outline, 2 px away.

## UX principles

**Collecting comes before buying.** The app is a collection of things you like, and buying them is optional. Items stay for as long as you want them, without reminders, expiry dates or prompts to purchase. Price is one detail among several, so it never outranks the item itself.

**Let the objects shine.** The objects supply the color, character and playfulness, and the interface stays quiet so they are what you notice. Layout can be expressive through the scale and placement of the objects, while type, lines and controls stay the same on every screen.

**Let AI organize, keep the taste.** AI handles the work of keeping a collection in order, including product details, categories, currency and links between related items, and you can correct anything it gets wrong. What goes into the collection is always your decision, so the app doesn’t rank, score or recommend.

## Do and don't
- Do leave empty space empty. Don't fill it with badges, counts or tips.
- Do use weight and position for emphasis. Don't use a reserved color, or `tile-1` to `tile-5` outside Explore and By color.
- Do ask only for what the app can't work out.
- Do keep the same header on every screen. Don't add a sidebar.
- Don't show category sections on Explore.
- Don't add hand-drawn marks. The magpie is the only drawing, and it appears on the loading screen and the first add page. A small one walks along the line under "API Keys" in Settings, another looks for what an empty search didn't find, and another waits on the screens of an empty collection. Only its eye appears on Explore, while the wall is pulled down.
