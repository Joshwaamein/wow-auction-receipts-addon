-- AuctionReceipts keeps a record of what a character does at the auction
-- house. This file holds what the other files share: the saved record and
-- the game events they listen for.

local addonName, ns = ...

local handlers = {}

-- Calls handler with the event's arguments each time the game fires event.
function ns.On(event, handler)
  handlers[event] = handlers[event] or {}
  table.insert(handlers[event], handler)
end

-- Auctionator and Journalator tell one Forever market from another by its
-- ruleset and faction, not its realm name. These are the names they store.
function ns.Ruleset()
  local pvp = C_GameRules.IsGameRuleActive(Enum.GameRule.PvPRuleset)
  local rp = C_GameRules.IsGameRuleActive(Enum.GameRule.RPRuleset)
  if pvp and rp then
    return "RPPvP"
  elseif pvp then
    return "PvP"
  elseif rp then
    return "RP"
  elseif C_GameRules.IsGameRuleActive(Enum.GameRule.HardcoreRuleset) then
    return "HC"
  end
  return "PvE"
end

-- Choices kept with the record. One not listed here starts switched on.
local STARTS_OFF = { ["tooltip sale rate"] = true, ["tooltip sold range"] = true, ["tooltip bought range"] = true }

function ns.Option(name)
  local chosen = AuctionReceiptsDB.options[name]
  if chosen == nil then
    return not STARTS_OFF[name]
  end
  return chosen
end

function ns.SetOption(name, on)
  AuctionReceiptsDB.options[name] = on
end

-- Adds one entry to the saved record, stamped with the time and character.
-- Nothing is added for a group of entries the player has switched off. An
-- entry of a kind with no group is recorded all the same: losing it would be
-- worse than filing it under the group for unknown kinds.
function ns.Record(kind, fields)
  if not ns.Option("record " .. (ns.CATEGORY[kind] or ns.UNKNOWN_CATEGORY)) then
    return
  end
  fields.kind = kind
  fields.time = time()
  fields.char = UnitName("player")
  -- On Forever a character has a surname, and two characters can share a
  -- first name. The game gives it where other clients give the realm.
  local _, surname = UnitFullName("player")
  fields.surname = type(surname) == "string" and surname ~= "" and surname or nil
  fields.realm = GetRealmName()
  fields.ruleset = ns.Ruleset()
  fields.faction = UnitFactionGroup("player")
  table.insert(AuctionReceiptsDB.records, fields)
end

function ns.FormatMoney(copper)
  if not copper then
    return "an unknown amount"
  end
  return ("%dg %ds %dc"):format(math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100)
end

-- Turns one of the game's message formats, such as "Auction expired: %s",
-- into a pattern that captures what was put into it. Journalator allows for
-- a number written with separators, as in 1,500, and so does this.
function ns.Capture(format)
  local pattern = format:gsub("%W", "%%%0"):gsub("%%%%s", "(.+)"):gsub("%%%%d", "([%%d,%%.]+)")
  return "^" .. pattern .. "$"
end

-- The number captured from one of those messages. Nil when nothing was.
function ns.Number(text)
  return text and tonumber((text:gsub("[,%.]", "")))
end

-- Runs fn so that a failure is passed to the game's error handler and does
-- not stop the caller. One recorder failing must not silence the others.
function ns.Guarded(fn, ...)
  local ok, problem = pcall(fn, ...)
  if not ok then
    -- The handler can be another addon's and can fail itself. Its failure
    -- has nowhere left to go, and must not stop the caller either.
    pcall(geterrorhandler(), problem)
  end
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:SetScript("OnEvent", function(self, event, ...)
  if event ~= "ADDON_LOADED" then
    for _, handler in ipairs(handlers[event]) do
      ns.Guarded(handler, ...)
    end
  elseif ... == addonName then
    -- Saved data only exists from this point, so nothing listens before it.
    -- Nothing already saved is thrown away here. Whatever is found where
    -- the record, its list of entries or its choices should be, and is not
    -- one, is added to the setAside list for the player to look at.
    local stray = {}
    if type(AuctionReceiptsDB) ~= "table" then
      table.insert(stray, AuctionReceiptsDB)
      AuctionReceiptsDB = {}
    end
    local saved = AuctionReceiptsDB
    if type(saved.records) ~= "table" then
      table.insert(stray, saved.records)
      saved.records = {}
    end
    -- A record saved before there were choices to keep has none, and there
    -- is then nothing to set aside.
    if type(saved.options) ~= "table" then
      table.insert(stray, saved.options)
      saved.options = {}
    end
    if #stray > 0 then
      if type(saved.setAside) ~= "table" then
        saved.setAside = { saved.setAside }
      end
      for _, value in ipairs(stray) do
        table.insert(saved.setAside, value)
      end
    end
    -- A list of entries that came back from disk with a gap in it, or with
    -- something in it that is not an entry, is mended before anything reads
    -- it. Read as it is, the entries past the gap would not be shown.
    ns.Guarded(ns.MendRecords)
    -- Reads the months kept as packed text. A failure there leaves what is
    -- saved alone, and must not stop the recorders being set up below.
    ns.Guarded(ns.LoadArchive)
    self:UnregisterEvent("ADDON_LOADED")
    for name in pairs(handlers) do
      -- The game raises an error for an event it does not have.
      ns.Guarded(self.RegisterEvent, self, name)
    end
  end
end)
