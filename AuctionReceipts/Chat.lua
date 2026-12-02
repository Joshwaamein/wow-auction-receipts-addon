-- The /ahr command opens the window. With a whole number from 1 to 200, as
-- in /ahr 25, it lists that many of the latest entries in chat instead. This
-- file also holds the words that describe an entry.

local _, ns = ...

-- The game's mail window shows an invoice without a count as one item.
local function Lot(record)
  return ("%dx %s"):format(record.count or 1, record.link or record.item or "unknown item")
end

-- One side of a player trade: its items, then its gold.
local function Offer(items, gold)
  local parts = {}
  for _, lot in ipairs(items) do
    table.insert(parts, Lot(lot))
  end
  table.insert(parts, ns.FormatMoney(gold))
  return table.concat(parts, ", ")
end

local DESCRIBE = {
  buy = function(record)
    return ("bought %s for %s"):format(Lot(record), ns.FormatMoney(record.price))
  end,
  sell = function(record)
    return ("sold %s for %s"):format(Lot(record), ns.FormatMoney(record.price))
  end,
  post = function(record)
    return ("posted %s at %s each"):format(Lot(record), ns.FormatMoney(record.unitPrice or record.unitBid))
  end,
  expired = function(record)
    return ("%s expired unsold"):format(Lot(record))
  end,
  cancelled = function(record)
    return ("%s cancelled"):format(Lot(record))
  end,
  outbid = function(record)
    return ("outbid on %s, %s returned"):format(Lot(record), ns.FormatMoney(record.refund))
  end,
  flight = function(record)
    local from = record.from or "an unknown place"
    return ("flew from %s to %s for %s"):format(from, record.to, ns.FormatMoney(record.cost))
  end,
  repair = function(record)
    return ("repaired gear for %s"):format(ns.FormatMoney(record.cost))
  end,
  trade = function(record)
    return ("traded with %s: gave %s; received %s"):format(record.other or "an unknown player",
      Offer(record.itemsGiven, record.goldGiven), Offer(record.itemsReceived, record.goldReceived))
  end,
  mailSent = function(record)
    return ("mailed %s: %s"):format(record.other, Offer(record.items, record.gold))
  end,
  mailCollected = function(record)
    return ("collected %s from %s's mail"):format(ns.FormatMoney(record.gold), record.other or "an unknown player")
  end,
  codPaid = function(record)
    return ("paid %s the %s charge on a mail"):format(record.other or "an unknown player",
      ns.FormatMoney(record.cost))
  end,
  vendorSell = function(record)
    return ("sold %s to a vendor for %s"):format(Lot(record), ns.FormatMoney(record.price))
  end,
  vendorBuy = function(record)
    local price = ns.FormatMoney(record.price) .. (record.paidWith and " and other costs" or "")
    return ("bought %s from a vendor for %s"):format(Lot(record), price)
  end,
  vendorBuyback = function(record)
    return ("bought back %s from a vendor for %s"):format(Lot(record), ns.FormatMoney(record.price))
  end,
  vendorRefund = function(record)
    local refund = ns.FormatMoney(record.price) .. (record.returned and " and its other costs" or "")
    return ("refunded %s at a vendor for %s"):format(Lot(record), refund)
  end,
  training = function(record)
    local lesson = record.rank and ("%s (%s)"):format(record.item, record.rank) or record.item
    return ("learned %s from %s for %s"):format(lesson, record.trainer or "a trainer", ns.FormatMoney(record.cost))
  end,
  quest = function(record)
    local name = record.quest or ("quest " .. record.questID)
    if record.cost then
      return ("handed in %s, paying %s"):format(name, ns.FormatMoney(record.cost))
    end
    return ("handed in %s for %s"):format(name, Offer(record.items, record.gold or 0))
  end,
  loot = function(record)
    local from = record.source or record.sourceLink or "an unknown source"
    return ("looted %s from %s"):format(Offer(record.items, record.gold), from)
  end,
  tokenBuy = function(record)
    return ("bought %s for %s"):format(Lot(record), ns.FormatMoney(record.price))
  end,
}

-- What an entry records, in words. An entry this version cannot put into
-- words, because its kind is not known here or it lacks what its kind should
-- have, is still in the record, so it is shown as one that cannot be read.
function ns.Describe(record)
  local describe = DESCRIBE[record.kind]
  if describe then
    local ok, text = pcall(describe, record)
    if ok then
      return text
    end
  end
  return ("an entry this version cannot read (kind: %s)"):format(tostring(record.kind))
end

-- One line for an entry: when it was recorded, the character, and the words.
function ns.Line(record, separator)
  return table.concat({ ns.When(record, "%Y-%m-%d %H:%M"), tostring(record.char or "unknown character"),
    ns.Describe(record) }, separator)
end

-- The most entries /ahr with a number lists. Each is a line of chat, and a
-- number such as a thousand million would print the whole record there.
local MOST_LISTED = 200

-- The number of entries asked for: a whole number from 1 up, written in
-- digits alone. Nil for anything else, with the digits as they were typed.
local function Asked(message)
  local digits = message:match("^%s*(%d+)%s*$")
  local asked = digits and tonumber(digits)
  if asked and asked >= 1 then
    return asked, digits
  end
end

SLASH_AUCTIONRECEIPTS1 = "/ahr"
SlashCmdList.AUCTIONRECEIPTS = function(message)
  -- /ahr delete asks before deleting the entries the window is showing.
  if message:lower():match("^%s*delete%s*$") then
    ns.AskDelete()
    return
  end
  local shown, digits = Asked(message)
  if not shown then
    ns.ToggleWindow()
    return
  end
  if shown > MOST_LISTED then
    -- The number is shown as it was typed. It may be too big to print as one.
    print(("AuctionReceipts: %s is more than chat can list at once, so only the last %d entries are listed.")
      :format(digits, MOST_LISTED))
    shown = MOST_LISTED
  end
  local records = ns.Records()
  print(("AuctionReceipts: %d entries recorded"):format(#records))
  for index = math.max(1, #records - shown + 1), #records do
    print(ns.Line(records[index], " "))
  end
end
