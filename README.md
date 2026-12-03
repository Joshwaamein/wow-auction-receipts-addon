# AuctionReceipts

<p align="center">
  <img src="images/logo.png" alt="AuctionReceipts logo: a receipt with a profit and loss chart and a gold coin" width="160">
</p>

<p align="center">
  <a href="https://www.curseforge.com/wow/addons/auctionreceipts">AuctionReceipts on CurseForge</a>
</p>

A World of Warcraft addon for the WoW Forever client (build 1.60.1, interface
`16001`) that keeps a record of what you do at the auction house and at
vendors, what you spend on flights, repairs and training, what quests and loot
give you, and your trades and mail with other players. A window shows the
record with filters, profit and loss, and a CSV export, and item tooltips show
what an item last sold and was bought for. It needs no other addon.

Status: version 0.9.0. The tests pass. Twelve kinds of entry have been
recorded in the game: `repair`, `training`, `post`, `sell`, `buy`, `expired`,
`flight`, `loot`, `quest`, `vendorSell`, `vendorBuy` and `mailSent`. Packed
text the game saved decodes outside it. The amounts have not been compared
with what happened in the game. The charts have been seen in the game. Not
yet confirmed there: the other eight kinds, loot from a container, the
auction house tab, the minimap button and the delete question.

The code of version 0.9.0 has been tried in the game. A record made by
version 0.8.0 loaded with its entries still there, and an expired auction, a
vendor sale, a vendor purchase, a flight and a repair were each recorded
once. Its other changes have only been run in the tests: what happens when
the game refuses or never answers a request, the mending of damaged saved
data, and the backup script.

## What it records

| Entry (`kind`) | Recorded when | Source |
|---|---|---|
| `buy` | You collect the purchase invoice mail | Invoice (`buyer`) |
| `sell` | You collect the sale invoice mail | Invoice (`seller`) |
| `post` | The game confirms the auction was created | The post you asked for |
| `expired` | You collect the returned item | Mail subject |
| `cancelled` | You collect the returned item | Mail subject |
| `outbid` | You collect the returned bid | Mail subject |
| `flight` | You are seen on the flight, or your gold falls, after you pick a destination. A flight that costs nothing is recorded when the flight map closes | The flight master's price |
| `repair` | Your gear is repaired and your gold has moved | The fall in the repair bill |
| `trade` | The game says a trade with another player completed | Both sides as they stood when a player last accepted |
| `mailSent` | The game says your mail to another player was sent | The mail as you sent it |
| `mailCollected` | You take the gold from another player's mail | The mail's gold |
| `codPaid` | You pay the charge on another player's mail to take its item | The mail's charge |
| `vendorSell` | The item leaves your bags after you sell it to a vendor | The vendor price of what left |
| `vendorBuy` | The items reach your bags after you buy from a vendor | The vendor's price |
| `vendorBuyback` | The items reach your bags after you buy them back | The buyback price |
| `vendorRefund` | The item leaves your bags or your worn gear after you hand it back for a refund | What the game says was paid for it |
| `training` | The trainer stops offering a lesson of that name, rank and cost, and your gold has fallen by its cost | The trainer's price |
| `quest` | Two seconds after you hand a quest in, or when you leave the world if that comes first | What the game reports for the hand-in |
| `loot` | The loot window closes, once for each creature, object or container the loot came from | What you took from the loot window |
| `tokenBuy` | The game says your WoW Token purchase succeeded | The price the game guaranteed when it asked you to confirm |

A "Sale Pending" notice (`seller_temp_invoice`) is not recorded. The sale is
recorded from the paid invoice that follows it.

Limits:

- Anything that arrives by mail is missing until you collect that mail, and
  its `time` is when you collected it, not when it happened.
- A post of several items is recorded once, with the quantity you asked for.
  If the game created only some of them, the entry overstates the count.
- The game is given five seconds to answer a request before the addon stops
  waiting for it: a post to be confirmed, a repair in doubt, and a vendor sale
  or purchase. An answer that comes later than that is not recorded. Five
  seconds is a guess: how long the game takes has not been measured.
- Gold taken from a mail, or a charge paid on one, is recorded however late
  the game answers, also after the mailbox has closed. One left unanswered
  for more than five seconds is forgotten when you next take gold or pay a
  charge on a player's mail, when the game answers a later take, or when the
  game refuses a take. If the game leaves one take unanswered and answers
  another made within five seconds of it, the answer is put down to the
  first.
- A post the game refuses is forgotten when the game says so; the refusal is
  taken to be for the oldest post still waiting. Several takes from mail are
  held in the order asked, and each answer settles the oldest. Taking the same
  mail's gold twice before the game answers is held once.
- A flight with a cost is recorded once you are seen on it, however late.
  Failing that, it is recorded if your gold falls within five seconds of the
  flight map closing.
- `outbid` assumes the returned-bid mail carries no invoice. That has not
  been seen in the game yet.
- Returned auctions are recognised by the mail subject, using the client's own
  text for it, and only on mail that cannot be replied to, so a player's mail
  with such a subject is not taken for one. This assumes auction house mail
  can never be replied to. Only the English client is tested.
- Repairs are recorded from the Repair All button. Repairing one item at a
  time is not recorded.
- A trade with another player is recorded as both sides stood the last time
  either player accepted it. Changing an offer withdraws both acceptances, so
  that should be what changed hands. It has not been seen in the game yet.
- Gold taken from a player's mail with the quick-collect click (the one that
  empties a mail from the inbox list without opening it) is not recorded.
  Journalator's code skips it as well.
- `sendPrice` on a sent mail is the cost of sending as the game reported it.
  Journalator treats that figure as including the gold attached, which would
  make postage `sendPrice - gold`. This has not been checked in the game.
- Vendor sales and purchases are recorded when your bags change after you ask
  for one, while the vendor's window is open. Anything still waiting when the
  window closes is not recorded. Vendor sales and purchases have been
  recorded in the game.
- A purchase is not waited for when your bags have no room for it or you
  cannot pay its item or currency cost, because the game turns those down.
  `paidWith` is the item and currency cost of one purchase, whatever the
  quantity bought.
- A vendor sale is recorded when the item leaves your bags after you ask to
  sell it. The addon does not check that your gold went up. Journalator's code
  keeps waiting for the whole visit; this stops after five seconds, so that
  using the item later is not recorded as a sale.
- A refund is recorded as `vendorRefund` with the gold, items and currencies
  the vendor gave back. Journalator records it as a sale. Not seen in the game
  yet.
- A lesson is recorded while the trainer's window is open. One still waiting
  when the window closes is not recorded. Lessons have been recorded in the
  game.
- A quest is recorded two seconds after the hand-in so that rewards the game
  reports separately are included. A quest that gave nothing and cost nothing
  is not recorded. A reward the game reports after its quest was recorded is
  dropped, and is not put down to a later hand-in of the same quest.
- A quest's reputation is read from the game's reputation messages and put
  down to the quest handed in most recently. For two quests handed in within
  two seconds of each other it can land on the wrong one. Journalator's code
  works the same way. Only the English client is tested, and none of this has
  been seen in the game yet.
- Loot is recorded for each slot of the loot window you empty. A slot only
  partly taken when the window closes is not recorded. What leaves a slot
  before it empties is counted, also when the game reports the window's
  contents again while it is open.
- A looted object (a herb, a chest) is named after whatever you last cast a
  spell at, as in Journalator, so the name can be wrong. A creature's name is
  asked of the game and is empty when the game does not give one.
- A container that opens with no loot window is recorded from the game's loot
  notices, using the source number Journalator found for containers. That
  number has not been checked on Forever.
- Loot from creatures and from objects such as ore deposits has been recorded
  in the game. Loot from a container has not been seen there yet.
- A WoW Token is recorded at the price the game guaranteed when it asked you
  to confirm the purchase. If it did not ask, or gave a price of nothing, the
  market price at the moment the purchase succeeded is used. When the game has
  not loaded the token's item, the entry is named "WoW Token" and has no
  link. Not seen in the game yet.
- If one recorder fails, the error goes to the game's error display and the
  other recorders carry on.

## Using it

Start the game (restart it if it was already open).

- `/ahr` opens the window. `/ahr` again, the Escape key or the close button
  closes it. The addon is also in the game's list of addons by the minimap.
- A button on the minimap opens the window too. Drag it round the minimap to
  move it. Where it sits is kept in `AuctionReceiptsDB.minimap`.
- At the auction house the record is in a tab named Receipts, beside the
  game's own tabs and Auctionator's. While the auction house is open,
  `/ahr` and the minimap button pick that tab and do not open the window.
- `/ahr 25` lists the last 25 entries in chat instead. The number is a whole
  number from 1 to 200. A larger one is cut to 200 and chat says so. Anything
  else after `/ahr` opens the window.
- `/ahr delete` deletes the entries the window is showing, after asking. With
  the window closed it opens the window and asks nothing, so you can see and
  narrow down what would go before typing it again.

First check in the game: sell one item to a vendor, post one cheap item at the
auction house, buy one cheap item there and collect it from the mailbox, then
type `/ahr`. All three should be listed. If the game shows a Lua error, its
first lines say which file and line failed.

The window shows the record as lines of text:

- Four menus along the top pick what is shown: the view, how far back to
  look, one character, and one category. The views are the entries
  themselves, totals by category, character, day, month or item, what each
  item did at the auction house, and two charts of profit and loss over
  time. It opens on the entries of the last 30 days.
- The search box keeps the entries whose description contains what you type.
- The line below sums up the entries picked: gold gained, gold spent, and the
  profit or loss between them.

Profit and loss:

- Overall: the summary line, for whatever the menus and search box pick.
- For each item: the view "Totals by item". It lists every item bought, sold
  or posted at the auction house, a vendor or as a WoW Token, with the
  biggest profit first and the biggest loss last. Entries that name no item
  (repairs, flights, quests, loot, mail, trades) are left out of the list and
  still count in the summary line.
- Over time, drawn: the view "Profit and loss chart" has a bar for each
  stretch of time, green and upward for a profit, red and downward for a
  loss. "Running profit chart" draws the profit added up from the first bar,
  so it shows where you stand over the whole stretch. A bar is five minutes,
  an hour, a day or a month, whichever is shortest without needing more than
  62 bars, and a stretch with no entries keeps its empty place. The chart
  covers the period picked, or from the earliest entry for "All time".
  Pointing at a bar shows its gold gained and spent, its profit or loss, the
  profit added up so far, and how many entries it holds. Entries with no
  time are left out and counted in the words above the bars.
- For each period: the views "Totals by day" and "Totals by month", newest
  first. The period menu limits any view to the last hour, day, week, 30 days
  or year.
- An item's profit is gold in less gold out for entries naming it. Nothing
  is valued, so an item bought and not yet sold shows as a loss of what it
  cost, and one looted and then sold shows as all profit. Items are told
  apart by name.
- Export CSV shows the entries picked as CSV text, selected and ready to copy
  into a spreadsheet. Gold is in copper. A text cell that begins with `=`,
  `+`, `-` or `@` has an apostrophe put in front of it, so that a spreadsheet
  does not read it as a formula.
- Delete shown does what `/ahr delete` does. It deletes the entries picked by
  the four menus and the search box, whichever view is on show, so on a
  totals view it deletes the entries those totals add up. The question says
  how many entries and what the window is limited to. The window is brought
  up to date first, so the entries counted are the ones those limits pick at
  that moment. With everything set to
  "All" and no search, that is the whole record. It cannot be undone.
- Options has a tick box for each group of entries (untick one to stop
  recording it) and for each line the addon can add to item tooltips.

Item tooltips show the last price one of the item sold for and was bought for
at the auction house, when the record has one. The sale rate and the lowest,
highest and average prices can be switched on in Options. These count the
whole record under the ruleset your character is on, by item name.

Gold is counted the way Journalator's summary counts it:

- Posting an auction spends its deposit. A sale gains the price and the
  returned deposit, less the cut. So an auction that does not sell costs its
  deposit.
- A returned bid counts as nothing, because the bid was never counted as
  spent.
- A sent mail spends its `sendPrice` (see Limits).
- Items are not given a value. An item bought, looted or traded changes the
  totals only by the gold that moved with it.

## Where the data is

`WTF/Account/<account>/SavedVariables/AuctionReceipts.lua` under the
`_forever_` folder, shared by every character on the account. The game writes
the file when you log out or type `/reload`. `AuctionReceiptsDB` holds:

- `months`: the entries of each month as one piece of packed text, under the
  month's name, such as `2025-01`. Entries with no time are under `undated`.
  The text is the list of entries written as CBOR, compressed with Deflate,
  then written as base64, using the game's `C_EncodingUtil` functions. It is
  not readable by eye.
- `records`: a plain list, oldest first, of the entries recorded since the
  game last loaded the addon. At the next load they are added to the text of
  their months and leave this list. A file saved by version 0.3.1 or earlier
  has every entry here, and they are packed the same way at the first load.
- `options`: the choices made in Options, by name. A choice that was never
  changed is absent.
- `setAside`: anything found where one of the above should have been, and
  anything in the plain list that is not an entry or sits under a key that is
  not a place in a list.
- `minimap`: where the minimap button sits, kept by the LibDBIcon library.

A decoder for other tools is three steps: base64, raw Deflate, CBOR. Checked
by decoding a month the game had saved.

## How long entries are kept

For good. No entry has an age limit and nothing trims the record. The
window opens on the last 30 days, which limits what is shown and not what is
kept: pick "All time" to see the rest.

## Keeping the record

An entry leaves the record only when you delete it, with `/ahr delete` or the
Delete shown button, after answering the question. Nothing else in the addon
removes or changes an entry.

- Packing never gives up an entry. A month's text is replaced only by text
  that has been read back and compared with the entries it was made from. If
  that fails, the entries stay in the plain list and the game's error
  display says how many.
- A month's text that cannot be read, or that unpacks to anything other than
  a plain list of entries, is left exactly as it is and reported.
  Its entries are not shown and cannot be deleted. New entries for that
  month are kept beside it, as `2025-01.2`.
- A delete either removes every entry asked for or none. If a month cannot
  be rewritten without them, nothing changes and chat says which month.
- Without the game's packing functions the record stays a plain list, as in
  version 0.3.1.
- An entry of a kind this version does not know is kept as it is. It is
  listed as "an entry this version cannot read", counted under the category
  `Other`, and counted as moving no gold. `Other` is not in the category
  menu, so these show under "All categories".
- An entry of a known kind that is missing a field is kept as it is too. It
  is listed with the gap filled by words such as "an unknown amount", or as
  one that cannot be read when no words can be made for it, and the missing
  gold counts as none.
- If the saved table, its list of entries or its options are not a table when
  the addon loads, what was there is moved to `AuctionReceiptsDB.setAside` and
  a new one is started. A plain list that comes back with a gap in it is
  mended when the addon loads: every entry in it is kept, in order, and
  anything in it that is not an entry, or sits under a key that is not a
  place in a list, is moved to `setAside`. Parts of the
  saved table this version does not use are left alone.
- An entry with no time is listed as the oldest. The last price on an item's
  tooltip is the one with the latest time.
- Unticking a group in Options stops new entries of that group. Entries
  already recorded stay.

What the addon cannot control:

- The game writes the file only "when you log out, disconnect, quit the game,
  or reload your user interface"
  (<https://warcraft.wiki.gg/wiki/Saving_variables_between_game_sessions>).
  An addon cannot write it sooner, so a crash of the game loses that
  session's entries. Type `/reload` after something you want kept.
- The game appears to keep a `.bak` beside each saved file, holding the
  version before the last write. One older copy is not a backup.
- A saved file can grow too big to load. Stock Lua 5.1 refuses one file
  holding more than about 262,000 different numbers and strings ("constant
  table overflow"). Measured in the test container: a saved
  file of 262,000 entries with one new value each loads, and one of 262,138
  does not. Every entry adds at least one, its time, and most add several,
  so the limit would be reached well before 262,000 entries. This has not
  been measured in the game, but Journalator's source says its first format
  "was vulnerable to the SavedVariables constant limit if there was too much
  data" (`Journalator/Source/Archiving/Convert2021TablesToStores.lua`). A
  file past the limit would not load, the addon would start an empty record,
  and the next logout would write that over the file. Journalator now splits
  its record into a store for each month and compresses them, and since
  version 0.4.0 so does this addon. A month is one value however many
  entries it holds. Measured in the test container: stock Lua
  5.1 loads a file of 24 months of 8 MB each with 20,000 entries waiting
  (189 MB) in 0.34 s. What is left is the plain list of one session: the
  limit would need one session to record tens of thousands of entries, or
  packing to fail in the game at every load. How long the game takes to
  unpack a large record at load has not been measured.
- The game copies the file nowhere else. `tools/Backup-AuctionReceipts.ps1`
  copies every account's `AuctionReceipts.lua`, and its `.bak` when there is
  one, into a new folder named for the date and time in UTC, and keeps no new
  folder when nothing has changed since the last finished backup:

  ```powershell
  .\tools\Backup-AuctionReceipts.ps1 -GameFolder "<game folder>"
  ```

  Backups go to `AuctionReceipts backups` in your Documents folder unless
  `-To` names another place. It runs only when you run it.

  - Close the game first. A file another program has open for writing, or one
    that changes while it is being copied, stops the run with an error, and no
    backup is kept from that run. The same goes for an account folder that
    cannot be listed. Finding no saved record at all ends with exit code 1.
  - The last step of a backup writes a marker file,
    `AuctionReceipts-backup-complete.txt`, into its folder.
  - If the newest backup cannot be read, the script warns, makes a new one and
    removes nothing in that run.
  - `-Keep 60` removes the oldest backups beyond the newest 60. It counts and
    removes only folders that hold the marker, so folders made by the script
    before it wrote one, and anything else in that place, are left alone. An
    old backup that holds a file none of the kept backups holds is left in
    place, and a line says how many were. It removes nothing in a run that
    ended with an error before that point, or that warned that a file is gone
    from the game folder, that a backup could not be read or listed, or that
    the newest backup is named for a later time than now. A folder whose
    removal was stopped part way has lost its marker and stays.
  - To restore, close the game and copy a backed-up `AuctionReceipts.lua`
    from the folder of the account it belongs to over the one in that
    account's `SavedVariables`.

Every entry has:

| Field | Meaning |
|---|---|
| `kind` | One of the kinds above |
| `time` | Unix time the entry was recorded |
| `char` | Character name |
| `surname` | The character's surname. On Forever the game gives one where other clients give a realm. Absent on entries recorded before version 0.8.0, and where the game gives none |
| `realm` | What the game reports as the realm name. It can be empty on Forever |
| `ruleset` | `PvE`, `PvP`, `RP`, `RPPvP` or `HC`. Auctionator and Journalator use this to tell Forever markets apart |
| `faction` | `Alliance` or `Horde` |

And, depending on the kind (all money is in copper):

| Field | Kinds | Meaning |
|---|---|---|
| `item` | the auction and vendor kinds, `training`, `tokenBuy` | Item or lesson name |
| `link` | `buy`, `post`, `expired`, `cancelled`, the vendor kinds, `tokenBuy` | Item link, when the addon saw the item |
| `count` | the auction and vendor kinds, `tokenBuy` | Quantity |
| `price` | `buy`, `sell`, the vendor kinds, `tokenBuy` | Total paid or received. Empty on a vendor sale when the game had not loaded the item's price |
| `paidWith` | `vendorBuy` | What the purchase cost besides gold: a list of `{ link, currency, count }` |
| `returned` | `vendorRefund` | What the refund gave back besides gold: a list of `{ link, currency, count }` |
| `other` | `buy`, `sell`, `trade`, the three mail kinds | The other player. Empty on an invoice when several players were involved |
| `deposit` | `sell`, `post` | Deposit returned with a sale, or paid for a post |
| `cut` | `sell` | Auction house cut taken from the sale |
| `unitPrice` | `post` | Buyout price for one item |
| `unitBid` | `post` | Starting bid for one item, when one was set |
| `refund` | `outbid` | Gold returned |
| `from`, `to` | `flight` | Where the flight started and ended. `from` is empty when the game did not mark a starting point |
| `cost` | `flight`, `repair`, `codPaid`, `training`, `quest` | Gold spent. On a quest, gold the hand-in took |
| `rank` | `training` | The text the trainer's window shows after the lesson's name, such as a spell's rank. Empty when there is none |
| `skill` | `training` | The group the trainer lists the lesson under |
| `trainer` | `training` | The trainer's name |
| `goldGiven`, `goldReceived` | `trade` | Gold each way |
| `itemsGiven`, `itemsReceived` | `trade` | Lists of `{ link, count }` each way |
| `gold` | `mailSent`, `mailCollected`, `quest`, `loot` | Gold attached to the mail, given by the quest, or looted |
| `cod` | `mailSent` | Charge the recipient must pay to take the items |
| `sendPrice` | `mailSent` | Cost of sending, as the game reported it (see Limits) |
| `items` | `mailSent`, `quest`, `loot` | List of `{ link, count }` attached to the mail, given by the quest, or looted |
| `quest`, `questID` | `quest` | The quest's name and number. The name is empty when the game had not loaded it |
| `xp` | `quest` | Experience given |
| `currencies` | `quest`, `loot` | List of `{ currencyID, count }` given or looted |
| `reputation` | `quest` | List of `{ faction, amount }`. A loss is a negative amount |
| `source` | `loot` | Name of the creature or object looted. Empty when it is not known, and for a container |
| `sourceType` | `loot` | `npc`, `object` or `item`. Empty when the game hides the source |
| `sourceID` | `loot` | The game's number for that kind of creature or object |
| `sourceLink` | `loot` | Item link of a looted container |

Version 0.1.0 stored its list as `AuctionReceiptsDB.trades` and put the realm
inside `char`. Lists in that format are not converted. A `trades` list found
in a saved file is left where it is.

The window's character menu and its totals by character name a character as
its name and surname, with `-realm` added when the entry has a realm, so two
characters with one first name are kept apart. An entry recorded before
surnames were kept is taken to be the one character the record knows by that
first name. If the record knows two, such an entry is listed under the first
name alone. The CSV's `character` column is `char`.

## Installing and updating

Download the zip from this repository's releases page, unzip it, and put the
`AuctionReceipts` folder in `<game folder>/_forever_/Interface/AddOns/`. Then
restart the game.

From a clone of this repository, copy the folder, and repeat that after
changing the source. On Linux or macOS:

```bash
rsync -a --delete AuctionReceipts/ "<game folder>/_forever_/Interface/AddOns/AuctionReceipts/"
```

On Windows, from PowerShell, with the game's own folder in place of
`<game folder>`. `/MIR` removes files from the copy that the source no longer
has, as `--delete` does above:

```powershell
robocopy AuctionReceipts "<game folder>\_forever_\Interface\AddOns\AuctionReceipts" /MIR
```

Neither command touches the saved record, which is under `WTF`.

## Tests

```bash
docker build -t auction-receipts-tests tests
docker run --rm -v "$PWD":/src:ro auction-receipts-tests
```

This runs luacheck 1.2.0 and `tests/run.lua` on Lua 5.1, the version the game
uses, against a stand-in for the game's mail, item, auction, flight, repair,
trade, vendor, trainer, quest, loot, token, frame, menu and tooltip
functions. 541 checks. The checks on the charts cover which
bars are drawn, their colours and their heights against each other, not how
the chart looks. The stand-ins for the tab and minimap
libraries only keep what the addon hands them, so the checks do not cover the
libraries or how the tab and button look. The stand-in for the game's packing
functions writes Lua text and hex, not CBOR, Deflate and base64, so the
checks cover what the addon does with those functions and not what the game's
own versions produce. For mail, the stand-in follows the
order of events Journalator relies on (contents taken, mail closes, inbox
updates). Purchases, sales and expired auctions have been recorded from mail
in the game, each purchase with its item link, which fits that order. The
checks cover
what the window is told to show, not how it looks.

## Compared with Journalator

From reading Journalator's code at commit `88b6c52`. Neither list has been
checked by running the two side by side.

This addon does these and Journalator does not:

- It needs no other addon. Journalator's window, options and tooltip lines
  need Auctionator.
- It records a vendor refund as a refund, where Journalator records a sale.
- It records an auction when the game confirms it was created. Journalator
  records it when the post is asked for.
- It can delete entries from inside the game.

Journalator does these and this addon does not:

- Tables with columns that can be sorted, and lists of the items gained from
  quests and from loot.
- A setting that leaves gold moved between your own characters out of the
  totals.
- Translations. This addon is in English only.
- Years of use by many players.

## Libraries

Five libraries are in `AuctionReceipts/Libs`, unchanged apart from line
endings. The game keeps one copy of each however many addons carry it, the
newest.

| File | Version | For | Where it is kept | Licence |
|---|---|---|---|---|
| `LibStub.lua` | 2 | Lets addons share libraries | [Ace3](https://github.com/WoWUIDev/Ace3) carries it | Public domain, stated in the file |
| `CallbackHandler-1.0.lua` | 8 | Needed by LibDataBroker | [Ace3](https://github.com/WoWUIDev/Ace3) | None stated in the file. The licence of the repository it is kept in is in `CallbackHandler-1.0-LICENSE.txt` |
| `LibDataBroker-1.1.lua` | 4 | Describes the minimap button | <https://github.com/tekkub/libdatabroker-1-1> | None stated in the file or its repository |
| `LibDBIcon-1.0.lua` | 57 | Draws the minimap button | <https://www.wowace.com/projects/libdbicon-1-0> | In `LibDBIcon-1.0-LICENSE.txt` |
| `LibAHTab.lua` | 5 | Adds the auction house tab | <https://github.com/Auctionator/LibAHTab>, the same as its commit `2ddbec5` | MIT, in `LibAHTab-LICENSE.txt` |

The copies here were taken from other addons that embed them. Only LibAHTab
has been compared with where it is kept.

LibDataBroker states no licence, in its file or in its repository. Other
addons ship it embedded in the same way.

Three of Journalator's recorders are left out on purpose:

- Crafting orders. The game's own profession window for this client has no
  orders tab (`Blizzard_Professions/Camelot/Blizzard_ProfessionsFrame.xml`
  does not mention orders), so there looked to be nothing to record. If
  Forever does offer crafting orders, this needs adding.
- The Trading Post and mission tables. This client does not load those parts
  of the game: `Blizzard_PerksProgram` and `Blizzard_GarrisonUI` both carry
  `ExcludeLoadGameType: camelot`.

## Sources

- Blizzard's interface source for this build:
  <https://github.com/Gethe/wow-ui-source/tree/forever> at commit `d9c22e3`
  ("1.60.1 (71139)"). `Blizzard_MailFrame/MailFrame.lua` shows the invoice
  fields, and `Blizzard_AuctionHouseUI/Shared/` shows how a post is made and
  confirmed. `Blizzard_APIDocumentationGenerated/EncodingUtilDocumentation.lua`
  lists the packing functions, and `Blizzard_StaticPopup/StaticPopup.lua` has
  the question asked before a delete.
- <https://github.com/Ketho/BlizzardInterfaceResources/tree/forever> at commit
  `e230342` ("1.60.1 (70938)"). Every game function and event this addon uses
  is in its lists for Forever, and the mail subject formats come from its
  `GlobalStrings`.
- Journalator (MIT): <https://github.com/TheMouseNest/Journalator> at commit
  `88b6c52`. Its `Journalator/Source/Monitor/AuctionMail.lua` records mail at
  the same event, and its ruleset names are the ones stored here.
- <https://warcraft.wiki.gg/wiki/API_GetInboxInvoiceInfo>

## Licence

AuctionReceipts is under the MIT licence, in `LICENSE`. The libraries in
`AuctionReceipts/Libs` keep their own terms, listed under Libraries.

## Support

If this project is useful to you, consider supporting it:

- ☕ [Buy Me a Coffee](https://buymeacoffee.com/joshmein)
- ₿ BTC: `bc1qt4r02qp2w3gt8qfdepg89cmtfaaf6at33qd44r`
- Ξ ETH: `0xdBE0d9a2737cBB627F55c33Ac06AD66743731E15`
- ✕ XRP: `rPgJhTe2prZnrMFoUZ3pJj9MMKLmyDUy65`
