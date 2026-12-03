-- Adds the record up: the gold each entry brought in or took out, totals by
-- group, what each item did at the auction house, and a CSV of the entries.

local _, ns = ...

-- The groups entries are counted under, in the order they are listed.
ns.CATEGORIES = {
  "Auction house", "WoW Tokens", "Vendors", "Flights", "Repairs", "Training", "Quests", "Loot", "Mail", "Trades",
}

ns.CATEGORY = {
  buy = "Auction house", sell = "Auction house", post = "Auction house",
  expired = "Auction house", cancelled = "Auction house", outbid = "Auction house",
  tokenBuy = "WoW Tokens",
  vendorSell = "Vendors", vendorBuy = "Vendors", vendorBuyback = "Vendors", vendorRefund = "Vendors",
  flight = "Flights", repair = "Repairs", training = "Training", quest = "Quests", loot = "Loot",
  mailSent = "Mail", mailCollected = "Mail", codPaid = "Mail",
  trade = "Trades",
}

-- The group an entry is counted under. An entry of a kind this version does
-- not know stays in the record and is counted under a group of its own.
ns.UNKNOWN_CATEGORY = "Other"

function ns.CategoryOf(record)
  return ns.CATEGORY[record.kind] or ns.UNKNOWN_CATEGORY
end

-- The surnames the record holds for each first name, and how much of the
-- record they were read from. ns.Records puts new entries on the end of the
-- list it gave before, so only those are read. A new list is read whole.
local surnames, surnamesFrom, surnamesCount

local function Surnames()
  local records = ns.Records()
  if surnamesFrom ~= records then
    surnames, surnamesFrom, surnamesCount = {}, records, 0
  end
  for index = surnamesCount + 1, #records do
    local record = records[index]
    if type(record.char) == "string" and type(record.surname) == "string" then
      local known = surnames[record.char] or { seen = {}, count = 0 }
      surnames[record.char] = known
      if not known.seen[record.surname] then
        known.seen[record.surname], known.count, known.only = true, known.count + 1, record.surname
      end
    end
  end
  surnamesCount = #records
  return surnames
end

-- The character an entry belongs to: its name, its surname, and its realm
-- when the entry has one, so that two characters with one name are kept
-- apart. An entry recorded before surnames were kept has none. It is taken
-- to be the one character the record knows by that first name, and is named
-- by the first name alone when the record knows two.
function ns.Character(record)
  if type(record.char) ~= "string" then
    return "Unknown character"
  end
  local name, surname = record.char, record.surname
  if type(surname) ~= "string" then
    local known = Surnames()[name]
    surname = known and known.count == 1 and known.only or nil
  end
  if surname then
    name = name .. " " .. surname
  end
  -- The game can give an empty realm name, as it does on Forever.
  local realm = record.realm
  return type(realm) == "string" and realm ~= "" and name .. "-" .. realm or name
end

-- The name given to the group of entries with no time.
local NO_TIME = "unknown time"

-- When an entry was recorded, in the format given.
function ns.When(record, format)
  return type(record.time) == "number" and date(format, record.time) or NO_TIME
end

local function Gained(field)
  return function(record) return record[field] or 0, 0 end
end

local function Spent(field)
  return function(record) return 0, record[field] or 0 end
end

-- The gold an entry brought in and the gold it took out, counted the way
-- Journalator's summary counts them. A deposit is spent when an auction is
-- posted and comes back with the sale, so an unsold auction costs its
-- deposit. The kinds not listed moved no gold of their own: a returned bid
-- was never counted as spent.
local GOLD = {
  sell = function(record) return (record.price or 0) + (record.deposit or 0) - (record.cut or 0), 0 end,
  buy = Spent("price"), tokenBuy = Spent("price"), vendorBuy = Spent("price"), vendorBuyback = Spent("price"),
  post = Spent("deposit"),
  flight = Spent("cost"), repair = Spent("cost"), training = Spent("cost"), codPaid = Spent("cost"),
  vendorSell = Gained("price"), vendorRefund = Gained("price"), loot = Gained("gold"), mailCollected = Gained("gold"),
  quest = function(record) return record.gold or 0, record.cost or 0 end,
  trade = function(record) return record.goldReceived, record.goldGiven end,
  mailSent = function(record)
    -- A sending price below the gold sent cannot have included that gold.
    local price, gold = record.sendPrice or 0, record.gold or 0
    return 0, price < gold and price + gold or price
  end,
}

-- An entry whose gold cannot be worked out, because its kind is not known
-- here or it lacks what its kind should have, counts as none either way. It
-- is still an entry: this runs over a record that may hold rows written by
-- another version, and one such row must not stop the rest being shown.
function ns.Gold(record)
  local count = GOLD[record.kind]
  if not count then
    return 0, 0
  end
  local ok, gained, spent = pcall(count, record)
  if not ok then
    return 0, 0
  end
  return tonumber(gained) or 0, tonumber(spent) or 0
end

-- Text without the game's colour, link and picture codes, so that
-- [Copper Ore] is left.
function ns.Plain(text)
  return (text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|cn[^:|]*:", ""):gsub("|H.-|h", ""):gsub("|A.-|a", "")
    :gsub("|T.-|t", ""):gsub("|[hr]", ""))
end

-- The words describing each entry, in lower case and without the game's
-- codes, kept so that each keystroke in the search box does not work them
-- out again. An entry is not changed once recorded. The table holds on to no
-- entry by itself, so it cannot keep one alive or alter the record.
local searchable = setmetatable({}, { __mode = "k" })

local function Words(record)
  local words = searchable[record]
  if not words then
    words = ns.Plain(ns.Describe(record)):lower()
    searchable[record] = words
  end
  return words
end

-- Whether an entry passes a filter of { since, char, category, text }. Each
-- part is optional, and text is looked for in the words describing the entry.
local function Matches(record, filter)
  -- An entry with no time is only shown when no period is asked for.
  if filter.since and (tonumber(record.time) or 0) < filter.since then
    return false
  elseif filter.char and ns.Character(record) ~= filter.char then
    return false
  elseif filter.category and ns.CategoryOf(record) ~= filter.category then
    return false
  elseif filter.text and filter.text ~= "" then
    return Words(record):find(filter.text:lower(), 1, true) ~= nil
  end
  return true
end

-- The entries that pass the filter, oldest first.
function ns.Select(records, filter)
  local entries = {}
  for _, record in ipairs(records) do
    if Matches(record, filter) then
      table.insert(entries, record)
    end
  end
  return entries
end

-- The ways the totals can be grouped, each with what an entry is filed under.
-- The groups whose entries name something bought or sold. A lesson from a
-- trainer has a name too, and is not one.
local TRADED = { ["Auction house"] = true, Vendors = true, ["WoW Tokens"] = true }

-- The item an entry bought, sold or posted. Nil for any other entry.
local function ItemOf(record)
  if TRADED[ns.CATEGORY[record.kind]] and type(record.item) == "string" then
    return record.item
  end
end

ns.GROUPS = {
  { name = "Category", key = ns.CategoryOf },
  { name = "Character", key = ns.Character },
  { name = "Day", newestFirst = true, key = function(record) return ns.When(record, "%Y-%m-%d") end },
  { name = "Month", newestFirst = true, key = function(record) return ns.When(record, "%Y-%m") end },
  -- Listed with the biggest profit first and the biggest loss last.
  { name = "Item", byProfit = true, key = ItemOf },
}

local function Add(total, gained, spent)
  total.gained, total.spent, total.count = total.gained + gained, total.spent + spent, total.count + 1
end

-- The gold gained and spent over entries: in all, and for each group.
function ns.Totals(entries, group)
  local all, byName, groups = { gained = 0, spent = 0, count = 0 }, {}, {}
  for _, record in ipairs(entries) do
    local gained, spent = ns.Gold(record)
    local name = group.key(record)
    Add(all, gained, spent)
    -- An entry the group has no place for counts in the total alone.
    if name ~= nil then
      if not byName[name] then
        byName[name] = { name = name, gained = 0, spent = 0, count = 0 }
        table.insert(groups, byName[name])
      end
      Add(byName[name], gained, spent)
    end
  end
  table.sort(groups, function(a, b)
    local profitA, profitB = a.gained - a.spent, b.gained - b.spent
    if group.byProfit and profitA ~= profitB then
      return profitA > profitB
    elseif group.newestFirst then
      -- The entries with no time are no newer than any date. Their group's
      -- name would sort above every date, so it is put last by hand.
      if a.name == NO_TIME or b.name == NO_TIME then
        return b.name == NO_TIME and a.name ~= NO_TIME
      end
      return a.name > b.name
    end
    return a.name < b.name
  end)
  return all, groups
end

local function AddPrice(side, record)
  local count = tonumber(record.count) or 1
  -- A count below 1, or one that is not a number at all, would make the
  -- price for one infinite or not a number. Such an entry counts as one item.
  if count ~= count or count < 1 then
    count = 1
  end
  local each = record.price / count
  side.count, side.total = side.count + count, side.total + record.price
  -- The latest is the entry with the latest time, wherever it is listed. An
  -- entry with no time counts as older than any that has one. Of two as old
  -- as each other, the one listed later is the latest.
  local at = type(record.time) == "number" and record.time or -math.huge
  if not side.lastAt or at >= side.lastAt then
    side.last, side.lastAt = each, at
  end
  side.min, side.max = math.min(side.min or each, each), math.max(side.max or each, each)
end

-- Adds one entry to the tally in items. With a ruleset given, an entry made
-- under another is left out.
local function AddToTally(items, record, ruleset)
  local kind = record.kind
  local counts = kind == "buy" or kind == "sell" or kind == "expired" or kind == "cancelled"
  -- A sale or purchase with no price, or an entry with no item name, has
  -- nothing to add here.
  local priced = (kind ~= "buy" and kind ~= "sell") or type(record.price) == "number"
  local named = type(record.item) == "string"
  if not (counts and priced and named and (not ruleset or record.ruleset == ruleset)) then
    return
  end
  local stats = items[record.item]
    or { sold = { count = 0, total = 0 }, bought = { count = 0, total = 0 }, failed = 0 }
  items[record.item] = stats
  if kind == "sell" then
    AddPrice(stats.sold, record)
  elseif kind == "buy" then
    AddPrice(stats.bought, record)
  else
    stats.failed = stats.failed + (tonumber(record.count) or 1)
  end
end

-- What each item in entries did at the auction house, by item name: how many
-- sold, were bought and came back unsold, and the prices for one. Counted
-- the way Journalator's statistics are. With a ruleset given, only entries
-- made under it are counted.
function ns.Tally(entries, ruleset)
  local items = {}
  for _, record in ipairs(entries) do
    AddToTally(items, record, ruleset)
  end
  return items
end

local tallied, talliedFrom, talliedCount

-- The tally of the whole record under this character's ruleset, which item
-- tooltips read. ns.Records puts new entries on the end of the list it gave
-- before, so only those are added to the tally already made. It is worked
-- out afresh only when ns.Records gives a new list.
function ns.ItemStats()
  local records = ns.Records()
  if talliedFrom ~= records then
    tallied, talliedFrom, talliedCount = {}, records, 0
  end
  local ruleset = ns.Ruleset()
  for index = talliedCount + 1, #records do
    AddToTally(tallied, records[index], ruleset)
  end
  talliedCount = #records
  return tallied
end

-- The share of an item's auctions that sold, from 0 to 1. Nil when none
-- have finished.
function ns.SaleRate(stats)
  local finished = stats.sold.count + stats.failed
  return finished > 0 and stats.sold.count / finished or nil
end

local COLUMNS = {
  "time", "character", "ruleset", "faction", "category", "kind", "item", "count", "other", "gained", "spent",
  "description",
}

-- The characters a spreadsheet takes as the start of a formula.
local FORMULA_START = "^[=+%-@]"

local function Cell(value)
  if value == nil then
    return ""
  end
  local text = tostring(value)
  -- A number is written as it is. Text that a spreadsheet would work out as
  -- a formula gets an apostrophe in front, which makes it plain text there.
  -- Such text can be a name the player typed, as with a mail's recipient.
  if type(value) ~= "number" and text:find(FORMULA_START) then
    text = "'" .. text
  end
  -- A line break of either kind inside a cell would split its line in two.
  if text:find('[",\r\n]') then
    text = '"' .. text:gsub('"', '""') .. '"'
  end
  return text
end

-- The entries as CSV text, one line each under a line of column names. Gold
-- is in copper.
function ns.Csv(entries)
  local lines = { table.concat(COLUMNS, ",") }
  for _, record in ipairs(entries) do
    local gained, spent = ns.Gold(record)
    local cells = {
      type(record.time) == "number" and date("%Y-%m-%d %H:%M:%S", record.time) or nil, record.char,
      record.ruleset, record.faction, ns.CategoryOf(record), record.kind, record.item, record.count,
      record.other or record.trainer or record.source, gained, spent, ns.Plain(ns.Describe(record)),
    }
    -- A value the entry does not have leaves a gap, so the cells are counted
    -- by the columns.
    for index = 1, #COLUMNS do
      cells[index] = Cell(cells[index])
    end
    table.insert(lines, table.concat(cells, ","))
  end
  return table.concat(lines, "\n")
end
