-- Records what the character loots from creatures, from objects such as
-- herbs and chests, and from containers in the bags. Following Journalator,
-- loot is recorded when the loot window closes, one entry for each thing it
-- came from.

local _, ns = ...

local SOURCE_TYPES = { Creature = "npc", Vehicle = "npc", GameObject = "object", Item = "item" }
-- Where a creature's or an object's unique id holds the number of its kind.
local KIND_ID = "^%a+%-%d+%-%d+%-%d+%-%d+%-(%d+)%-%x+$"

-- What each slot of the loot window has been seen to hold since the window
-- opened, by slot. Nil while the window is closed.
local slots
-- What has been taken since the window opened, in the order it was taken.
local taken = {}
-- What is known of each thing the loot came from, by its unique id.
local described = {}
-- The name of what the character last cast a spell at. Journalator names a
-- looted object this way: opening a chest or picking a herb is a cast, and
-- the game gives the object's name with it.
local lastCastTarget

ns.On("UNIT_SPELLCAST_SENT", function(unit, target)
  -- Journalator skips values the game marks as secret, and so does this.
  if issecretvalue(unit) or issecretvalue(target) or unit ~= "player" then
    return
  end
  lastCastTarget = target ~= "" and target or nil
end)

-- Whether the game hides a value from addons. Adding to such a value or
-- comparing it raises an error, so this is asked first. A client without
-- the game's function for it hides nothing.
local function Hidden(value)
  return issecretvalue ~= nil and issecretvalue(value)
end

-- Whether a value is not there at all. Asked this way because a hidden value
-- cannot be tested or compared.
local function Missing(value)
  return not Hidden(value) and value == nil
end

-- Two amounts added up, where one that is not there counts as nothing. A
-- hidden amount cannot be added to, so it is kept as the game gave it in
-- place of the sum.
local function Sum(a, b)
  if Hidden(a) then
    return a
  elseif Hidden(b) then
    return b
  end
  return (a or 0) + (b or 0)
end

-- How much of a share has left a slot between two looks at it. A hidden
-- amount cannot be compared: one no longer in the slot has left whole, and
-- one still there is taken not to have changed.
local function Fallen(before, now)
  if Missing(before) then
    return 0
  elseif Missing(now) then
    return before
  elseif Hidden(before) or Hidden(now) or now >= before then
    return 0
  end
  return before - now
end

local function Describe(guid)
  local sourceType = SOURCE_TYPES[guid:match("^%a+")]
  local source = { sourceType = sourceType, sourceID = tonumber(guid:match(KIND_ID)) }
  if sourceType == "npc" then
    -- Journalator reads the name from a tooltip. This asks the game for it.
    local name = UnitNameFromGUID(guid)
    source.source = not Hidden(name) and name ~= "" and name or nil
  elseif sourceType == "object" then
    source.source = lastCastTarget
  elseif sourceType == "item" then
    -- Read while the container is still in the bags.
    source.sourceLink = C_Item.GetItemLinkByGUID(guid)
  end
  return source
end

-- GetLootSourceInfo returns a unique id and an amount for each thing a
-- slot's contents came from: the copper for coins, the count for the rest.
-- This gives the amount from each by its unique id, and the ids in the order
-- the game gave them.
local function Shares(slot)
  local amounts, order = {}, {}
  local info = { GetLootSourceInfo(slot) }
  for index = 1, #info, 2 do
    -- Journalator allows for the game hiding what loot came from.
    local guid = Hidden(info[index]) and "hidden" or info[index]
    described[guid] = described[guid] or Describe(guid)
    if Missing(amounts[guid]) then
      table.insert(order, guid)
    end
    amounts[guid] = Sum(amounts[guid], info[index + 1])
  end
  return amounts, order
end

-- What a slot of the loot window holds now. Nothing for an empty slot.
local function Contents(slot)
  local slotType = GetLootSlotType(slot)
  if slotType == Enum.LootSlotType.None then
    return
  end
  local _, _, _, currencyID = GetLootSlotInfo(slot)
  return { slotType = slotType, link = GetLootSlotLink(slot), currencyID = currencyID }
end

-- Whether a slot still holds what was seen in it. An emptied slot does: the
-- game empties it just before saying it was cleared.
local function SameLoot(held, contents)
  return not contents or (contents.slotType == held.slotType and contents.link == held.link
    and contents.currencyID == held.currencyID)
end

-- Starts a slot afresh with what it holds now, which may be nothing.
local function Begin(slot, contents)
  if contents then
    -- By unique id: the amount in the slot now, and the amount seen to leave.
    contents.left, contents.gone, contents.order = {}, {}, {}
  end
  slots[slot] = contents
  return contents
end

-- Whether a slot holds more from anything than it was last seen to. Taking
-- loot only makes a slot smaller, so this is the loot of another window. A
-- hidden amount cannot be compared: it counts as more only when the slot
-- held nothing from that source before.
local function Grown(held, amounts)
  for guid, amount in pairs(amounts) do
    local before = held.left[guid]
    if Missing(before) then
      if Hidden(amount) or amount > 0 then
        return true
      end
    elseif not Hidden(before) and not Hidden(amount) and amount > before then
      return true
    end
  end
  return false
end

-- Adds to what has been seen to leave a slot each share that is smaller than
-- when the slot was last looked at.
local function CountGone(held, amounts)
  for _, guid in ipairs(held.order) do
    held.gone[guid] = Sum(held.gone[guid], Fallen(held.left[guid], amounts[guid]))
  end
end

-- Looks at one slot again. Loot can leave a slot one source's share at a
-- time, and the game then reports the slot with that share missing. Each
-- share seen to leave is kept, so the slot is recorded in full once cleared.
local function LookAtSlot(slot, wholeWindow)
  local contents = Contents(slot)
  local amounts, order = {}, {}
  if contents then
    amounts, order = Shares(slot)
  end
  local held = slots[slot]
  if not held or not SameLoot(held, contents) then
    held = Begin(slot, contents)
  end
  if not held then
    return
  end
  for _, guid in ipairs(order) do
    if Missing(held.gone[guid]) then
      held.gone[guid] = 0
      table.insert(held.order, guid)
    end
  end
  -- The game may report a new window without saying the last one closed.
  -- What was left in the old one was not taken, so nothing is counted as
  -- gone when the whole window is reported and the slot has grown.
  if not (wholeWindow and Grown(held, amounts)) then
    CountGone(held, amounts)
  end
  held.left = amounts
end

-- The game can report the loot window again while it is open, so what was
-- already seen in a slot is kept and added to.
local function LookAtLoot()
  slots = slots or {}
  for slot = 1, GetNumLootItems() do
    LookAtSlot(slot, true)
  end
end

ns.On("LOOT_READY", LookAtLoot)

-- Journalator looks here as well, for a window that opens without the event
-- above.
ns.On("LOOT_OPENED", function()
  if not slots then
    LookAtLoot()
  end
end)

-- Journalator looks at a slot again on this event, which the game sends as
-- loot is taken from the slot in parts.
ns.On("LOOT_SLOT_CHANGED", function(slot)
  if slots then
    LookAtSlot(slot, false)
  end
end)

local function LootFrom(guid)
  for _, loot in ipairs(taken) do
    if loot.guid == guid then
      return loot
    end
  end
  local loot = { guid = guid, gold = 0, items = {}, currencies = {} }
  table.insert(taken, loot)
  return loot
end

-- A slot empties once all of it has been taken. Each thing it came from is
-- given the share seen to leave the slot and the share still in it.
ns.On("LOOT_SLOT_CLEARED", function(slot)
  local held = slots and slots[slot]
  if not held then
    return
  end
  slots[slot] = nil
  for _, guid in ipairs(held.order) do
    local amount = Sum(held.gone[guid], held.left[guid])
    -- Something seen in the slot that was never seen to leave it gave nothing.
    if Hidden(amount) or amount > 0 then
      local loot = LootFrom(guid)
      if held.slotType == Enum.LootSlotType.Money then
        loot.gold = Sum(loot.gold, amount)
      elseif held.slotType == Enum.LootSlotType.Currency then
        table.insert(loot.currencies, { currencyID = held.currencyID, count = amount })
      else
        table.insert(loot.items, { link = held.link, count = amount })
      end
    end
  end
end)

local function RecordLoot(source, loot)
  ns.Record("loot", {
    source = source.source,
    sourceType = source.sourceType,
    sourceID = source.sourceID,
    sourceLink = source.sourceLink,
    gold = loot.gold,
    items = loot.items,
    currencies = loot.currencies,
  })
end

-- Some containers hand over their contents at once, with no loot window to
-- read. Following Journalator, what such a container gave is gathered from
-- the game's loot notices between the container being used and loot closing.
local FROM_CONTAINER = 3 -- The notice's source number Journalator found for containers.
-- The container being opened, and what it has given so far.
local opened

ns.On("ITEM_LOCKED", function(bag, slot)
  -- A worn item is reported with no slot, and is not a container.
  local info = slot and C_Container.GetContainerItemInfo(bag, slot)
  if info and info.hasLoot then
    opened = { sourceLink = info.hyperlink, gold = 0, items = {}, currencies = {} }
  end
end)

ns.On("ITEM_UNLOCKED", function()
  opened = nil
end)

ns.On("SHOW_LOOT_TOAST", function(lootType, link, count, _, _, _, lootSource)
  if not opened or lootSource ~= FROM_CONTAINER then
    return
  end
  if lootType == "money" then
    opened.gold = opened.gold + count
  elseif lootType == "item" then
    table.insert(opened.items, { link = link, count = count })
  elseif lootType == "currency" then
    table.insert(opened.currencies, { currencyID = tonumber(link:match("|H%a+:(%d+)")), count = count })
  end
end)

ns.On("LOOT_CLOSED", function()
  for _, loot in ipairs(taken) do
    RecordLoot(described[loot.guid], loot)
  end
  slots, taken, described = nil, {}, {}
  if opened and (opened.gold > 0 or #opened.items + #opened.currencies > 0) then
    RecordLoot({ sourceType = "item", sourceLink = opened.sourceLink }, opened)
  end
  opened = nil
end)
