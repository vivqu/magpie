# Getting started

Magpie starts empty. You can add things one link at a time, or bring in a list you already have as a CSV file. Your collection is stored on your Mac.

If you haven't opened Magpie yet, [README.md](README.md) explains how to build and run it.

## Add your Claude key (optional)

Maggie, the agent inside Magpie, uses Claude to read shop pages. In **Magpie > Settings**, paste a key from the [Claude Console](https://platform.claude.com) next to **Claude API key**. Anthropic bills you for what Maggie uses, roughly 2 cents for each link you add.

Without a key, Magpie still fills in what a shop's page publishes about its product, often the name, price and photos. You fill in the rest.

The OpenAI key is only for removing photo backgrounds and creating cover photos.

## Add one thing

Click **+**, paste a link and click **Continue**. Check the details, then save.

## Import a list

### 1. Fill in the example file

Make a copy of [example.csv](example.csv) and open it in Numbers, Excel or Google Sheets. Replace the three example rows with your own, one row for each item.

Keep the first row as it is. Only `id` and `name` have to be filled in. Leave anything else blank if you don't have it, but don't delete its column.

| Column | What goes in it |
|---|---|
| `id` | Any short text that's different for every row, such as `my-001` |
| `name` | What it is |
| `brand` | Who makes it |
| `category`, `type` | Your own words, such as `Home` and `Lamps`. Categories become the filter on Saved and Collection |
| `original_price` | Numbers only: `1299.00`, not `$1,299` |
| `original_currency` | The three-letter code, such as `USD`, `GBP` or `EUR`. Every price needs one |
| `price_usd` | For a price in dollars, the same number as `original_price`. For any other currency, leave it blank, and Magpie converts it the next time you open it or switch to it |
| `url` | The product page, starting with `https://` |
| `image_url` | A photo's web address, if you have one |
| `where_to_buy` | Blank, or one of `UK brand`, `European brand`, `US only`, `Chinese brand`, `Korean brand` |
| `found_through` | Who or what recommended it |
| `found_through_url` | A link to the recommendation |
| `description`, `notes` | Anything you like |
| `date_added` | Year first: `2027-01-15`. If your spreadsheet changes how it looks, format the column as text and type it again |

Leave the other columns blank. Magpie fills them in when it exports a collection.

For things you already own, you can add any of these columns after the last one:

| Column | What goes in it |
|---|---|
| `owned` | `yes` for something you own, which goes on Collection. Blank for something you want |
| `size` | The size you have |
| `fit` | How it fits, in your own words |
| `date_bought` | Year first, like `date_added` |

For something you own, `original_price` is what you paid.

**If your list is long, or in a notes app or a document,** let Claude make the file. Give it your list with this prompt:

```
Read GETTING_STARTED.md in my magpie folder. Then turn the list I'm giving you into a CSV file I can import into Magpie.
```

If Claude can't open the folder, attach this document too. These are the rules for it to follow:

- Copy the first row of `example.csv` exactly: `id,brand,name,category,type,price_usd,original_price,original_currency,fx_rate_to_usd,fx_date,price_entered_by,url,image_url,where_to_buy,found_through,found_through_url,description,notes,date_added`
- Fill in the columns as the table says, and give every row its own `id`.
- Leave blank anything the list doesn't say. Don't guess.
- Include every item on the list.

### 2. Import it

1. Save or export the file as CSV. In Excel, choose **CSV UTF-8**.
2. In Magpie, click **Import CSV…** on the Explore screen. Once you have items, it's in **Settings** instead: find **CSV file** and click **Import…**
3. Magpie says how many items it will add. If it can't read some rows, it lists each one with its row number and the reason. Click **Add**.

If 40% or more of the rows can't be read, or the file is missing columns, nothing is added. Magpie then gives you a prompt to copy, so Claude can fix the file.

To fix rows that couldn't be read, correct them in the file and import it again. Items you already have are skipped, so nothing is added twice. Magpie knows them by their `id`, so don't change those. For the same reason, a later import never changes an item. Edit it in Magpie instead.

### 3. Get the photos

- **Rows with only a product link:** quit Magpie and open it again. It visits the links one at a time and collects photos, so a long list takes a while. With a Claude key, Maggie chooses which photos to keep, which adds to your Claude bill.
- **Rows with an `image_url`:** click **Download missing photos** in Settings.

Some shops block this. For those, open the item, click **Edit** and add a photo yourself.

An import doesn't look up missing names, prices or descriptions. Only adding a link with **+** does that.

## Change the categories

Magpie comes with a standard set of categories, such as Clothes, Home and Jewelry. Maggie sorts what you add into them.

To change them, open `~/Library/Application Support/Magpie/categories.json` in a text editor. Add, rename or remove categories and the types inside them, then save. Maggie uses the new list for the next link you add. Things you already saved keep their category.

Maggie also uses any category that's already in your collection, including ones you import.

## Move a collection to another Mac

Use a backup, which includes your photos. In Settings, click **Back up…** on the old Mac, copy the folder over, then click **Restore…** on the new one. API keys aren't in a backup, so add them again.

## Where your things are kept

Your collection is in `~/Library/Application Support/Magpie`, outside the project folder. It never goes to GitHub.
