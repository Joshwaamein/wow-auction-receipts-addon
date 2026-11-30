-- Records what the character loots from creatures, from objects such as
-- herbs and chests, and from containers in the bags. Following Journalator,
-- loot is recorded when the loot window closes, one entry for each thing it
-- came from.

local _, ns = ...

local SOURCE_TYPES = { Creature = "npc", Vehicle = "npc", GameObject = "object", Item = "item" }
-- Where a creature's or an object's unique id holds the number of its kind.
local KIND_ID = "^%a+%-%d+%-%d+%-%d+%-%d+%-(%d+)%-%x+$"

-- What the loot window held when it was last looked at, by slot. Nil while
-- the window is closed.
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

local function Describe(guid)
  local sourceType = SOURCE_TYPES[guid:match("^%a+")]
  local source = { sourceType = sourceType, sourceID = tonumber(guid:match(KIND_ID)) }
  if sourceType == "npc" then
    -- Journalator reads the name from a tooltip. This asks the game for it.
    local name = UnitNameFromGUID(guid)
    source.source = not issecretvalue(name) and name ~= "" and name or nil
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
local function Sources(slot)
  local sources = {}
  local info = { GetLootSourceInfo(slot) }
  for index = 1, #info, 2 do
    -- Journalator allows for the game hiding what loot came from.
    local guid = issecretvalue(info[index]) and "hidden" or info[index]
    described[guid] = described[guid] or Describe(guid)
    table.insert(sources, { guid = guid, amount = info[index + 1] })
  end
  return sources
end

local function LookAtLoot()
  slots = {}
  for slot = 1, GetNumLootItems() do
    local slotType = GetLootSlotType(slot)
    if slotType ~= Enum.LootSlotType.None then
      local _, _, _, currencyID = GetLootSlotInfo(slot)
      slots[slot] = {
        slotType = slotType,
        link = GetLootSlotLink(slot),
        currencyID = currencyID,
        sources = Sources(slot),
      }
    end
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

-- A slot empties once all of it has been taken.
ns.On("LOOT_SLOT_CLEARED", function(slot)
  local held = slots and slots[slot]
  if not held then
    return
  end
  slots[slot] = nil
  for _, source in ipairs(held.sources) do
    local loot = LootFrom(source.guid)
    if held.slotType == Enum.LootSlotType.Money then
      loot.gold = loot.gold + source.amount
    elseif held.slotType == Enum.LootSlotType.Currency then
      table.insert(loot.currencies, { currencyID = held.currencyID, count = source.amount })
    else
      table.insert(loot.items, { link = held.link, count = source.amount })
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
