-- Runs the addon against a stand-in for the game client.
-- From the project root: lua5.1 tests/run.lua

local ADDON = "AuctionReceipts"

local inbox, printed, ns, activeRules
local failures = 0

time, date = os.time, os.date
print = function(text) table.insert(printed, text) end

-- Frames and the text on them. Each keeps its own events, scripts, text and
-- whether it is shown. Calls that only change how a frame looks do nothing
-- here. A call this stand-in does not have fails, as a misspelt one would in
-- the game.
local frames, named
local Widget = {}
Widget.__index = Widget
for _, method in ipairs({
  "SetSize", "SetWidth", "SetPoint", "SetFrameStrata", "SetClampedToScreen", "SetMovable", "EnableMouse",
  "RegisterForDrag", "StartMoving", "StopMovingOrSizing", "SetJustifyH", "SetWordWrap", "SetMultiLine",
  "SetAutoFocus", "SetFontObject", "SetScrollChild", "SetFocus", "HighlightText", "SetValue", "ClearAllPoints",
}) do
  Widget[method] = function() end
end
-- A frame is on screen when it is shown and so is everything it sits in.
function Widget:SetParent(parent) self.parent = parent end
function Widget:IsVisible()
  return self.shown and (not self.parent or self.parent:IsVisible())
end
local function new_widget(template)
  return setmetatable({ events = {}, scripts = {}, strings = {}, shown = true, template = template }, Widget)
end
-- Runs one of a frame's scripts, when it has that script.
local function run(widget, script, ...)
  if widget.scripts[script] then
    widget.scripts[script](widget, ...)
  end
end
-- The events this addon is known to use: every name its files pass to ns.On
-- or RegisterEvent. Like the game, a frame raises for a name that is not an
-- event, so a listener for a misspelt event fails here as it would there. A
-- new name is added once it is known to be one of the game's events.
-- MAIL_CLOSED is the one name here the addon does not listen for: a check
-- fires it to show that the mailbox closing forgets nothing.
local GAME_EVENTS = {}
for _, event in ipairs({
  "ADDON_LOADED", "AUCTION_HOUSE_AUCTION_CREATED", "AUCTION_HOUSE_POST_ERROR", "BAG_UPDATE",
  "CHAT_MSG_COMBAT_FACTION_CHANGE", "CHAT_MSG_SYSTEM", "CLOSE_INBOX_ITEM", "GUILDBANK_UPDATE_MONEY", "ITEM_LOCKED",
  "ITEM_UNLOCKED", "LOOT_CLOSED",
  "LOOT_OPENED", "LOOT_READY", "LOOT_SLOT_CHANGED", "LOOT_SLOT_CLEARED", "MAIL_CLOSED", "MAIL_FAILED",
  "MAIL_INBOX_UPDATE", "MAIL_SEND_SUCCESS", "MAIL_SUCCESS", "MERCHANT_UPDATE",
  "PLAYER_CONTROL_LOST", "PLAYER_INTERACTION_MANAGER_FRAME_HIDE", "PLAYER_INTERACTION_MANAGER_FRAME_SHOW",
  "PLAYER_LEAVING_WORLD",
  "PLAYER_LOGIN", "PLAYER_MONEY", "QUEST_CURRENCY_LOOT_RECEIVED", "QUEST_LOOT_RECEIVED", "QUEST_TURNED_IN",
  "SHOW_LOOT_TOAST", "TOKEN_BUY_CONFIRM_REQUIRED", "TOKEN_BUY_RESULT", "TRADE_ACCEPT_UPDATE", "TRADE_SHOW",
  "TRAINER_UPDATE", "UI_INFO_MESSAGE", "UNIT_SPELLCAST_SENT", "UPDATE_INVENTORY_DURABILITY",
}) do
  GAME_EVENTS[event] = true
end
function Widget:RegisterEvent(event)
  if not GAME_EVENTS[event] then
    error(('Frame:RegisterEvent(): Attempt to register unknown event "%s"'):format(tostring(event)), 2)
  end
  self.events[event] = true
end
function Widget:UnregisterEvent(event) self.events[event] = nil end
function Widget:SetScript(script, fn) self.scripts[script] = fn end
-- What is hooked runs after whatever the script already did.
function Widget:HookScript(script, fn)
  local earlier = self.scripts[script]
  self.scripts[script] = function(...)
    if earlier then
      earlier(...)
    end
    fn(...)
  end
end
-- Changing the text of a box that can be typed in runs its script for that.
function Widget:SetText(text)
  self.text = text
  run(self, "OnTextChanged")
end
function Widget:GetText() return self.text or "" end
function Widget:IsShown() return self.shown end
-- A new frame starts shown, and only a hidden one is told it has been shown.
function Widget:SetShown(shown)
  local was = self.shown
  self.shown = shown
  if shown and not was then
    run(self, "OnShow")
  end
end
function Widget:Show() self:SetShown(true) end
function Widget:Hide() self:SetShown(false) end
-- Sizes, colours and levels are kept, for the checks on the chart to read.
function Widget:SetSize(width, height) self.width, self.height = width, height end
function Widget:SetHeight(height) self.height = height end
function Widget:GetWidth() return self.width or 0 end
function Widget:GetHeight() return self.height or 0 end
function Widget:SetColorTexture(red, green, blue) self.colour = { red, green, blue } end
function Widget:SetFrameLevel(level) self.level = level end
function Widget:GetFrameLevel() return self.level or 1 end
Widget.CreateTexture = function() return new_widget() end
function Widget:CreateFontString()
  local text = new_widget()
  table.insert(self.strings, text)
  return text
end
-- A frame made from one of the game's templates has the parts it gives.
function CreateFrame(kind, name, parent, template)
  local made = new_widget(template)
  made.kind = kind
  -- UIParent here is a bare table, and counts as always on screen.
  made.parent = type(parent) == "table" and parent.IsVisible and parent or nil
  table.insert(frames, made)
  if name then
    named[name] = made
  end
  if template == "BasicFrameTemplateWithInset" then
    made.TitleText = new_widget()
  elseif template == "FauxScrollFrameTemplate" then
    made.ScrollBar = new_widget()
  end
  return made
end
UIParent = {}
-- The game's error handler. What it is given is kept for the checks to read.
local reported
function geterrorhandler() return function(problem) table.insert(reported, problem) end end
-- True when exactly one error on that list holds text, or exactly as many as
-- times when that is given. Those errors are taken off the list, as ones the
-- check meant to cause. Any error left on the list fails the next check made.
local function raised(text, times)
  local found, rest = 0, {}
  for _, problem in ipairs(reported) do
    if tostring(problem):find(text, 1, true) then
      found = found + 1
    else
      table.insert(rest, problem)
    end
  end
  reported = rest
  return found == (times or 1)
end
-- Defined further down, and used by load_addon before that.
local check
-- The unit "npc" is whoever the character is dealing with: the other player
-- in a trade, or a trainer. The game ignores the case of a unit's name.
local trade, trainer
MAX_TRADABLE_ITEMS = 6
ERR_TRADE_COMPLETE = "Trade complete."
-- Like the game, this gives nothing when the character is dealing with no one.
function UnitName(unit)
  if unit:lower() ~= "npc" then
    return "Tester"
  end
  return trainer and trainer.name or trade and trade.partner
end
function GetPlayerTradeMoney() return trade.goldGiven end
function GetTargetTradeMoney() return trade.goldReceived end
function GetTradePlayerItemLink(slot) return trade.given[slot] and trade.given[slot].link end
function GetTradeTargetItemLink(slot) return trade.received[slot] and trade.received[slot].link end
-- The real calls return the name and icon before the count.
function GetTradePlayerItemInfo(slot) return "name", "icon", trade.given[slot].count end
function GetTradeTargetItemInfo(slot) return "name", "icon", trade.received[slot].count end
-- The realm's name, which the game gives as empty on Forever.
local realm
function GetRealmName() return realm end
-- On Forever the second value is the character's surname. None unless a check sets one.
local surname
function UnitFullName() return "Tester", surname end
function UnitFactionGroup() return "Alliance" end

-- The rule numbers are the ones in the Forever client's Enum.GameRule.
Enum = { GameRule = { HardcoreRuleset = 10, PvPRuleset = 213, RPRuleset = 214 } }
C_GameRules = { IsGameRuleActive = function(rule) return activeRules[rule] == true end }

-- Mail. The subject formats are the client's English ones.
ATTACHMENTS_MAX = 16
AUCTION_EXPIRED_MAIL_SUBJECT = "Auction expired: %s"
AUCTION_REMOVED_MAIL_SUBJECT = "Auction canceled: %s"
AUCTION_OUTBID_MAIL_SUBJECT = "Outbid on %s"
AUCTION_MAIL_ITEM_STACK = "%s (%d)"
-- The real call returns two numbers; the addon must use only the first.
function GetInboxNumItems() return #inbox, #inbox end
function GetInboxItemLink(mailIndex, slot) return inbox[mailIndex].links[slot] end
function GetInboxInvoiceInfo(mailIndex) return unpack(inbox[mailIndex].invoice or {}, 1, 12) end
-- The twelfth value says whether the mail can be replied to, which only a
-- player's mail can.
function GetInboxHeaderInfo(mailIndex)
  local mail = inbox[mailIndex]
  return nil, nil, mail.sender or "Auction House", mail.subject, mail.money or 0, mail.cod or 0,
    30, nil, false, false, false, mail.sender ~= nil
end

-- A mail being written.
local outgoing
ATTACHMENTS_MAX_SEND = 12
function GetSendMailMoney() return outgoing.gold end
function GetSendMailCOD() return outgoing.cod end
function GetSendMailPrice() return outgoing.price end
function GetSendMailItemLink(slot) return outgoing.items[slot] and outgoing.items[slot].link end
-- The real call returns the name, id and icon before the count.
function GetSendMailItem(slot) return "name", 1, "icon", outgoing.items[slot].count end

-- Bags, worn gear, the cursor and a vendor. Every stack has a unique id, as
-- in the game. The bag and quality numbers are the client's.
local bags, worn, cursor, vendor, buyback, sellPrices
local BAG_SLOTS = 8
Enum.BagIndex = { Backpack = 0, ReagentBag = 5 }
Enum.ItemQuality = { Poor = 0 }

local Location = {}
Location.__index = Location
function Location:IsEquipmentSlot() return self.wornSlot ~= nil end
function Location:GetEquipmentSlot() return self.wornSlot end
function Location:HasAnyLocation() return self.wornSlot ~= nil or self.bag ~= nil end
ItemLocation = {
  CreateFromBagAndSlot = function(_, bag, slot) return setmetatable({ bag = bag, slot = slot }, Location) end,
  CreateFromEquipmentSlot = function(_, slot) return setmetatable({ wornSlot = slot }, Location) end,
}

-- The stack an item location points at. The posting checks pass the stack
-- itself as the location.
local function stack_at(location)
  if location.bag then
    return bags[location.bag] and bags[location.bag][location.slot]
  elseif location.wornSlot then
    return worn[location.wornSlot]
  end
  return location
end

local function carried(link)
  local total = 0
  for _, bag in pairs(bags) do
    for _, held in pairs(bag) do
      total = total + (held.link == link and held.count or 0)
    end
  end
  return total
end

-- What was paid for the item in a bag slot or, when isEquipped, a worn slot.
-- Like the real calls, this needs a bag number and a true or false.
local function paid_for(bag, slot, isEquipped)
  assert(type(bag) == "number" and type(isEquipped) == "boolean")
  local held
  if isEquipped then
    held = worn[slot]
  else
    held = bags[bag][slot]
  end
  return held and held.paid
end

-- True while the game has yet to load the WoW Token's item.
local tokenUnloaded = false

-- Like the real functions, these fail when asked about an empty slot.
C_Item = {
  GetItemName = function(location) return stack_at(location).name end,
  GetItemLink = function(location) return stack_at(location).link end,
  GetItemID = function(location) return stack_at(location).id end,
  DoesItemExist = function(location) return stack_at(location) ~= nil end,
  GetItemGUID = function(location) return stack_at(location).guid end,
  GetStackCount = function(location) return stack_at(location).count end,
  GetItemCount = carried,
  GetItemLinkByGUID = function(guid)
    for _, bag in pairs(bags) do
      for _, held in pairs(bag) do
        if held.guid == guid then
          return held.link
        end
      end
    end
  end,
  -- The real call returns ten values before the price a vendor pays for
  -- one, and nothing at all for an item the game has not loaded.
  GetItemInfo = function(item)
    if item == WOW_TOKEN_ITEM_ID then
      if not tokenUnloaded then
        return "WoW Token", "[WoW Token]"
      end
    elseif sellPrices[item] then
      return item, item, 1, 1, 1, "", "", 20, "", 0, sellPrices[item]
    end
  end,
}

C_Cursor = { GetCursorItem = function() return cursor end }
-- How many of each currency the character has, by the currency's link. Like
-- the real call, this gives nothing for a link that is not a currency's.
local currencyHeld
C_CurrencyInfo = {
  GetCurrencyInfoFromLink = function(link)
    return currencyHeld[link] and { quantity = currencyHeld[link] }
  end,
}
function GetMerchantItemLink(index) return vendor[index].link end
function GetMerchantItemMaxStack(index) return vendor[index].maxStack end
function GetMerchantItemCostInfo(index) return #vendor[index].costs end
-- The real calls return an icon before the count or price.
function GetMerchantItemCostItem(index, cost)
  local other = vendor[index].costs[cost]
  return "icon", other.count, other.link, other.currency
end
function GetBuybackItemInfo(index) return buyback[index].name, "icon", buyback[index].price, buyback[index].count end
function GetBuybackItemLink(index) return buyback[index].link end

-- Flight masters and repairs. The interaction numbers are the client's.
local taxiNodes, money, repairCost, onTaxi
Enum.PlayerInteractionType = { Merchant = 5, TaxiNode = 6, Trainer = 7, Auctioneer = 21 }
-- Whether a unit is on a flight. Only the character flies here.
function UnitOnTaxi(unit) return unit == "player" and onTaxi end
function NumTaxiNodes() return #taxiNodes end
function TaxiNodeGetType(slot) return taxiNodes[slot].type end
function TaxiNodeName(slot) return taxiNodes[slot].name end
function TaxiNodeCost(slot) return taxiNodes[slot].cost end
function GetMoney() return money end
function CanMerchantRepair() return true end
-- The game's English message for a purchase the character cannot pay for.
ERR_NOT_ENOUGH_MONEY = "You don't have enough money."
-- The real call returns the cost and whether anything needs repair.
function GetRepairAllCost() return repairCost, repairCost > 0 end

-- A trainer's lessons. The real calls return more than the addon reads.
function GetNumTrainerServices() return #trainer.lessons end
function GetTrainerServiceInfo(index)
  local lesson = trainer.lessons[index]
  return lesson.name, lesson.state, "icon", 1, lesson.rank or ""
end
function GetTrainerServiceCost(index) return trainer.lessons[index].cost, false end
function GetTrainerServiceSkillLine(index) return trainer.lessons[index].skill end

-- A call asked for after a delay runs on the first frame once the clock has
-- passed it, so with no delay it runs on the next frame.
local now, timers
function GetTime() return now end
C_Timer = { After = function(delay, fn) table.insert(timers, { at = now + delay, fn = fn }) end }

-- Quests and reputation. The message formats are the client's English ones.
local questTitles
-- Stands for a value the game will not let an addon read. Adding to one or
-- comparing it raises an error, as it does in the game.
local SECRET = setmetatable({}, {
  __add = function() error("attempt to perform arithmetic on a secret value", 2) end,
  __sub = function() error("attempt to perform arithmetic on a secret value", 2) end,
  __lt = function() error("attempt to compare a secret value", 2) end,
  __le = function() error("attempt to compare a secret value", 2) end,
})
FACTION_STANDING_INCREASED = "Reputation with %s increased by %d."
FACTION_STANDING_INCREASED_ACCOUNT_WIDE = "Your Account's reputation with %s increased by %d."
FACTION_STANDING_DECREASED = "Reputation with %s decreased by %d."
FACTION_STANDING_DECREASED_ACCOUNT_WIDE = "Your Account's reputation with %s decreased by %d."
function issecretvalue(value) return value == SECRET end
C_QuestLog = {
  GetTitleForQuestID = function(questID) return questTitles[questID] end,
  RequestLoadQuestByID = function() end,
}

-- WoW Tokens. The result number and the item number are the client's.
local tokenPrices
LE_TOKEN_RESULT_SUCCESS = 1
WOW_TOKEN_ITEM_ID = 122284
C_WowTokenPublic = {
  GetGuaranteedPrice = function() return tokenPrices.guaranteed end,
  -- The real call returns how long the price holds as well.
  GetCurrentMarketPrice = function() return tokenPrices.market, 300 end,
}

-- A loot window. One slot can hold what came from several creatures. The
-- slot type numbers are the client's.
local lootWindow, unitNames
Enum.LootSlotType = { None = 0, Item = 1, Money = 2, Currency = 3 }
function GetNumLootItems() return #lootWindow end
function GetLootSlotType(slot) return lootWindow[slot].slotType end
function GetLootSlotLink(slot) return lootWindow[slot].link end
-- The real call returns an icon, a name and a count before the currency id.
function GetLootSlotInfo(slot) return "icon", "name", lootWindow[slot].count, lootWindow[slot].currencyID end
-- A unique id and an amount for each thing the slot's contents came from.
function GetLootSourceInfo(slot) return unpack(lootWindow[slot].sources) end
-- The real call returns the unit's server as well. What it returns for a unit
-- the game does not know has not been seen; this gives an empty name.
function UnitNameFromGUID(guid) return unitNames[guid] or "", "" end

-- The scrolling list. The game keeps how far a list has scrolled, counted in
-- rows, on the list's frame.
function FauxScrollFrame_GetOffset(list) return list.offset or 0 end
function FauxScrollFrame_SetOffset(list, offset) list.offset = offset end
function FauxScrollFrame_Update() end
function FauxScrollFrame_OnVerticalScroll(list, value, rowHeight, update)
  list.offset = math.floor(value / rowHeight + 0.5)
  update(list)
end

-- A menu. The game fills it by calling the function it is given. Picking an
-- entry calls what that entry was given to run.
local menu
local function menu_entries(kind)
  return function(_, text, isSelected, pick)
    table.insert(menu, { kind = kind, text = text, isSelected = isSelected, pick = pick })
  end
end
MenuUtil = {
  CreateContextMenu = function(owner, fill)
    menu = {}
    fill(owner, {
      CreateRadio = menu_entries("radio"), CreateCheckbox = menu_entries("checkbox"),
      CreateTitle = menu_entries("title"), CreateDivider = menu_entries("divider"),
    })
  end,
}

-- Item tooltips. The game runs what was registered for items as it fills one
-- in. The data type number is the client's.
local tooltipCalls
Enum.TooltipDataType = { Item = 0 }
TooltipDataProcessor = {
  AddTooltipPostCall = function(dataType, fn) table.insert(tooltipCalls, { dataType = dataType, fn = fn }) end,
}
TooltipUtil = { GetDisplayedItem = function(tooltip) return tooltip.item end }
local function new_tooltip()
  return {
    lines = {},
    AddDoubleLine = function(self, left, right) table.insert(self.lines, left .. ": " .. right) end,
    -- Taking a new owner empties a tooltip.
    SetOwner = function(self) self.lines = {} end,
    AddLine = function(self, text) table.insert(self.lines, text) end,
    Show = function() end,
    Hide = function() end,
  }
end
GameTooltip, ItemRefTooltip = new_tooltip(), new_tooltip()

-- The game's functions for packing values into text. This stand-in writes a
-- value out as Lua, marks it where the game would compress it, and writes
-- hex where the game writes base64. It can be read back, and is nothing like
-- what the game produces. It is only given to the addon when packing.on is
-- set, and it fails to compress while packing.fails is set. With
-- packing.failsWith set it fails to compress only text holding those words,
-- which lets a check make one month fail and leave the others working. With
-- packing.drops set, every entry read back has lost the field of that name,
-- so what is read is not what was written.
local packing = { on = false, fails = false }
Enum.CompressionMethod = { Deflate = 0, Zlib = 1, Gzip = 2 }
local function written(value)
  -- The game packs with CBOR, a format that keeps a number exactly. Seventeen
  -- digits are enough to read any number back as it was, which Lua's usual
  -- fourteen are not.
  if type(value) == "number" then
    return ("%.17g"):format(value)
  end
  if type(value) == "table" then
    local parts = {}
    for key, inner in pairs(value) do
      table.insert(parts, "[" .. written(key) .. "]=" .. written(inner))
    end
    table.sort(parts)
    return "{" .. table.concat(parts, ",") .. "}"
  elseif type(value) == "string" then
    return ("%q"):format(value)
  end
  return tostring(value)
end
packing.standIn = {
  SerializeCBOR = function(value) return written(value) end,
  DeserializeCBOR = function(text)
    local value = assert(loadstring("return " .. text))()
    if packing.drops and type(value) == "table" then
      for _, entry in pairs(value) do
        if type(entry) == "table" then
          entry[packing.drops] = nil
        end
      end
    end
    return value
  end,
  -- Like the real calls, these two may return nothing.
  CompressString = function(text, method)
    assert(method == Enum.CompressionMethod.Deflate)
    local refused = packing.fails or (packing.failsWith and text:find(packing.failsWith, 1, true))
    if not refused then
      return "packed:" .. text
    end
  end,
  DecompressString = function(text, method)
    assert(method == Enum.CompressionMethod.Deflate)
    return text:match("^packed:(.*)$")
  end,
  EncodeBase64 = function(text)
    return (text:gsub(".", function(character) return ("%02x"):format(character:byte()) end))
  end,
  DecodeBase64 = function(text)
    return (text:gsub("%x%x", function(pair) return string.char(tonumber(pair, 16)) end))
  end,
}

-- A question with two buttons. The game shows it and, when the first button
-- is pressed, calls what it was given. The last one asked is kept here.
function StaticPopup_ShowCustomGenericConfirmation(data) packing.question = data end

-- Runs the hook after the original with the same arguments, as the game does.
-- With no owner given, the function hooked is a global one. Like the game,
-- this raises when what is to be hooked is not a function, which is what a
-- misspelt name gives. A hook that fails does not stop the caller: the game
-- passes the failure to its error handler.
function hooksecurefunc(owner, name, hook)
  if type(owner) == "string" then
    owner, name, hook = _G, owner, name
  end
  local original = owner[name]
  if type(original) ~= "function" then
    error(("hooksecurefunc(): %s is not a function"):format(tostring(name)), 2)
  end
  owner[name] = function(...)
    local result = original(...)
    local ok, problem = pcall(hook, ...)
    if not ok then
      geterrorhandler()(problem)
    end
    return result
  end
end

-- The client only delivers an event to a frame that registered for it. A
-- name that is not one of the game's events is refused, because a check
-- that fired a misspelt event would reach no listener and prove nothing.
local function fire(event, ...)
  assert(GAME_EVENTS[event], "not one of the game's events: " .. tostring(event))
  for _, made in ipairs(frames) do
    if made.events[event] then
      run(made, "OnEvent", event, ...)
    end
  end
end

-- Whether any frame has something it runs on every frame.
local function any_updating()
  for _, made in ipairs(frames) do
    if made.scripts.OnUpdate then
      return true
    end
  end
  return false
end

-- One frame passes. The game runs a frame's update script only while one is set.
local function next_frame()
  for _, made in ipairs(frames) do
    run(made, "OnUpdate", 0.02)
  end
  local due, waiting = {}, {}
  for _, timer in ipairs(timers) do
    table.insert(timer.at <= now and due or waiting, timer)
  end
  timers = waiting
  for _, timer in ipairs(due) do
    timer.fn()
  end
end

-- The clock moves on, then a frame passes.
local function wait(seconds)
  now = now + seconds
  next_frame()
end

-- The game loads the files named in the .toc, in that order.
local function addon_files()
  local files = {}
  for line in io.lines(ADDON .. "/" .. ADDON .. ".toc") do
    local file = line:match("^([%w_]+%.lua)%s*$")
    if file then
      table.insert(files, file)
    end
  end
  return files
end

-- How many times the addon has been loaded.
local loads = 0

local function load_addon(saved)
  -- A scene runs from one load of the addon to the next. An error raised
  -- after its last check would be thrown away below, so it is looked for
  -- first: check fails when the list holds one.
  loads = loads + 1
  if reported then
    check(("nothing failed unseen before load %d of the addon"):format(loads), true)
  end
  AuctionReceiptsDB, SlashCmdList = saved, {}
  inbox, printed, ns, activeRules = {}, {}, {}, {}
  frames, named, menu, tooltipCalls, UISpecialFrames = {}, {}, nil, {}, {}
  taxiNodes, money, repairCost, onTaxi = {}, 0, 0, false
  reported = {}
  -- Everything else a check can set goes back to how it started, so that no
  -- check passes on what an earlier one left behind.
  trade, trainer, outgoing, surname, realm = nil, nil, nil, nil, "Realm"
  tokenPrices, tokenUnloaded = nil, false
  time, date = os.time, os.date
  GameTooltip, ItemRefTooltip = new_tooltip(), new_tooltip()
  bags, worn, cursor, vendor, buyback, sellPrices = {}, {}, nil, {}, {}, {}
  currencyHeld = {}
  now, timers, questTitles = 1000, {}, {}
  lootWindow, unitNames = {}, {}
  C_EncodingUtil, packing.question = packing.on and packing.standIn or nil, nil
  -- The libraries for the minimap button and the auction house tab are only
  -- there when a check supplies stand-ins for them.
  local libraries = packing.libraries
  LibStub = libraries and function(name) return libraries[name] end or nil
  AuctionHouseFrame = nil
  -- Made afresh on each load, so hooks from an earlier load are gone.
  local function nothing() end
  TakeTaxiNode, RepairAllItems, SendMail = nothing, nothing, nothing
  TakeInboxMoney, TakeInboxItem, AutoLootMailItem = nothing, nothing, nothing
  PickupMerchantItem, SellCursorItem, PickupInventoryItem = nothing, nothing, nothing
  BuyMerchantItem, BuybackItem, BuyTrainerService = nothing, nothing, nothing
  C_Container = {
    GetContainerNumSlots = function(bag) return bags[bag] and BAG_SLOTS or 0 end,
    GetContainerItemInfo = function(bag, slot)
      local held = bags[bag][slot]
      return held and {
        quality = held.quality,
        hasNoValue = sellPrices[held.link] == 0,
        hasLoot = held.hasLoot == true,
        hyperlink = held.link,
      }
    end,
    UseContainerItem = nothing,
    PickupContainerItem = nothing,
    ContainerRefundItemPurchase = nothing,
    -- What was paid for a refundable item, and nothing for any other.
    GetContainerItemPurchaseInfo = function(bag, slot, isEquipped)
      local paid = paid_for(bag, slot, isEquipped)
      return paid and {
        money = paid.money,
        itemCount = #paid.items,
        currencyCount = #paid.currencies,
        refundSeconds = 600,
      }
    end,
    GetContainerItemPurchaseItem = function(bag, slot, index, isEquipped)
      local item = paid_for(bag, slot, isEquipped).items[index]
      return { hyperlink = item.link, itemCount = item.count }
    end,
    GetContainerItemPurchaseCurrency = function(bag, slot, index, isEquipped)
      local currency = paid_for(bag, slot, isEquipped).currencies[index]
      return { name = currency.name, currencyCount = currency.count }
    end,
  }
  C_MerchantFrame = {
    SellAllJunkItems = nothing,
    GetItemInfo = function(index) return vendor[index] end,
  }
  -- Like the real functions, the deposit ones reject the wrong kind of argument.
  C_AuctionHouse = {
    PostItem = function() return false end,
    PostCommodity = function() return false end,
    CalculateItemDeposit = function(location, duration, quantity)
      assert(type(location) == "table")
      return 10 * duration * quantity
    end,
    CalculateCommodityDeposit = function(itemID, duration, quantity)
      assert(type(itemID) == "number")
      return itemID + duration + quantity
    end,
  }
  for _, file in ipairs(addon_files()) do
    assert(loadfile(ADDON .. "/" .. file))(ADDON, ns)
  end
end

-- What the mail held is taken, the mail closes, then the client reports the
-- new inbox.
local function close_mail(mailIndex)
  inbox[mailIndex].links, inbox[mailIndex].money = {}, 0
  fire("CLOSE_INBOX_ITEM", mailIndex)
  table.remove(inbox, mailIndex)
  fire("MAIL_INBOX_UPDATE")
end

-- A check also fails when the addon has passed an error to the game's error
-- handler that no check asked for with raised. Such an error means a handler
-- stopped part way, which would make a check that expects nothing to be
-- recorded pass for the wrong reason. The errors are printed and cleared, so
-- that each fails one check.
check = function(name, ok)
  local stray = reported or {}
  if #stray > 0 then
    ok = false
    for _, problem in ipairs(stray) do
      io.write("      error not expected: ", tostring(problem), "\n")
    end
    reported = {}
  end
  if not ok then
    failures = failures + 1
  end
  io.write(ok and "ok    " or "FAIL  ", name, "\n")
end

-- True when /ahr printed a line containing text.
local function listed(text)
  for _, line in ipairs(printed) do
    if line:find(text, 1, true) then
      return true
    end
  end
  return false
end

-- First install
load_addon(nil)
fire("ADDON_LOADED", "SomeOtherAddon")
check("another addon loading leaves the record alone", AuctionReceiptsDB == nil)
fire("ADDON_LOADED", ADDON)
check("first load starts an empty record", AuctionReceiptsDB ~= nil and #AuctionReceiptsDB.records == 0)
local records = AuctionReceiptsDB.records

-- Mail
inbox = {
  { subject = "Hello", links = { "[Gift]" } },
  {
    subject = "Auction won: Copper Ore",
    invoice = { "buyer", "Copper Ore", "Seller", 12345, 0, 0, 0, 0, 0, 0, 5, false },
    links = { [3] = "[Copper Ore]" },
  },
  {
    subject = "Auction successful: Linen Cloth",
    invoice = { "seller", "Linen Cloth", "Buyer", 20000, 20000, 150, 1000, 0, 0, 0, 20, false },
    money = 19150,
    links = {},
  },
  {
    subject = "Sale Pending: Wool Cloth",
    invoice = { "seller_temp_invoice", "Wool Cloth", "Buyer", 5000, 5000, 50, 250, 5000, 12, 30, 1, false },
    links = {},
  },
  { subject = "Auction expired: Linen Cloth (20)", links = { "[Linen Cloth]" } },
  { subject = "Auction canceled: Rough Stone", links = { "[Rough Stone]" } },
  { subject = "Outbid on Silver Bar", money = 700, links = {} },
}
fire("MAIL_INBOX_UPDATE")

close_mail(2)
local buy = records[1] or {}
check("a purchase is recorded when its mail closes", #records == 1 and buy.kind == "buy")
check("a purchase keeps the item link seen before the item was taken", buy.link == "[Copper Ore]")
check("a purchase keeps price, count and seller", buy.price == 12345 and buy.count == 5 and buy.other == "Seller")
check("an entry is stamped with character, realm, ruleset and faction",
  buy.char == "Tester" and buy.realm == "Realm" and buy.ruleset == "PvE" and buy.faction == "Alliance")

close_mail(1)
check("a mail that is not from the auction house is not recorded", #records == 1)

close_mail(1)
local sale = records[2] or {}
check("a sale is recorded when its mail closes", #records == 2 and sale.kind == "sell")
check("a sale keeps price, deposit, cut and buyer",
  sale.price == 20000 and sale.deposit == 150 and sale.cut == 1000 and sale.other == "Buyer")

close_mail(1)
check("a pending-sale notice is not recorded", #records == 2)

close_mail(1)
local expired = records[3] or {}
check("an expired auction is recorded with its item, count and link",
  expired.kind == "expired" and expired.item == "Linen Cloth" and expired.count == 20
    and expired.link == "[Linen Cloth]" and expired.refund == nil)

close_mail(1)
local cancelled = records[4] or {}
check("a cancelled auction is recorded, as one item when the subject gives no count",
  cancelled.kind == "cancelled" and cancelled.item == "Rough Stone" and cancelled.count == 1)

close_mail(1)
local outbid = records[5] or {}
check("a returned bid is recorded with the gold returned",
  #records == 5 and outbid.kind == "outbid" and outbid.item == "Silver Bar" and outbid.refund == 700)

-- Posting
local ironBar = { name = "Iron Bar", link = "[Iron Bar]", id = 2841 }
C_AuctionHouse.PostItem(ironBar, 2, 3, 400, 500)
check("a post is not recorded until the game confirms it", #records == 5)
fire("AUCTION_HOUSE_AUCTION_CREATED", 9001)
local post = records[6] or {}
check("a confirmed post is recorded with item, count, prices and deposit",
  post.kind == "post" and post.item == "Iron Bar" and post.link == "[Iron Bar]" and post.count == 3
    and post.unitBid == 400 and post.unitPrice == 500 and post.deposit == 60)
fire("AUCTION_HOUSE_AUCTION_CREATED", 9002)
check("further confirmations of the same post add nothing", #records == 6)

C_AuctionHouse.PostCommodity(ironBar, 1, 40, 25)
fire("AUCTION_HOUSE_AUCTION_CREATED", 9003)
local commodity = records[7] or {}
check("a commodity post is recorded with its unit price and deposit",
  commodity.kind == "post" and commodity.count == 40 and commodity.unitPrice == 25
    and commodity.unitBid == nil and commodity.deposit == 2882)

C_AuctionHouse.PostItem(ironBar, 1, 1, nil, 999)
C_AuctionHouse.PostCommodity(ironBar, 1, 2, 30)
fire("AUCTION_HOUSE_AUCTION_CREATED", 9004)
local later = records[8] or {}
check("a post the game never confirmed is not recorded in place of a later one",
  #records == 8 and later.count == 2 and later.unitPrice == 30)

-- The /ahr command
printed = {}
SlashCmdList.AUCTIONRECEIPTS("10")
check("/ahr with a number reports how many entries are recorded", printed[1] == "AuctionReceipts: 8 entries recorded")
check("/ahr lists a purchase", listed("bought 5x [Copper Ore] for 1g 23s 45c"))
check("/ahr lists a sale", listed("sold 20x Linen Cloth for 2g 0s 0c"))
check("/ahr lists an expired auction", listed("20x [Linen Cloth] expired unsold"))
check("/ahr lists a cancelled auction", listed("1x [Rough Stone] cancelled"))
check("/ahr lists a returned bid", listed("outbid on 1x Silver Bar, 0g 7s 0c returned"))
check("/ahr lists a post", listed("posted 3x [Iron Bar] at 0g 5s 0c each"))

printed = {}
SlashCmdList.AUCTIONRECEIPTS("1")
check("/ahr 1 lists only the latest entry", #printed == 2 and listed("posted 2x [Iron Bar]"))

check("money is shown as gold, silver and copper",
  ns.FormatMoney(12345) == "1g 23s 45c" and ns.FormatMoney(0) == "0g 0s 0c"
    and ns.FormatMoney(1000000) == "100g 0s 0c")

check("no recorder has failed so far", #reported == 0)

-- Reload with the saved record. Two listeners are added to an event the
-- addon already listens for, the first of which fails. A third is added for
-- an event the game does not have.
load_addon({ records = records })
local reachedSecond = false
ns.On("PLAYER_LOGIN", function() error("the first listener failed") end)
ns.On("PLAYER_LOGIN", function() reachedSecond = true end)
ns.On("PLAYER_LOGN", function() end)
fire("ADDON_LOADED", ADDON)
check("a listener for an event the game does not have is passed to the game's error handler",
  raised('unknown event "PLAYER_LOGN"'))
check("the record survives a reload", #AuctionReceiptsDB.records == 8)
fire("PLAYER_LOGIN")
check("a listener that fails does not stop the next one", reachedSecond and raised("the first listener failed"))
check("the failure is passed to the game's error handler once and nothing else is", #reported == 0)

-- Two mails close before the inbox is looked at again, so the second one's
-- index now points at what the first one held.
activeRules = { [Enum.GameRule.PvPRuleset] = true, [Enum.GameRule.RPRuleset] = true }
inbox = {
  {
    subject = "Auction won: Copper Ore",
    invoice = { "buyer", "Copper Ore", "Seller", 100, 0, 0, 0, 0, 0, 0, 1, false },
    links = { "[Copper Ore]" },
  },
  { subject = "Auction won: Tin Ore", invoice = { "buyer", "Tin Ore", "Seller", 200 }, links = { "[Tin Ore]" } },
}
fire("MAIL_INBOX_UPDATE")
fire("CLOSE_INBOX_ITEM", 1)
table.remove(inbox, 1)
fire("CLOSE_INBOX_ITEM", 1)
local stale = AuctionReceiptsDB.records[10] or {}
check("a link from an out-of-date look is not put on a different item",
  stale.item == "Tin Ore" and stale.link == nil)
check("the ruleset is recorded from the game's active rules", stale.ruleset == "RPPvP")

printed = {}
SlashCmdList.AUCTIONRECEIPTS("1")
check("/ahr shows an invoice without a count as one item", listed("bought 1x Tin Ore for 0g 2s 0c"))

-- Two posts are made before the game confirms either.
local HIDE = "PLAYER_INTERACTION_MANAGER_FRAME_HIDE"
local AUCTIONEER = Enum.PlayerInteractionType.Auctioneer
local book = AuctionReceiptsDB.records
local booked = #book
C_AuctionHouse.PostItem(ironBar, 1, 1, nil, 999)
C_AuctionHouse.PostCommodity(ironBar, 1, 2, 30)
fire("AUCTION_HOUSE_AUCTION_CREATED", 9005)
fire("AUCTION_HOUSE_AUCTION_CREATED", 9006)
local newerPost, olderPost = book[booked + 1] or {}, book[booked + 2] or {}
check("two posts waiting to be confirmed are both recorded, the newer one first",
  #book == booked + 2 and newerPost.count == 2 and newerPost.unitPrice == 30 and olderPost.count == 1
    and olderPost.unitPrice == 999)

-- A post the game never confirms, then one that creates two auctions.
C_AuctionHouse.PostItem(ironBar, 1, 1, nil, 999)
wait(10)
C_AuctionHouse.PostItem(ironBar, 1, 2, nil, 50)
fire("AUCTION_HOUSE_AUCTION_CREATED", 9007)
fire("AUCTION_HOUSE_AUCTION_CREATED", 9008)
check("a post never confirmed is not recorded on a later post's second confirmation",
  #book == booked + 3 and (book[booked + 3] or {}).unitPrice == 50)

C_AuctionHouse.PostItem(ironBar, 1, 1, nil, 999)
fire(HIDE, AUCTIONEER)
fire("AUCTION_HOUSE_AUCTION_CREATED", 9009)
check("a post confirmed just after the auction house closes is still recorded", #book == booked + 4)

C_AuctionHouse.PostItem(ironBar, 1, 1, nil, 999)
wait(10)
fire(HIDE, AUCTIONEER)
fire("AUCTION_HOUSE_AUCTION_CREATED", 9010)
check("a post never confirmed is dropped when the auction house closes", #book == booked + 4)

-- The game refuses a post and says so, then a later post creates two auctions.
C_AuctionHouse.PostItem(ironBar, 1, 1, nil, 999)
fire("AUCTION_HOUSE_POST_ERROR")
C_AuctionHouse.PostItem(ironBar, 1, 2, nil, 60)
fire("AUCTION_HOUSE_AUCTION_CREATED", 9011)
fire("AUCTION_HOUSE_AUCTION_CREATED", 9012)
check("a post the game refused is not recorded on a later post's second confirmation",
  #book == booked + 5 and (book[booked + 5] or {}).unitPrice == 60)

-- The game answers posts in the order they were asked for, so a refusal is
-- for the oldest one waiting. The second post here is asked for before the
-- refusal of the first arrives.
C_AuctionHouse.PostItem(ironBar, 1, 1, nil, 999)
C_AuctionHouse.PostItem(ironBar, 1, 3, nil, 70)
fire("AUCTION_HOUSE_POST_ERROR")
fire("AUCTION_HOUSE_AUCTION_CREATED", 9013)
fire("AUCTION_HOUSE_AUCTION_CREATED", 9014)
check("a refusal forgets only the oldest post waiting, and the one asked for after it is still recorded",
  #book == booked + 6 and (book[booked + 6] or {}).unitPrice == 70)

fire("AUCTION_HOUSE_POST_ERROR")
check("a refusal with no post waiting changes nothing", #book == booked + 6)

C_AuctionHouse.PostItem(ironBar, 1, 1, nil, 999)
C_AuctionHouse.PostItem(ironBar, 1, 4, nil, 80)
C_AuctionHouse.PostItem(ironBar, 1, 5, nil, 90)
fire("AUCTION_HOUSE_POST_ERROR")
fire("AUCTION_HOUSE_AUCTION_CREATED", 9015)
fire("AUCTION_HOUSE_AUCTION_CREATED", 9016)
fire("AUCTION_HOUSE_AUCTION_CREATED", 9017)
check("with three posts waiting a refusal forgets the oldest and both the others are recorded",
  #book == booked + 8 and (book[booked + 7] or {}).unitPrice == 90 and (book[booked + 8] or {}).unitPrice == 80)

-- Flights
local log = AuctionReceiptsDB.records
local MERCHANT, TAXI = Enum.PlayerInteractionType.Merchant, Enum.PlayerInteractionType.TaxiNode
taxiNodes = {
  { name = "Stormwind", type = "CURRENT", cost = 0 },
  { name = "Ironforge", type = "REACHABLE", cost = 110 },
  { name = "Booty Bay", type = "DISTANT", cost = 500 },
}
money = 1000
local count = #log

TakeTaxiNode(3)
fire(HIDE, TAXI)
check("a flight to a place that cannot be reached is not recorded", #log == count)

money = 50
TakeTaxiNode(2)
fire(HIDE, TAXI)
check("a flight the character cannot pay for is not recorded", #log == count)

money = 1000
TakeTaxiNode(2)
fire(HIDE, MERCHANT)
check("a flight is not recorded while the flight map is open", #log == count)
-- The game takes the cost of the flight.
money = 890
fire(HIDE, TAXI)
local flight = log[count + 1] or {}
check("a flight is recorded with where it started, where it went and its cost",
  #log == count + 1 and flight.kind == "flight" and flight.from == "Stormwind"
    and flight.to == "Ironforge" and flight.cost == 110)
fire(HIDE, TAXI)
check("closing the flight map again adds nothing", #log == count + 1)

-- The game refuses a pick and takes no gold. Gold spent later is not the
-- flight's.
TakeTaxiNode(2)
fire(HIDE, TAXI)
wait(10)
money = 800
fire("PLAYER_MONEY")
check("a flight the game refused is not recorded", #log == count + 1)

TakeTaxiNode(2)
fire(HIDE, TAXI)
wait(10)
fire(HIDE, TAXI)
money = 790
fire("PLAYER_MONEY")
check("closing the flight map again gives a refused flight no more time", #log == count + 1)

table.insert(taxiNodes, { name = "Goldshire", type = "REACHABLE", cost = 0 })
TakeTaxiNode(4)
fire(HIDE, TAXI)
check("a flight that costs nothing is recorded when the flight map closes",
  #log == count + 2 and (log[count + 2] or {}).to == "Goldshire")

-- The flight map closes before the game takes the cost.
TakeTaxiNode(2)
fire(HIDE, TAXI)
money = 690
fire("PLAYER_MONEY")
check("a flight paid for just after the flight map closes is recorded",
  #log == count + 3 and (log[count + 3] or {}).to == "Ironforge")

-- The character is seen on the flight, and the game is slow to report its
-- gold or never does.
TakeTaxiNode(2)
fire(HIDE, TAXI)
onTaxi = true
fire("PLAYER_CONTROL_LOST")
check("a flight whose cost is never reported is recorded once the character is on it",
  #log == count + 4 and (log[count + 4] or {}).cost == 110)
money = 580
fire("PLAYER_MONEY")
check("the gold of a flight already recorded adds nothing", #log == count + 4)
onTaxi = false

TakeTaxiNode(2)
fire(HIDE, TAXI)
wait(10)
onTaxi, money = true, 470
fire("PLAYER_MONEY")
check("a flight whose cost is reported late is recorded when the character is on it", #log == count + 5)
onTaxi = false

TakeTaxiNode(2)
onTaxi = true
fire(HIDE, TAXI)
check("a flight the character is already on when the flight map closes is recorded", #log == count + 6)
onTaxi = false

-- The character loses control for another reason, such as a stun.
TakeTaxiNode(2)
fire(HIDE, TAXI)
fire("PLAYER_CONTROL_LOST")
wait(10)
fire("PLAYER_CONTROL_LOST")
onTaxi = true
fire("PLAYER_CONTROL_LOST")
check("a flight the game refused is not recorded when the character loses control or flies later",
  #log == count + 6)
onTaxi = false
fire("PLAYER_CONTROL_LOST")
check("losing control with no flight picked records nothing", #log == count + 6)

-- A client that cannot say whether the character is on a flight.
local unitOnTaxi = UnitOnTaxi
UnitOnTaxi = nil
TakeTaxiNode(2)
fire(HIDE, TAXI)
fire("PLAYER_CONTROL_LOST")
check("without the game's word on flights, losing control records nothing", #log == count + 6)
money = 360
fire("PLAYER_MONEY")
check("without the game's word on flights, a flight is still recorded when its gold falls", #log == count + 7)
UnitOnTaxi = unitOnTaxi

-- Repairs
count = #log
repairCost = 300
RepairAllItems()
-- The bill falls before any of the character's gold has moved.
repairCost = 0
fire("UPDATE_INVENTORY_DURABILITY")
check("a repair is not recorded before the character's gold moves", #log == count)
fire("PLAYER_MONEY")
fire("UPDATE_INVENTORY_DURABILITY")
local repair = log[count + 1] or {}
check("a repair is recorded with what it cost", #log == count + 1 and repair.kind == "repair" and repair.cost == 300)

repairCost = 500
RepairAllItems()
fire("PLAYER_MONEY")
repairCost = 120
fire("UPDATE_INVENTORY_DURABILITY")
check("a repair that fixed only some gear is recorded at what was paid", (log[count + 2] or {}).cost == 380)

count = #log
repairCost = 200
RepairAllItems(true)
fire("PLAYER_MONEY")
repairCost = 0
fire("UPDATE_INVENTORY_DURABILITY")
check("a repair asked for on the guild's gold is not recorded", #log == count)

repairCost = 200
RepairAllItems()
fire("GUILDBANK_UPDATE_MONEY")
fire("PLAYER_MONEY")
repairCost = 0
fire("UPDATE_INVENTORY_DURABILITY")
check("a repair the guild's gold paid for is not recorded", #log == count)

repairCost = 200
RepairAllItems()
fire(HIDE, MERCHANT)
fire("PLAYER_MONEY")
repairCost = 0
fire("UPDATE_INVENTORY_DURABILITY")
check("a repair that never happened is not recorded after the merchant closes", #log == count)

printed = {}
SlashCmdList.AUCTIONRECEIPTS("3")
check("/ahr lists a flight", listed("flew from Stormwind to Ironforge for 0g 1s 10c"))
check("/ahr lists a repair", listed("repaired gear for 0g 3s 0c"))

-- A repair the game never answers, then one asked for on the guild's gold.
count = #log
repairCost = 200
RepairAllItems()
wait(10)
RepairAllItems(true)
fire("PLAYER_MONEY")
repairCost = 0
fire("UPDATE_INVENTORY_DURABILITY")
check("a bill the game never answered is not recorded when the guild then pays", #log == count)

repairCost = 200
RepairAllItems()
fire("CHAT_MSG_SYSTEM", ERR_NOT_ENOUGH_MONEY)
wait(10)
fire("PLAYER_MONEY")
repairCost = 0
fire("UPDATE_INVENTORY_DURABILITY")
check("a repair the game refused for lack of gold is not recorded", #log == count)

repairCost = 200
RepairAllItems()
fire("CHAT_MSG_SYSTEM", ERR_NOT_ENOUGH_MONEY)
fire("PLAYER_MONEY")
repairCost = 150
fire("UPDATE_INVENTORY_DURABILITY")
check("gear the game repaired while saying gold was short is recorded at what was paid",
  #log == count + 1 and (log[count + 1] or {}).cost == 50)

count = #log
repairCost = 200
RepairAllItems()
RepairAllItems(true)
fire("PLAYER_MONEY")
repairCost = 0
fire("UPDATE_INVENTORY_DURABILITY")
check("a repair still under way is recorded though the guild is asked to pay straight after",
  #log == count + 1 and (log[count + 1] or {}).cost == 200)

-- Player trades
local ACCEPT, INFO = "TRADE_ACCEPT_UPDATE", "UI_INFO_MESSAGE"
count = #log
trade = {
  partner = "Bob",
  goldGiven = 100,
  goldReceived = 0,
  given = { [2] = { link = "[Linen Cloth]", count = 20 } },
  received = { { link = "[Iron Bar]", count = 3 } },
}
fire(ACCEPT, 1, 0)
check("a trade is not recorded when it is accepted", #log == count)
fire(INFO, 1, "Trade canceled.")
check("a cancelled trade is not recorded", #log == count)

-- Changing the offer withdraws the acceptance, then both players accept.
trade.goldGiven = 250
fire(ACCEPT, 0, 0)
fire(ACCEPT, 0, 1)
fire(ACCEPT, 1, 1)
-- The trade window empties as it closes, before the game says it completed.
trade = { goldGiven = 0, goldReceived = 0, given = {}, received = {} }
fire(ACCEPT, 0, 0)
fire(INFO, 1, "Trade complete.")
local traded = log[count + 1] or {}
local gave, got = (traded.itemsGiven or {})[1] or {}, (traded.itemsReceived or {})[1] or {}
check("a completed trade is recorded as it stood at the last acceptance",
  #log == count + 1 and traded.kind == "trade" and traded.other == "Bob"
    and traded.goldGiven == 250 and traded.goldReceived == 0
    and gave.link == "[Linen Cloth]" and gave.count == 20 and got.link == "[Iron Bar]" and got.count == 3)
fire(INFO, 1, "Trade complete.")
check("a repeated completion message adds nothing", #log == count + 1)

-- An acceptance from a trade that was then cancelled, followed by a new trade.
trade = { partner = "Carol", goldGiven = 900, goldReceived = 0, given = {}, received = {} }
fire(ACCEPT, 1, 0)
fire("TRADE_SHOW")
fire(INFO, 1, "Trade complete.")
check("an offer from an earlier trade is not recorded for a new one", #log == count + 1)

printed = {}
SlashCmdList.AUCTIONRECEIPTS("1")
check("/ahr lists a trade",
  listed("traded with Bob: gave 20x [Linen Cloth], 0g 2s 50c; received 3x [Iron Bar], 0g 0s 0c"))

-- Mail with other players
count = #log
outgoing = { gold = 500, cod = 0, price = 530, items = { [3] = { link = "[Linen Cloth]", count = 20 } } }
SendMail("Bob", "Cloth", "Here you go")
check("a sent mail is not recorded until the game says it was sent", #log == count)
fire("MAIL_FAILED")
fire("MAIL_SEND_SUCCESS")
check("a mail the game refused to send is not recorded", #log == count)

SendMail("Bob", "Cloth", "Here you go")
fire("MAIL_SEND_SUCCESS")
local sent = log[count + 1] or {}
local attached = (sent.items or {})[1] or {}
check("a sent mail is recorded with who it went to, its gold, sending price and items",
  #log == count + 1 and sent.kind == "mailSent" and sent.other == "Bob" and sent.gold == 500
    and sent.cod == 0 and sent.sendPrice == 530 and attached.link == "[Linen Cloth]" and attached.count == 20)

count = #log
inbox = {
  { sender = "Bob", subject = "Thanks", money = 300, links = {} },
  { sender = "Carol", subject = "Your order", cod = 800, links = { "[Iron Bar]" } },
  {
    subject = "Auction successful: Tin Ore",
    invoice = { "seller", "Tin Ore", "Buyer", 1000 },
    money = 950,
    links = {},
  },
}
TakeInboxMoney(3)
fire("MAIL_SUCCESS")
check("gold taken from auction house mail is not recorded as player mail", #log == count)

TakeInboxMoney(1)
fire("MAIL_SUCCESS", 2589)
check("gold from a player's mail is not recorded on the answer to an item being taken", #log == count)
fire("MAIL_SUCCESS")
local collected = log[count + 1] or {}
check("gold collected from a player's mail is recorded with who sent it",
  #log == count + 1 and collected.kind == "mailCollected" and collected.other == "Bob" and collected.gold == 300)

TakeInboxItem(1, 1)
fire("MAIL_SUCCESS", 2589)
check("taking an item from a mail with no charge is not recorded", #log == count + 1)

TakeInboxItem(2, 1)
fire("MAIL_FAILED", 2841)
fire("MAIL_SUCCESS", 2841)
check("a charge the game refused is not recorded", #log == count + 1)

AutoLootMailItem(2)
fire("MAIL_SUCCESS", 2841)
local paid = log[count + 2] or {}
check("a charge paid to collect a player's mail is recorded with who was paid",
  #log == count + 2 and paid.kind == "codPaid" and paid.other == "Carol" and paid.cost == 800)

printed = {}
SlashCmdList.AUCTIONRECEIPTS("3")
check("/ahr lists a sent mail", listed("mailed Bob: 20x [Linen Cloth], 0g 5s 0c"))
check("/ahr lists gold collected from mail", listed("collected 0g 3s 0c from Bob's mail"))
check("/ahr lists a charge paid on mail", listed("paid Carol the 0g 8s 0c charge on a mail"))

-- A take is answered after the wait is over, and before the answer comes a
-- click is made that holds no take. Such a click forgets nothing.
count = #log
TakeInboxMoney(1)
wait(10)
TakeInboxMoney(3)
fire("MAIL_SUCCESS")
check("a take answered late is recorded though gold was taken from auction house mail before the answer",
  #log == count + 1 and (log[count + 1] or {}).other == "Bob" and (log[count + 1] or {}).gold == 300)

count = #log
TakeInboxMoney(1)
wait(6)
TakeInboxItem(3, 1)
fire("MAIL_SUCCESS")
check("a take answered late is recorded once though an item was taken from auction house mail before the answer",
  #log == count + 1 and (log[count + 1] or {}).kind == "mailCollected" and (log[count + 1] or {}).gold == 300)

-- The mailbox closes before the answer comes. The addon does not listen for
-- the closing, so this fails if a listener that forgets takes is put back.
count = #log
TakeInboxMoney(1)
wait(10)
fire("MAIL_CLOSED")
fire("MAIL_SUCCESS")
check("a take answered after the mailbox has closed is recorded",
  #log == count + 1 and (log[count + 1] or {}).other == "Bob" and (log[count + 1] or {}).gold == 300)

count = #log
TakeInboxMoney(1)
TakeInboxMoney(3)
fire("MAIL_SUCCESS")
check("a take still waiting for its answer is recorded though another mail is taken from straight after",
  #log == count + 1 and (log[count + 1] or {}).kind == "mailCollected")

TakeInboxItem(2, 1)
fire("MAIL_SUCCESS", 2841)
local charged = log[count + 2] or {}
check("a charge paid by taking the item from a player's mail is recorded with who was paid",
  #log == count + 2 and charged.kind == "codPaid" and charged.other == "Carol" and charged.cost == 800)

-- Two takes are made before the game answers the first.
count = #log
table.insert(inbox, { sender = "Dave", subject = "Rent", money = 450, links = {} })
TakeInboxMoney(1)
TakeInboxMoney(4)
TakeInboxItem(2, 1)
fire("MAIL_SUCCESS")
fire("MAIL_SUCCESS")
fire("MAIL_SUCCESS", 2841)
check("takes made before the first is answered are all recorded, in the order they were asked for",
  #log == count + 3 and (log[count + 1] or {}).other == "Bob" and (log[count + 2] or {}).other == "Dave"
    and (log[count + 3] or {}).kind == "codPaid")
fire("MAIL_SUCCESS")
check("an answer with no take left to settle records nothing", #log == count + 3)

-- A take is answered after the wait is over, with none asked for since. The
-- answer can only be its own.
count = #log
TakeInboxMoney(1)
wait(10)
fire("MAIL_SUCCESS")
check("a take of gold with none asked for after it is recorded however late its answer comes",
  #log == count + 1 and (log[count + 1] or {}).other == "Bob" and (log[count + 1] or {}).gold == 300)

count = #log
TakeInboxItem(2, 1)
wait(10)
fire("MAIL_SUCCESS", 2841)
check("a charge paid with none asked for after it is recorded however late its answer comes",
  #log == count + 1 and (log[count + 1] or {}).kind == "codPaid" and (log[count + 1] or {}).cost == 800)

-- The late answer to an item being taken cannot be for a take of gold.
count = #log
TakeInboxMoney(1)
wait(10)
fire("MAIL_SUCCESS", 2589)
fire("MAIL_SUCCESS")
check("a late answer to an item being taken does not forget a take of gold, which its own answer then records",
  #log == count + 1 and (log[count + 1] or {}).kind == "mailCollected" and (log[count + 1] or {}).other == "Bob")

-- The first take is never answered. The second is asked for before the wait
-- is over and answered after it.
count = #log
TakeInboxMoney(1)
wait(3)
TakeInboxMoney(4)
wait(3)
fire("MAIL_SUCCESS")
check("an answer settles the oldest take still inside the wait, not one left unanswered before it",
  #log == count + 1 and (log[count + 1] or {}).other == "Dave")
fire("MAIL_SUCCESS")
check("the take left unanswered is not recorded on a later answer", #log == count + 1)

-- Both takes are past the wait when an answer comes.
count = #log
TakeInboxMoney(1)
wait(3)
TakeInboxMoney(4)
wait(10)
fire("MAIL_SUCCESS")
fire("MAIL_SUCCESS")
check("with both takes past the wait an answer settles the newer one, and the older one is forgotten",
  #log == count + 1 and (log[count + 1] or {}).other == "Dave")

count = #log
TakeInboxItem(2, 1)
TakeInboxMoney(1)
fire("MAIL_FAILED", 2841)
fire("MAIL_SUCCESS")
check("a refusal forgets the oldest take, and the take after it is still recorded",
  #log == count + 1 and (log[count + 1] or {}).kind == "mailCollected" and (log[count + 1] or {}).other == "Bob")

count = #log
TakeInboxMoney(1)
TakeInboxItem(2, 1)
fire("MAIL_SUCCESS", 2841)
check("the answer to an item being taken passes over a take of gold and settles the charge asked for after it",
  #log == count + 1 and (log[count + 1] or {}).kind == "codPaid")
fire("MAIL_SUCCESS")
check("the take of gold passed over is still recorded on its own answer",
  #log == count + 2 and (log[count + 2] or {}).kind == "mailCollected")
fire("MAIL_SUCCESS", 2841)
check("a further answer to an item being taken then finds nothing to settle", #log == count + 2)

-- The same mail's gold or charge is asked for twice before the game answers,
-- as a second click gives.
count = #log
TakeInboxMoney(1)
TakeInboxMoney(1)
fire("MAIL_SUCCESS")
fire("MAIL_SUCCESS")
check("gold asked for twice from one mail before the answer is recorded once",
  #log == count + 1 and (log[count + 1] or {}).other == "Bob" and (log[count + 1] or {}).gold == 300)

count = #log
TakeInboxItem(2, 1)
AutoLootMailItem(2)
fire("MAIL_SUCCESS", 2841)
fire("MAIL_SUCCESS", 2841)
check("a charge asked for twice on one mail before the answer is recorded once",
  #log == count + 1 and (log[count + 1] or {}).kind == "codPaid" and (log[count + 1] or {}).cost == 800)

count = #log
TakeInboxMoney(1)
TakeInboxMoney(4)
TakeInboxMoney(1)
fire("MAIL_SUCCESS")
fire("MAIL_SUCCESS")
fire("MAIL_SUCCESS")
check("a take asked for again keeps its place in the order, ahead of a take asked for after it",
  #log == count + 2 and (log[count + 1] or {}).other == "Bob" and (log[count + 2] or {}).other == "Dave")

count = #log
TakeInboxMoney(1)
TakeInboxMoney(1)
fire("MAIL_FAILED")
fire("MAIL_SUCCESS")
check("a refusal of a take asked for twice leaves no spare to be recorded on a later answer", #log == count)

count = #log
TakeInboxMoney(1)
wait(3)
TakeInboxMoney(1)
wait(3)
fire("MAIL_SUCCESS")
check("a take asked for again is given the whole wait again, and is recorded once when answered inside it",
  #log == count + 1 and (log[count + 1] or {}).other == "Bob")
fire("MAIL_SUCCESS")
check("and nothing more is recorded on a further answer", #log == count + 1)

-- An answered mail leaves the inbox, and the mails after it move up one
-- place. A take is then asked for at the place where another still waits,
-- for a mail that reads the same as the one waiting.
count = #log
inbox = {
  { sender = "Bob", subject = "Thanks", money = 300, links = {} },
  { sender = "Dave", subject = "Rent", money = 450, links = {} },
  { sender = "Dave", subject = "Rent", money = 450, links = {} },
}
TakeInboxMoney(1)
TakeInboxMoney(2)
fire("MAIL_SUCCESS")
table.remove(inbox, 1)
TakeInboxMoney(2)
fire("MAIL_SUCCESS")
fire("MAIL_SUCCESS")
check("a take for a different mail that has moved into a waiting take's place does not replace it",
  #log == count + 3 and (log[count + 1] or {}).other == "Bob" and (log[count + 2] or {}).other == "Dave"
    and (log[count + 3] or {}).other == "Dave")

count = #log
inbox = { { sender = "Bob", subject = "Auction expired: Linen Cloth (20)", links = { "[Linen Cloth]" } } }
fire("MAIL_INBOX_UPDATE")
close_mail(1)
check("a player's mail with the subject of a returned auction is not recorded as one", #log == count)

-- Selling to a vendor
local SHOW = "PLAYER_INTERACTION_MANAGER_FRAME_SHOW"
local function stack(guid, name, amount, quality)
  return { guid = guid, name = name, link = "[" .. name .. "]", count = amount, quality = quality or 1 }
end
count = #log
sellPrices = { ["[Linen Cloth]"] = 13, ["[Broken Fang]"] = 5, ["[Hearthstone]"] = 0, ["[Worn Dagger]"] = 40 }
bags = { [0] = { stack("s1", "Linen Cloth", 20), stack("s2", "Broken Fang", 3, 0), stack("s3", "Hearthstone", 1) } }
worn = { [16] = stack("w1", "Worn Dagger", 1) }

C_Container.UseContainerItem(0, 1)
bags[0][1] = nil
fire("BAG_UPDATE", 0)
check("an item that leaves the bags away from a vendor is not recorded as sold", #log == count)

bags[0][1] = stack("s1", "Linen Cloth", 20)
fire(SHOW, MERCHANT)
C_Container.UseContainerItem(0, 1)
fire("BAG_UPDATE", 0)
check("a sale is not recorded while the item is still in the bags", #log == count)
bags[0][1] = nil
fire("BAG_UPDATE", 0)
local vendored = log[count + 1] or {}
check("an item sold to a vendor is recorded with its count and price",
  #log == count + 1 and vendored.kind == "vendorSell" and vendored.item == "Linen Cloth"
    and vendored.link == "[Linen Cloth]" and vendored.count == 20 and vendored.price == 260)
fire("MERCHANT_UPDATE")
check("a sale is recorded once", #log == count + 1)

C_Container.UseContainerItem(0, 3)
bags[0][3] = nil
fire("BAG_UPDATE", 0)
check("an item no vendor buys is not recorded as sold", #log == count + 1)

C_MerchantFrame.SellAllJunkItems()
bags[0][2] = nil
fire("MERCHANT_UPDATE")
local junk = log[count + 2] or {}
check("junk sold with the sell-all button is recorded",
  #log == count + 2 and junk.item == "Broken Fang" and junk.count == 3 and junk.price == 15)

-- Worn gear is picked up and dropped on the vendor's window.
cursor = ItemLocation:CreateFromEquipmentSlot(16)
PickupInventoryItem(16)
cursor = nil
PickupMerchantItem(0)
worn[16] = nil
fire("MERCHANT_UPDATE")
local dropped = log[count + 3] or {}
check("an item dropped on the vendor's window is recorded as sold",
  #log == count + 3 and dropped.item == "Worn Dagger" and dropped.count == 1 and dropped.price == 40)

-- A stack is picked up and destroyed, with nothing sold.
bags[0][1] = stack("s4", "Linen Cloth", 10)
cursor = ItemLocation:CreateFromBagAndSlot(0, 1)
next_frame()
cursor, bags[0][1] = nil, nil
next_frame()
fire("BAG_UPDATE", 0)
check("an item picked up and destroyed is not recorded as sold", #log == count + 3)

-- A stack is picked up and put back, then one of the vendor's items is
-- picked up, and the stack later leaves the bags.
bags[0][1] = stack("s5", "Linen Cloth", 10)
cursor = ItemLocation:CreateFromBagAndSlot(0, 1)
next_frame()
cursor = nil
next_frame()
PickupMerchantItem(1)
bags[0][1] = nil
fire("BAG_UPDATE", 0)
check("an item put down again is not taken for one being sold", #log == count + 3)

bags[0][1] = stack("s6", "Linen Cloth", 10)
cursor = ItemLocation:CreateFromBagAndSlot(0, 1)
next_frame()
cursor = nil
PickupMerchantItem(0)
bags[0][1].count = 4
fire("BAG_UPDATE", 0)
local part = log[count + 4] or {}
check("selling part of a stack is recorded at the part sold",
  #log == count + 4 and part.item == "Linen Cloth" and part.count == 6 and part.price == 78)

bags[0][2] = stack("s7", "Odd Trinket", 1)
C_Container.UseContainerItem(0, 2)
bags[0][2] = nil
fire("BAG_UPDATE", 0)
local unpriced = log[count + 5] or {}
check("an item the game has no price for yet is recorded as sold without one",
  #log == count + 5 and unpriced.item == "Odd Trinket" and unpriced.price == nil)

-- A stack is picked up with the mouse and sold by the game's own call for
-- selling what the cursor holds.
bags[0][2] = stack("s8", "Linen Cloth", 4)
cursor = ItemLocation:CreateFromBagAndSlot(0, 2)
next_frame()
cursor = nil
SellCursorItem()
bags[0][2] = nil
fire("BAG_UPDATE", 0)
local fromCursor = log[count + 6] or {}
check("an item sold by the game's call for selling what the cursor holds is recorded",
  #log == count + 6 and fromCursor.kind == "vendorSell" and fromCursor.count == 4 and fromCursor.price == 52)

-- An addon picks a stack up and sells it before a frame has passed, so only
-- the call that picked it up can have seen it on the cursor.
bags[0][2] = stack("s10", "Linen Cloth", 7)
cursor = ItemLocation:CreateFromBagAndSlot(0, 2)
C_Container.PickupContainerItem(0, 2)
cursor = nil
PickupMerchantItem(0)
bags[0][2] = nil
fire("BAG_UPDATE", 0)
local sameFrame = log[count + 7] or {}
check("an item picked up from the bags and sold within one frame is recorded",
  #log == count + 7 and sameFrame.kind == "vendorSell" and sameFrame.count == 7 and sameFrame.price == 91)

-- Buying from a vendor. Arrows come in batches of 200; thread is sold singly.
count = #log
bags, money = { [0] = {} }, 10000
vendor = {
  { name = "Sharp Arrow", link = "[Sharp Arrow]", price = 200, stackCount = 200, numAvailable = -1, maxStack = 200,
    costs = {} },
  { name = "Coarse Thread", link = "[Coarse Thread]", price = 25, stackCount = 1, numAvailable = -1, maxStack = 20,
    costs = {} },
  { name = "Rare Recipe", link = "[Rare Recipe]", price = 5000, stackCount = 1, numAvailable = 0, maxStack = 1,
    costs = {} },
  { name = "Honor Blade", link = "[Honor Blade]", price = 0, stackCount = 1, numAvailable = -1, maxStack = 1,
    costs = { { currency = "Honor", count = 30 } } },
}

BuyMerchantItem(1)
check("a purchase is not recorded until the items arrive", #log == count)
bags[0][1] = stack("b1", "Sharp Arrow", 200)
fire("BAG_UPDATE", 0)
local bought = log[count + 1] or {}
check("a purchase from a vendor is recorded with its count and price",
  #log == count + 1 and bought.kind == "vendorBuy" and bought.item == "Sharp Arrow"
    and bought.link == "[Sharp Arrow]" and bought.count == 200 and bought.price == 200 and bought.paidWith == nil)

BuyMerchantItem(2, 5)
bags[0][2] = stack("b2", "Coarse Thread", 5)
fire("BAG_UPDATE", 0)
local several = log[count + 2] or {}
check("several of an item bought at once are recorded at their total price",
  #log == count + 2 and several.count == 5 and several.price == 125)

-- Three purchases the game turns down. The items are put in the bags anyway
-- to show that nothing was waiting for them.
money = 100
BuyMerchantItem(1)
bags[0][3] = stack("b3", "Sharp Arrow", 200)
fire("BAG_UPDATE", 0)
check("a purchase the character cannot pay for is not recorded", #log == count + 2)
money = 10000
BuyMerchantItem(3)
bags[0][4] = stack("b4", "Rare Recipe", 1)
fire("BAG_UPDATE", 0)
check("a purchase of something sold out is not recorded", #log == count + 2)
BuyMerchantItem(2, 40)
bags[0][2].count = 45
fire("BAG_UPDATE", 0)
check("a purchase of more than one full stack is not recorded", #log == count + 2)

BuyMerchantItem(4)
bags[0][5] = stack("b5", "Honor Blade", 1)
fire("BAG_UPDATE", 0)
local blade = log[count + 3] or {}
local otherCost = (blade.paidWith or {})[1] or {}
check("a purchase paid for with something other than gold keeps what it cost",
  #log == count + 3 and blade.price == 0 and otherCost.currency == "Honor" and otherCost.count == 30)

BuyMerchantItem(2, 3)
BuyMerchantItem(2, 3)
bags[0][2].count = 48
fire("BAG_UPDATE", 0)
check("of two purchases of one item, only the one that has arrived is recorded", #log == count + 4)
bags[0][2].count = 51
fire("BAG_UPDATE", 0)
check("the second purchase is recorded when it arrives", #log == count + 5)

buyback = { { name = "Linen Cloth", link = "[Linen Cloth]", price = 260, count = 20 } }
BuybackItem(1)
bags[0][6] = stack("b6", "Linen Cloth", 20)
fire("BAG_UPDATE", 0)
local boughtBack = log[count + 6] or {}
check("an item bought back from a vendor is recorded with its count and price",
  #log == count + 6 and boughtBack.kind == "vendorBuyback" and boughtBack.item == "Linen Cloth"
    and boughtBack.count == 20 and boughtBack.price == 260)

BuyMerchantItem(1)
fire(HIDE, MERCHANT)
bags[0][7] = stack("b7", "Sharp Arrow", 200)
fire("BAG_UPDATE", 0)
check("a purchase still waiting when the vendor closes is not recorded", #log == count + 6)
check("nothing runs on every frame once the vendor closes", not any_updating())

printed = {}
SlashCmdList.AUCTIONRECEIPTS("13")
check("/ahr lists a sale to a vendor", listed("sold 20x [Linen Cloth] to a vendor for 0g 2s 60c"))
check("/ahr lists a purchase from a vendor", listed("bought 200x [Sharp Arrow] from a vendor for 0g 2s 0c"))
check("/ahr says when a purchase had other costs",
  listed("bought 1x [Honor Blade] from a vendor for 0g 0s 0c and other costs"))
check("/ahr lists a buyback", listed("bought back 20x [Linen Cloth] from a vendor for 0g 2s 60c"))

-- Requests a vendor turns down or never answers. Thread has the link and the
-- number the game gives an item, so its stacks in the bags can be told apart.
do
  local THREAD = "|cffffffff|Hitem:2320::::::::|h[Coarse Thread]|h|r"
  local HONOR = "|cffffffff|Hcurrency:1792|h[Honor]|h|r"
  local MARK = "|cffffffff|Hitem:20558::::::::|h[Mark of Honor]|h|r"
  local function thread(guid, amount)
    local made = stack(guid, "Coarse Thread", amount)
    made.link, made.id = THREAD, 2320
    return made
  end
  local start = #log
  bags, money = { [0] = {} }, 10000
  sellPrices = { [THREAD] = 2, ["[Linen Cloth]"] = 13 }
  vendor = {
    { name = "Coarse Thread", link = THREAD, price = 25, stackCount = 1, numAvailable = -1, maxStack = 20, costs = {} },
    { name = "Honor Blade", link = "[Honor Blade]", price = 0, stackCount = 1, numAvailable = -1, maxStack = 1,
      costs = { { currency = "Honor", link = HONOR, count = 30 } } },
    { name = "War Banner", link = "[War Banner]", price = 0, stackCount = 1, numAvailable = -1, maxStack = 1,
      costs = { { link = MARK, count = 3 } } },
  }
  fire(SHOW, MERCHANT)

  -- The game refuses the first request and answers the second.
  BuyMerchantItem(1, 1)
  BuyMerchantItem(1, 5)
  bags[0][1] = thread("t1", 5)
  fire("BAG_UPDATE", 0)
  local real = log[start + 1] or {}
  check("a refused purchase of one is not recorded in place of a real purchase of five",
    #log == start + 1 and real.count == 5 and real.price == 125)

  wait(10)
  BuyMerchantItem(1, 3)
  BuyMerchantItem(1, 3)
  bags[0][1].count = 11
  fire("BAG_UPDATE", 0)
  check("two purchases of one item that arrive together are both recorded",
    #log == start + 3 and (log[start + 2] or {}).count == 3 and (log[start + 3] or {}).count == 3)

  BuyMerchantItem(1, 2)
  wait(10)
  BuyMerchantItem(1, 3)
  bags[0][1].count = 14
  fire("BAG_UPDATE", 0)
  check("a purchase is recorded though an earlier one was never answered",
    #log == start + 4 and (log[start + 4] or {}).count == 3)
  bags[0][1].count = 16
  fire("BAG_UPDATE", 0)
  check("a purchase never answered is forgotten once a later one is asked for", #log == start + 4)

  BuyMerchantItem(1, 2)
  wait(10)
  bags[0][1].count = 18
  fire("BAG_UPDATE", 0)
  check("a purchase answered late, with nothing asked for since, is still recorded", #log == start + 5)

  -- Every slot is taken, and only the thread's own stack has room.
  for slot = 2, BAG_SLOTS do
    bags[0][slot] = stack("f" .. slot, "Rough Stone", 1)
  end
  BuyMerchantItem(1, 2)
  bags[0][1].count = 20
  fire("BAG_UPDATE", 0)
  check("a purchase that fits in a stack with room is recorded when no slot is empty", #log == start + 6)
  BuyMerchantItem(1, 1)
  bags[0][8] = thread("t2", 1)
  fire("BAG_UPDATE", 0)
  check("a purchase the bags have no room for is not held", #log == start + 6)

  -- The slot a sale is about to empty is room for a purchase.
  bags[0][8] = stack("f8", "Linen Cloth", 20)
  C_Container.UseContainerItem(0, 8)
  BuyMerchantItem(1, 4)
  bags[0][8] = thread("t3", 4)
  fire("BAG_UPDATE", 0)
  check("a purchase asked for while a sale is waiting is held though the bags are full",
    #log == start + 8 and (log[start + 7] or {}).kind == "vendorSell" and (log[start + 8] or {}).count == 4)

  currencyHeld[HONOR] = 10
  BuyMerchantItem(2)
  bags[0][2] = stack("h1", "Honor Blade", 1)
  bags[0][4] = stack("m1", "Mark of Honor", 2)
  bags[0][4].link = MARK
  BuyMerchantItem(3)
  bags[0][5] = stack("w1", "War Banner", 1)
  fire("BAG_UPDATE", 0)
  check("a purchase whose currency or item cost the character cannot pay is not held", #log == start + 8)
  currencyHeld[HONOR] = 40
  BuyMerchantItem(2)
  bags[0][3] = stack("h2", "Honor Blade", 1)
  bags[0][4].count = 3
  BuyMerchantItem(3)
  bags[0][6] = stack("w2", "War Banner", 1)
  fire("BAG_UPDATE", 0)
  check("a purchase whose currency or item cost the character can pay is recorded", #log == start + 10)

  -- The vendor does not take a stack, and one of it is used later.
  bags[0][7] = stack("s9", "Linen Cloth", 20)
  C_Container.UseContainerItem(0, 7)
  wait(10)
  bags[0][7].count = 19
  fire("BAG_UPDATE", 0)
  check("a sale the vendor never took is not recorded when the stack is used later", #log == start + 10)
  C_Container.UseContainerItem(0, 7)
  wait(3)
  bags[0][7] = nil
  fire("MERCHANT_UPDATE")
  local late = log[start + 11] or {}
  check("a sale answered within the wait is recorded", #log == start + 11 and late.count == 19 and late.price == 247)

  -- The vendor works through two sales, the second landing after the wait
  -- but soon after the first.
  bags[0][5], bags[0][6] = stack("j1", "Linen Cloth", 2), stack("j2", "Linen Cloth", 3)
  C_Container.UseContainerItem(0, 5)
  C_Container.UseContainerItem(0, 6)
  wait(4)
  bags[0][5] = nil
  fire("MERCHANT_UPDATE")
  wait(4)
  bags[0][6] = nil
  fire("MERCHANT_UPDATE")
  check("a sale the vendor takes soon after another is recorded though it was asked for long before",
    #log == start + 13)
  fire(HIDE, MERCHANT)
end

-- Refunds. The vendor's window is opened again.
count = #log
bags, worn = { [0] = {} }, {}
fire(SHOW, MERCHANT)
bags[0][1] = stack("r1", "Honor Blade", 1)
bags[0][1].paid = {
  money = 0,
  items = { { link = "[Mark of Honor]", count = 3 } },
  currencies = { { name = "Honor", count = 30 } },
}
C_Container.ContainerRefundItemPurchase(0, 1)
fire("BAG_UPDATE", 0)
check("a refund is not recorded while the item is still in the bags", #log == count)
bags[0][1] = nil
fire("BAG_UPDATE", 0)
local refund = log[count + 1] or {}
local back = refund.returned or {}
check("an item handed back for a refund is recorded with what the vendor gave back",
  #log == count + 1 and refund.kind == "vendorRefund" and refund.item == "Honor Blade" and refund.count == 1
    and refund.price == 0 and #back == 2 and back[1].link == "[Mark of Honor]" and back[1].count == 3
    and back[2].currency == "Honor" and back[2].count == 30)

-- The game leaves out the bag of a worn item.
worn[5] = stack("r2", "Fine Robe", 1)
worn[5].paid = { money = 5000, items = {}, currencies = {} }
C_Container.ContainerRefundItemPurchase(nil, 5, true)
worn[5] = nil
fire("MERCHANT_UPDATE")
local robe = log[count + 2] or {}
check("worn gear handed back for a refund is recorded with the gold returned",
  #log == count + 2 and robe.kind == "vendorRefund" and robe.item == "Fine Robe" and robe.price == 5000
    and robe.returned == nil)

bags[0][1] = stack("r3", "Linen Cloth", 5)
C_Container.ContainerRefundItemPurchase(0, 1)
bags[0][1] = nil
fire("BAG_UPDATE", 0)
check("an item that cannot be refunded is not recorded as refunded", #log == count + 2)
fire(HIDE, MERCHANT)

printed = {}
SlashCmdList.AUCTIONRECEIPTS("2")
check("/ahr lists a refund", listed("refunded 1x [Fine Robe] at a vendor for 0g 50s 0c"))
check("/ahr says when a refund gave back more than gold",
  listed("refunded 1x [Honor Blade] at a vendor for 0g 0s 0c and its other costs"))

-- Training. The two Fireball lessons share a name and differ by rank.
local TRAINER = Enum.PlayerInteractionType.Trainer
count = #log
money = 1000
trainer = {
  name = "Lyria",
  lessons = {
    { name = "Fireball", rank = "Rank 2", state = "available", cost = 100, skill = "Fire" },
    { name = "Fireball", rank = "Rank 3", state = "available", cost = 400, skill = "Fire" },
    { name = "Blink", state = "unavailable", cost = 200, skill = "Arcane" },
    { name = "Frost Armor", state = "available", cost = 150, skill = "Frost" },
    { name = "Conjure Water", state = "available", cost = 0, skill = "Arcane" },
    { name = "Arcane Missiles", state = "available", cost = 50, skill = "Arcane" },
  },
}
local lessons = trainer.lessons

BuyTrainerService(1)
lessons[1].state = "used"
fire("TRAINER_UPDATE")
next_frame()
check("a lesson is not recorded before the character's gold falls", #log == count)
money = 900
fire("PLAYER_MONEY")
local learned = log[count + 1] or {}
check("a lesson is recorded with its rank, skill, cost and trainer",
  #log == count + 1 and learned.kind == "training" and learned.item == "Fireball" and learned.rank == "Rank 2"
    and learned.skill == "Fire" and learned.cost == 100 and learned.trainer == "Lyria")

BuyTrainerService(2)
money = 500
fire("PLAYER_MONEY")
check("a lesson is not recorded while the trainer still offers it", #log == count + 1)
lessons[2].state = "used"
fire("TRAINER_UPDATE")
next_frame()
check("a lesson is recorded once it is paid for and no longer offered",
  #log == count + 2 and (log[count + 2] or {}).rank == "Rank 3")

BuyTrainerService(3)
lessons[3].state = "used"
money = 300
fire("PLAYER_MONEY")
check("a lesson the trainer was not offering is not recorded", #log == count + 2)

BuyTrainerService(4)
BuyTrainerService(4)
lessons[4].state = "used"
money = 150
fire("PLAYER_MONEY")
money = 0
fire("PLAYER_MONEY")
check("a lesson asked for twice is recorded once", #log == count + 3)

BuyTrainerService(5)
lessons[5].state = "used"
fire("TRAINER_UPDATE")
next_frame()
local free = log[count + 4] or {}
check("a free lesson is recorded once the trainer stops offering it",
  #log == count + 4 and free.item == "Conjure Water" and free.rank == nil and free.cost == 0)

money = 500
BuyTrainerService(6)
fire(HIDE, TRAINER)
lessons[6].state = "used"
money = 450
fire("PLAYER_MONEY")
check("a lesson still waiting when the trainer closes is not recorded", #log == count + 4)

printed = {}
SlashCmdList.AUCTIONRECEIPTS("4")
check("/ahr lists a lesson", listed("learned Fireball (Rank 2) from Lyria for 0g 1s 0c"))
check("/ahr lists a lesson that has no rank", listed("learned Conjure Water from Lyria for 0g 0s 0c"))

-- A trainer whose lessons come with no rank. Buying a lesson makes the next
-- one of the same name available.
do
  local start = #log
  money = 1000
  trainer = {
    name = "Lyria",
    lessons = {
      { name = "Frostbolt", state = "available", cost = 100, skill = "Frost" },
      { name = "Frostbolt", state = "unavailable", cost = 300, skill = "Frost" },
      { name = "Scorch", state = "available", cost = 50, skill = "Fire" },
      { name = "Scorch", state = "available", cost = 80, skill = "Fire" },
    },
  }
  BuyTrainerService(1)
  trainer.lessons[1].state, trainer.lessons[2].state = "used", "available"
  money = 900
  fire("PLAYER_MONEY")
  fire("TRAINER_UPDATE")
  next_frame()
  local learnt = log[start + 1] or {}
  check("a lesson with no rank is recorded though the trainer now offers the next one of that name",
    #log == start + 1 and learnt.item == "Frostbolt" and learnt.cost == 100 and learnt.rank == nil)

  BuyTrainerService(3)
  BuyTrainerService(4)
  trainer.lessons[3].state, trainer.lessons[4].state = "used", "used"
  money = 770
  fire("PLAYER_MONEY")
  check("two lessons of one name and no rank, asked for together, are both recorded",
    #log == start + 3 and (log[start + 2] or {}).cost == 50 and (log[start + 3] or {}).cost == 80)
  fire(HIDE, TRAINER)
end

-- Quests
local TURNED_IN, FACTION = "QUEST_TURNED_IN", "CHAT_MSG_COMBAT_FACTION_CHANGE"
count = #log
questTitles = { [101] = "A Fine Quest" }
fire(TURNED_IN, 101, 500, 250)
fire("QUEST_LOOT_RECEIVED", 101, "[Sturdy Belt]", 1)
fire("QUEST_CURRENCY_LOOT_RECEIVED", 101, 61, 3)
fire(FACTION, "Reputation with Stormwind increased by 250.")
check("a quest is not recorded while its rewards may still arrive", #log == count)
wait(2)
local quest = log[count + 1] or {}
local questItem, questCurrency = (quest.items or {})[1] or {}, (quest.currencies or {})[1] or {}
local questRep = (quest.reputation or {})[1] or {}
check("a quest is recorded with its name, experience, gold and items",
  #log == count + 1 and quest.kind == "quest" and quest.quest == "A Fine Quest" and quest.questID == 101
    and quest.xp == 500 and quest.gold == 250 and quest.cost == nil
    and questItem.link == "[Sturdy Belt]" and questItem.count == 1)
check("a quest keeps the currency and reputation it gave",
  questCurrency.currencyID == 61 and questCurrency.count == 3
    and questRep.faction == "Stormwind" and questRep.amount == 250)

fire("QUEST_LOOT_RECEIVED", 102, "[Old Boots]", 1)
fire(TURNED_IN, 102, 0, 0)
wait(2)
check("an item the game reports before the hand-in is kept",
  #log == count + 2 and ((log[count + 2].items or {})[1] or {}).link == "[Old Boots]")

fire(TURNED_IN, 103, 0, -500)
wait(2)
local paidQuest = log[count + 3] or {}
check("a quest that takes gold is recorded with what it cost",
  #log == count + 3 and paidQuest.cost == 500 and paidQuest.gold == nil)

fire(TURNED_IN, 104, 0, 0)
fire(FACTION, SECRET)
wait(2)
check("a quest that gave nothing and cost nothing is not recorded", #log == count + 3)

fire(FACTION, "Reputation with Ironforge decreased by 1,500.")
wait(1)
fire(TURNED_IN, 105, 0, 0)
wait(2)
local lost = ((log[count + 4] or {}).reputation or {})[1] or {}
check("reputation changed just before a hand-in is counted for it",
  #log == count + 4 and lost.faction == "Ironforge" and lost.amount == -1500)

fire(FACTION, "Reputation with Darnassus increased by 75.")
wait(5)
fire(TURNED_IN, 106, 0, 0)
wait(2)
check("reputation changed long before a hand-in is not counted for it", #log == count + 4)

-- Two quests handed in a second apart.
fire(TURNED_IN, 108, 10, 0)
fire(FACTION, "Reputation with Gnomeregan increased by 10.")
wait(1)
fire(TURNED_IN, 109, 10, 0)
fire(FACTION, "Your Account's reputation with Exodar increased by 20.")
wait(1)
local first = log[count + 5] or {}
check("reputation is put down to the quest handed in before it",
  #log == count + 5 and first.questID == 108 and #first.reputation == 1
    and first.reputation[1].faction == "Gnomeregan")
wait(1)
local second = log[count + 6] or {}
check("the next quest gets only its own reputation",
  #log == count + 6 and second.questID == 109 and #second.reputation == 1
    and second.reputation[1].faction == "Exodar" and second.reputation[1].amount == 20)

-- The same quest handed in twice, a second apart.
fire(TURNED_IN, 110, 5, 0)
wait(1)
fire(TURNED_IN, 110, 5, 0)
check("a quest handed in again records the earlier hand-in first", #log == count + 7)
wait(1)
check("the earlier hand-in's wait does not cut the later one short", #log == count + 7)
wait(1)
check("the later hand-in is recorded after its own wait", #log == count + 8)

fire(TURNED_IN, 111, 7, 0)
fire("PLAYER_LEAVING_WORLD")
check("a quest still waiting when the character leaves the world is recorded", #log == count + 9)
wait(2)
check("that quest is not recorded again when its wait ends", #log == count + 9)

printed = {}
SlashCmdList.AUCTIONRECEIPTS("9")
check("/ahr lists a quest", listed("handed in A Fine Quest for 1x [Sturdy Belt], 0g 2s 50c"))
check("/ahr lists a quest that took gold, by its number when its name has not loaded",
  listed("handed in quest 103, paying 0g 5s 0c"))

-- A reward the game reports after its quest was recorded, and the same quest
-- handed in again later.
do
  local start = #log
  fire(TURNED_IN, 120, 5, 0)
  wait(2)
  fire("QUEST_LOOT_RECEIVED", 120, "[Late Ring]", 1)
  fire("QUEST_CURRENCY_LOOT_RECEIVED", 120, 61, 2)
  wait(10)
  fire(TURNED_IN, 120, 5, 0)
  wait(2)
  local again = log[start + 2] or {}
  check("rewards reported after a quest was recorded are not given to a later hand-in of it",
    #log == start + 2 and #(again.items or { 1 }) == 0 and #(again.currencies or { 1 }) == 0)

  fire("QUEST_LOOT_RECEIVED", 121, "[Early Ring]", 1)
  wait(1)
  fire(TURNED_IN, 121, 0, 0)
  wait(2)
  check("a reward reported a second before the hand-in is kept",
    #log == start + 3 and ((log[start + 3].items or {})[1] or {}).link == "[Early Ring]")

  fire("QUEST_LOOT_RECEIVED", 122, "[Old Ring]", 1)
  wait(10)
  fire(TURNED_IN, 122, 0, 0)
  wait(2)
  check("a reward reported long before a quest's first hand-in is kept",
    #log == start + 4 and ((log[start + 4].items or {})[1] or {}).link == "[Old Ring]")

  -- That quest is handed in a second time, its reward reported a second before.
  fire("QUEST_LOOT_RECEIVED", 122, "[Second Ring]", 1)
  wait(1)
  fire(TURNED_IN, 122, 0, 0)
  wait(2)
  check("a reward reported a second before a later hand-in of the same quest is kept",
    #log == start + 5 and (((log[start + 5] or {}).items or {})[1] or {}).link == "[Second Ring]")
end

-- Loot. The ids are in the game's form: the sixth part of a creature's or an
-- object's id is the number of its kind.
local WOLF, BOAR = "Creature-0-1465-0-2105-448-000043F59F", "Creature-0-1465-0-2105-113-000043F5A0"
local HERB, CLAM = "GameObject-0-1465-0-2105-1618-000043F5A1", "Item-1465-0-4000000C1A2B3C4D"
local ITEM, MONEY, CURRENCY = Enum.LootSlotType.Item, Enum.LootSlotType.Money, Enum.LootSlotType.Currency
-- Taking all of a slot empties it.
local function take(slot)
  lootWindow[slot] = { slotType = Enum.LootSlotType.None, sources = {} }
  fire("LOOT_SLOT_CLEARED", slot)
end
count = #log
unitNames = { [WOLF] = "Gray Wolf", [BOAR] = "Rockhide Boar" }
lootWindow = {
  { slotType = MONEY, count = 120, sources = { WOLF, 120 } },
  { slotType = ITEM, link = "[Wolf Fang]", count = 2, sources = { WOLF, 2 } },
  { slotType = ITEM, link = "[Ruined Pelt]", count = 1, sources = { WOLF, 1 } },
}
fire("LOOT_READY", false)
take(1)
take(2)
check("loot is not recorded while the loot window is open", #log == count)
fire("LOOT_CLOSED")
local looted = log[count + 1] or {}
local fang = (looted.items or {})[1] or {}
check("loot is recorded with what it came from, its gold and the items taken",
  #log == count + 1 and looted.kind == "loot" and looted.source == "Gray Wolf" and looted.sourceType == "npc"
    and looted.sourceID == 448 and looted.gold == 120 and fang.link == "[Wolf Fang]" and fang.count == 2)
check("an item left in the loot window is not recorded", #(looted.items or {}) == 1)

lootWindow = { { slotType = ITEM, link = "[Ruined Pelt]", count = 1, sources = { WOLF, 1 } } }
fire("LOOT_READY", false)
fire("LOOT_CLOSED")
check("a loot window closed with nothing taken records nothing", #log == count + 1)

-- One window holding the loot of two creatures.
lootWindow = {
  { slotType = MONEY, count = 120, sources = { WOLF, 50, BOAR, 70 } },
  { slotType = ITEM, link = "[Boar Tusk]", count = 1, sources = { BOAR, 1 } },
}
fire("LOOT_READY", false)
take(1)
take(2)
fire("LOOT_CLOSED")
local fromWolf, fromBoar = log[count + 2] or {}, log[count + 3] or {}
check("loot from two creatures at once is recorded once for each",
  #log == count + 3 and fromWolf.source == "Gray Wolf" and fromWolf.gold == 50 and #fromWolf.items == 0
    and fromBoar.source == "Rockhide Boar" and fromBoar.gold == 70 and fromBoar.items[1].link == "[Boar Tusk]")

-- Someone else's casts come before and after the character's own.
fire("UNIT_SPELLCAST_SENT", "party1", "Locked Chest", "cast-1", 3365)
fire("UNIT_SPELLCAST_SENT", "player", "Peacebloom", "cast-2", 2366)
fire("UNIT_SPELLCAST_SENT", "party1", "Locked Chest", "cast-3", 3365)
lootWindow = { { slotType = ITEM, link = "[Peacebloom]", count = 2, sources = { HERB, 2 } } }
fire("LOOT_READY", false)
take(1)
fire("LOOT_CLOSED")
local picked = log[count + 4] or {}
check("loot from an object is named after what the character last cast a spell at",
  #log == count + 4 and picked.source == "Peacebloom" and picked.sourceType == "object" and picked.sourceID == 1618)

lootWindow = { { slotType = CURRENCY, currencyID = 61, count = 5, sources = { WOLF, 5 } } }
fire("LOOT_READY", false)
take(1)
fire("LOOT_CLOSED")
local tokens = ((log[count + 5] or {}).currencies or {})[1] or {}
check("a looted currency is recorded with its number and count",
  #log == count + 5 and tokens.currencyID == 61 and tokens.count == 5)

lootWindow = { { slotType = MONEY, count = 9, sources = { BOAR, 9 } } }
fire("LOOT_OPENED", false)
take(1)
fire("LOOT_CLOSED")
check("a loot window that opens without being announced first is still read",
  #log == count + 6 and log[count + 6].gold == 9)

-- A container in the bags that opens a loot window, and is used up by it.
bags = { [0] = { stack(CLAM, "Big-mouth Clam", 1) } }
lootWindow = { { slotType = ITEM, link = "[Clam Meat]", count = 1, sources = { CLAM, 1 } } }
fire("LOOT_READY", false)
take(1)
bags[0][1] = nil
fire("LOOT_CLOSED")
local fromClam = log[count + 7] or {}
check("loot from a container in the bags keeps the container's link",
  #log == count + 7 and fromClam.sourceType == "item" and fromClam.sourceLink == "[Big-mouth Clam]"
    and fromClam.source == nil)

local STRANGER = "Creature-0-1465-0-2105-999-000043F5A2"
lootWindow = {
  { slotType = MONEY, count = 30, sources = { STRANGER, 30 } },
  { slotType = ITEM, link = "[Odd Coin]", count = 1, sources = { SECRET, 1 } },
}
fire("LOOT_READY", false)
take(1)
take(2)
fire("LOOT_CLOSED")
local stranger, hidden = log[count + 8] or {}, log[count + 9] or {}
check("loot from a creature the game cannot name is recorded without a name",
  #log == count + 9 and stranger.source == nil and stranger.sourceType == "npc" and stranger.sourceID == 999
    and stranger.gold == 30)
check("loot whose source the game hides is still recorded",
  hidden.sourceType == nil and ((hidden.items or {})[1] or {}).link == "[Odd Coin]")

-- A container that hands over its contents with no loot window.
bags[0][2] = stack("c2", "Small Chest", 1)
bags[0][2].hasLoot = true
fire("ITEM_LOCKED", 0, 2)
fire("SHOW_LOOT_TOAST", "item", "[Shiny Pearl]", 1, 0, 0, false, 3)
fire("SHOW_LOOT_TOAST", "money", "", 250, 0, 0, false, 3)
fire("SHOW_LOOT_TOAST", "currency", "|Hcurrency:61:5|h[Token]|h", 5, 0, 0, false, 3)
fire("SHOW_LOOT_TOAST", "item", "[Raid Sword]", 1, 0, 0, false, 1)
fire("LOOT_CLOSED")
local chest = log[count + 10] or {}
check("a container that opens without a loot window is recorded from the game's loot notices",
  #log == count + 10 and chest.sourceType == "item" and chest.sourceLink == "[Small Chest]" and chest.gold == 250
    and #chest.items == 1 and chest.items[1].link == "[Shiny Pearl]" and chest.currencies[1].currencyID == 61)

-- A worn item is picked up, then the container is picked up and put down.
fire("ITEM_LOCKED", 16)
fire("ITEM_LOCKED", 0, 2)
fire("ITEM_UNLOCKED", 0, 2)
fire("SHOW_LOOT_TOAST", "money", "", 99, 0, 0, false, 3)
fire("LOOT_CLOSED")
check("a container put down without being opened records nothing", #log == count + 10)

printed = {}
SlashCmdList.AUCTIONRECEIPTS("10")
check("/ahr lists loot", listed("looted 2x [Wolf Fang], 0g 1s 20c from Gray Wolf"))
check("/ahr names a looted container by its link", listed("looted 1x [Clam Meat], 0g 0s 0c from [Big-mouth Clam]"))
check("/ahr says when the source of loot is not known", listed("looted 0g 0s 30c from an unknown source"))

-- The game reports a slot again after one creature's share of it was taken.
do
  local start = #log
  lootWindow = { { slotType = MONEY, count = 120, sources = { WOLF, 50, BOAR, 70 } } }
  fire("LOOT_READY", false)
  lootWindow[1] = { slotType = MONEY, count = 70, sources = { BOAR, 70 } }
  fire("LOOT_READY", false)
  take(1)
  fire("LOOT_CLOSED")
  local wolf, boar = log[start + 1] or {}, log[start + 2] or {}
  check("a share already taken from a slot is kept when the game reports the loot window again",
    #log == start + 2 and wolf.source == "Gray Wolf" and wolf.gold == 50 and boar.gold == 70)

  lootWindow = { { slotType = ITEM, link = "[Wolf Fang]", count = 3, sources = { WOLF, 2, BOAR, 1 } } }
  fire("LOOT_READY", false)
  lootWindow[1] = { slotType = ITEM, link = "[Wolf Fang]", count = 1, sources = { BOAR, 1 } }
  fire("LOOT_SLOT_CHANGED", 1)
  fire("LOOT_READY", false)
  lootWindow[1] = { slotType = Enum.LootSlotType.None, sources = {} }
  fire("LOOT_SLOT_CHANGED", 1)
  fire("LOOT_SLOT_CLEARED", 1)
  fire("LOOT_CLOSED")
  wolf, boar = log[start + 3] or {}, log[start + 4] or {}
  check("a share taken from a slot before the rest is recorded for the creature it came from",
    #log == start + 4 and #wolf.items == 1 and wolf.items[1].count == 2 and #boar.items == 1
      and boar.items[1].count == 1 and boar.source == "Rockhide Boar")

  -- A slot is empty when the window is first reported and filled in after.
  lootWindow = { { slotType = Enum.LootSlotType.None, sources = {} } }
  fire("LOOT_READY", false)
  lootWindow[1] = { slotType = ITEM, link = "[Wolf Fang]", count = 1, sources = { BOAR, 1 } }
  fire("LOOT_SLOT_CHANGED", 1)
  take(1)
  fire("LOOT_CLOSED")
  check("a slot the game fills in after the loot window is first reported is still recorded",
    #log == start + 5 and log[start + 5].source == "Rockhide Boar" and log[start + 5].items[1].count == 1)

  fire("LOOT_SLOT_CHANGED", 1)
  fire("LOOT_CLOSED")
  check("a change to a slot while no loot window is open records nothing", #log == start + 5)

  -- A new window is reported with no word that the last one closed.
  lootWindow = { { slotType = ITEM, link = "[Wolf Fang]", count = 2, sources = { WOLF, 2 } } }
  fire("LOOT_READY", false)
  lootWindow = { { slotType = ITEM, link = "[Wolf Fang]", count = 1, sources = { BOAR, 1 } } }
  fire("LOOT_READY", false)
  take(1)
  fire("LOOT_CLOSED")
  check("what was left in one loot window is not counted as taken from the next",
    #log == start + 6 and log[start + 6].source == "Rockhide Boar" and log[start + 6].items[1].count == 1)

  -- The same, where the slot holds a different item in the new window.
  lootWindow = { { slotType = ITEM, link = "[Wolf Fang]", count = 2, sources = { WOLF, 2 } } }
  fire("LOOT_READY", false)
  lootWindow = { { slotType = ITEM, link = "[Boar Tusk]", count = 1, sources = { BOAR, 1 } } }
  fire("LOOT_READY", false)
  take(1)
  fire("LOOT_CLOSED")
  local tusk = log[start + 7] or {}
  local tuskItems = tusk.items or {}
  check("a slot that holds a different item in the next loot window is recorded as that item",
    #log == start + 7 and tusk.source == "Rockhide Boar" and #tuskItems == 1
      and tuskItems[1].link == "[Boar Tusk]" and tuskItems[1].count == 1)
end

-- Amounts the game hides. Adding to one or comparing it raises an error.
do
  local start = #log
  lootWindow = {
    { slotType = ITEM, link = "[Wolf Fang]", count = 2, sources = { WOLF, SECRET } },
    { slotType = MONEY, count = 40, sources = { WOLF, 40 } },
  }
  fire("LOOT_READY", false)
  take(1)
  take(2)
  fire("LOOT_CLOSED")
  local wolf = log[start + 1] or {}
  check("a hidden amount does not stop the rest of the loot window being read",
    #log == start + 1 and wolf.gold == 40 and #(wolf.items or {}) == 1)
  check("a hidden amount is kept as the game gave it", ((wolf.items or {})[1] or {}).count == SECRET)

  lootWindow = { { slotType = MONEY, count = 9, sources = { BOAR, SECRET } } }
  fire("LOOT_READY", false)
  take(1)
  fire("LOOT_CLOSED")
  check("a hidden amount of coins is kept as the game gave it",
    #log == start + 2 and (log[start + 2] or {}).gold == SECRET)

  -- One creature's hidden share leaves the slot before the rest.
  lootWindow = { { slotType = ITEM, link = "[Wolf Fang]", count = 3, sources = { WOLF, SECRET, BOAR, 1 } } }
  fire("LOOT_READY", false)
  lootWindow[1] = { slotType = ITEM, link = "[Wolf Fang]", count = 1, sources = { BOAR, 1 } }
  fire("LOOT_SLOT_CHANGED", 1)
  fire("LOOT_READY", false)
  take(1)
  fire("LOOT_CLOSED")
  local wolfShare, boarShare = log[start + 3] or {}, log[start + 4] or {}
  check("a hidden share that leaves a slot before the rest is still recorded for what it came from",
    #log == start + 4 and wolfShare.source == "Gray Wolf" and ((wolfShare.items or {})[1] or {}).count == SECRET
      and boarShare.source == "Rockhide Boar" and ((boarShare.items or {})[1] or {}).count == 1)

  -- A new window is reported with no word that the last one closed.
  lootWindow = { { slotType = ITEM, link = "[Wolf Fang]", count = 2, sources = { WOLF, SECRET } } }
  fire("LOOT_READY", false)
  lootWindow = { { slotType = ITEM, link = "[Wolf Fang]", count = 1, sources = { BOAR, SECRET } } }
  fire("LOOT_READY", false)
  take(1)
  fire("LOOT_CLOSED")
  check("a hidden amount left in one loot window is not counted as taken from the next",
    #log == start + 5 and (log[start + 5] or {}).source == "Rockhide Boar")

  -- A client that cannot say what is hidden hides nothing.
  local hides = issecretvalue
  issecretvalue = nil
  lootWindow = { { slotType = ITEM, link = "[Peacebloom]", count = 2, sources = { HERB, 2 } } }
  fire("LOOT_READY", false)
  take(1)
  fire("LOOT_CLOSED")
  issecretvalue = hides
  check("what a slot's loot came from is read on a client that cannot say what is hidden",
    #log == start + 6 and (((log[start + 6] or {}).items or {})[1] or {}).count == 2)
  check("nothing failed while reading hidden amounts", #reported == 0)
end

-- WoW Tokens
count = #log
tokenPrices = { guaranteed = 9000000, market = 8800000 }
fire("TOKEN_BUY_CONFIRM_REQUIRED")
fire("TOKEN_BUY_RESULT", 2)
check("a token purchase the game turned down is not recorded", #log == count)
fire("TOKEN_BUY_RESULT", LE_TOKEN_RESULT_SUCCESS)
local token = log[count + 1] or {}
check("a token bought with no price guaranteed is recorded at the market price",
  #log == count + 1 and token.kind == "tokenBuy" and token.item == "WoW Token" and token.count == 1
    and token.price == 8800000)
fire("TOKEN_BUY_CONFIRM_REQUIRED")
tokenPrices.market = 9100000
fire("TOKEN_BUY_RESULT", LE_TOKEN_RESULT_SUCCESS)
local confirmed = log[count + 2] or {}
check("a token is recorded at the price the game guaranteed when it asked for confirmation",
  #log == count + 2 and confirmed.price == 9000000 and confirmed.link == "[WoW Token]")
printed = {}
SlashCmdList.AUCTIONRECEIPTS("1")
check("/ahr lists a token purchase", listed("bought 1x [WoW Token] for 900g 0s 0c"))

-- The game guarantees a price of nothing and has not loaded the token's item.
count = #log
tokenPrices = { guaranteed = 0, market = 9100000 }
fire("TOKEN_BUY_CONFIRM_REQUIRED")
tokenUnloaded = true
fire("TOKEN_BUY_RESULT", LE_TOKEN_RESULT_SUCCESS)
tokenUnloaded = false
local unloaded = log[count + 1] or {}
check("a guaranteed price of nothing is passed over for the market price", unloaded.price == 9100000)
check("a token the game has not loaded is recorded by name, with no link",
  #log == count + 1 and unloaded.item == "WoW Token" and unloaded.link == nil)

check("no failure but the one made on purpose was passed to the error handler", #reported == 0)

-- Adding up. A fresh load, with a record made by hand.
do
  local DAY = 86400
  local start = os.time({ year = 2026, month = 11, day = 20, hour = 12 })
  local function entry(kind, day, fields)
    fields.kind, fields.time, fields.faction = kind, start + day * DAY, "Alliance"
    fields.char, fields.ruleset = fields.char or "Tester", fields.ruleset or "PvE"
    return fields
  end
  load_addon({ records = {
    entry("post", 0, { item = "Linen Cloth", link = "[Linen Cloth]", count = 20, unitPrice = 1000, deposit = 150 }),
    entry("sell", 1, { item = "Linen Cloth", count = 20, price = 20000, deposit = 150, cut = 1000, other = "Buyer" }),
    entry("buy", 1, { item = "Copper Ore", link = "|cffffffff|Hitem:2770|h[Copper Ore]|h|r", count = 5, price = 500,
      other = "Seller" }),
    entry("buy", 2, { item = "Copper Ore", count = 10, price = 2000 }),
    entry("expired", 2, { item = "Linen Cloth", count = 20 }),
    entry("cancelled", 2, { item = "Linen Cloth", count = 10 }),
    entry("repair", 2, { cost = 300, char = "Alt" }),
    entry("quest", 3, { quest = "A Fine Quest", questID = 101, xp = 500, gold = 250,
      items = { { link = "[Sturdy Belt]", count = 1 } }, currencies = {}, reputation = {} }),
    entry("mailSent", 3, { other = 'Bo"b', gold = 500, cod = 0, sendPrice = 530, items = {} }),
    entry("trade", 3, { other = "Bob", goldGiven = 100, goldReceived = 40, itemsGiven = {}, itemsReceived = {} }),
    entry("outbid", 3, { item = "Silver Bar", count = 1, refund = 700 }),
    entry("sell", 3, { item = "Linen Cloth", count = 5, price = 600, deposit = 0, cut = 0, ruleset = "PvP" }),
  } })
  fire("ADDON_LOADED", ADDON)
  local saved = AuctionReceiptsDB.records
  check("a new load starts with no trade, trainer, mail being written or surname left by the checks before it",
    trade == nil and trainer == nil and outgoing == nil and surname == nil and UnitName("npc") == nil)

  local gained, spent = ns.Gold(saved[2])
  check("a sale counts as what it paid out: price and deposit, less the cut", gained == 19150 and spent == 0)
  gained, spent = ns.Gold(saved[1])
  check("posting an auction counts as spending its deposit", gained == 0 and spent == 150)
  gained, spent = ns.Gold(saved[9])
  check("a sent mail counts as spending its sending price", gained == 0 and spent == 530)
  gained, spent = ns.Gold({ kind = "mailSent", gold = 500, sendPrice = 30 })
  check("a sending price too small to include the gold sent has that gold added", gained == 0 and spent == 530)
  gained, spent = ns.Gold(saved[11])
  check("a returned bid counts as no gold either way", gained == 0 and spent == 0)

  local all, byCategory = ns.Totals(saved, ns.GROUPS[1])
  check("totals add up the gold gained and spent over every entry",
    all.gained == 20040 and all.spent == 3580 and all.count == 12)
  check("totals by category are listed in alphabetical order",
    #byCategory == 5 and byCategory[1].name == "Auction house" and byCategory[1].gained == 19750
      and byCategory[1].spent == 2650 and byCategory[1].count == 8 and byCategory[5].name == "Trades")
  local byChar = select(2, ns.Totals(saved, ns.GROUPS[2]))
  check("totals by character", #byChar == 2 and byChar[1].name == "Alt" and byChar[1].spent == 300)
  local byDay = select(2, ns.Totals(saved, ns.GROUPS[3]))
  check("totals by day are listed newest first",
    #byDay == 4 and byDay[1].name == "2026-11-23" and byDay[1].count == 5 and byDay[4].name == "2026-11-20")
  local byMonth = select(2, ns.Totals(saved, ns.GROUPS[4]))
  check("totals by month", #byMonth == 1 and byMonth[1].name == "2026-11" and byMonth[1].count == 12)
  local allByItem, byItem = ns.Totals(saved, ns.GROUPS[5])
  check("totals by item leave out entries that name no item, which still count in the total",
    #byItem == 3 and allByItem.count == 12 and allByItem.gained == 20040 and allByItem.spent == 3580)
  check("totals by item are listed with the biggest profit first and the biggest loss last",
    byItem[1].name == "Linen Cloth" and byItem[1].gained == 19750 and byItem[1].spent == 150
      and byItem[1].count == 5 and byItem[2].name == "Silver Bar" and byItem[3].name == "Copper Ore"
      and byItem[3].spent == 2500 and byItem[3].count == 2)
  local taught = select(2, ns.Totals({ { kind = "training", item = "Fireball", cost = 100 } }, ns.GROUPS[5]))
  check("a lesson from a trainer is not counted as an item", #taught == 0)

  check("entries can be picked by character", #ns.Select(saved, { char = "Alt" }) == 1)
  check("entries can be picked by category", #ns.Select(saved, { category = "Auction house" }) == 8)
  check("entries can be picked by words in their description, in any case",
    #ns.Select(saved, { text = "COPPER" }) == 2)
  check("entries can be picked by how recent they are", #ns.Select(saved, { since = start + 2 * DAY }) == 9)
  local chosen = ns.Select(saved, { category = "Auction house", since = start + 3 * DAY, text = "silver" })
  check("an entry must pass every part of a filter", #chosen == 1 and chosen[1].kind == "outbid")

  check("the game's colour and link codes are taken out of text",
    ns.Plain("|cffffffff|Hitem:2770|h[Copper Ore]|h|r") == "[Copper Ore]"
      and ns.Plain("|cnIQ2:|Hitem:1|h[Fine Robe]|h|r") == "[Fine Robe]")

  local stats = ns.ItemStats()
  local cloth, ore = stats["Linen Cloth"] or { sold = {} }, stats["Copper Ore"] or { sold = {}, bought = {} }
  check("an item's sales are counted, leaving out those under another ruleset",
    cloth.sold.count == 20 and cloth.sold.total == 20000 and cloth.sold.last == 1000 and cloth.failed == 30)
  check("an item's sale rate is the share of its finished auctions that sold", ns.SaleRate(cloth) == 0.4)
  check("an item's purchases are counted with the lowest, highest and latest price for one",
    ore.bought.count == 15 and ore.bought.total == 2500 and ore.bought.min == 100 and ore.bought.max == 200
      and ore.bought.last == 200)
  check("an item with no finished auctions has no sale rate", ns.SaleRate(ore) == nil)
  check("a returned bid is not counted as buying or selling", stats["Silver Bar"] == nil)

  local csv = ns.Csv(saved)
  local function within(text) return csv:find(text, 1, true) ~= nil end
  check("the CSV has a line of column names and a line for each entry",
    select(2, csv:gsub("\n", "\n")) == 12
      and within("time,character,ruleset,faction,category,kind,item,count,other,gained,spent,description\n"))
  check("a CSV line gives the entry's gold in copper and its description without the game's codes",
    within("2026-11-21 12:00:00,Tester,PvE,Alliance,Auction house,buy,Copper Ore,5,Seller,0,500,"
      .. "bought 5x [Copper Ore] for 0g 5s 0c"))
  check("a CSV value holding a comma is put in quotes",
    within('Quests,quest,,,,250,0,"handed in A Fine Quest for 1x [Sturdy Belt], 0g 2s 50c"'))
  check("a quote inside a CSV value is doubled", within('Mail,mailSent,,,"Bo""b",0,530,"mailed Bo""b: 0g 5s 0c"'))

  -- What the window shows. The clock is two hours past the last entry.
  time = function() return start + 3 * DAY + 7200 end
  local function report(choice)
    choice.period, choice.view = choice.period or ns.PERIODS[1], choice.view or ns.VIEWS[1]
    return ns.Report(saved, choice)
  end
  local summary, lines, shown = report({})
  check("the window sums up the entries it shows",
    summary == "12 entries. Gained 2g 0s 40c, spent 0g 35s 80c, profit 1g 64s 60c.")
  check("entries are listed newest first, with their time and character",
    #lines == 12 and #shown == 12 and lines[1] == "2026-11-23 12:00  Tester  sold 5x Linen Cloth for 0g 6s 0c"
      and lines[12]:find("posted 20x [Linen Cloth] at 0g 10s 0c each", 1, true) ~= nil)
  summary = report({ period = ns.PERIODS[5] })
  check("the window can be limited to the last 24 hours",
    summary == "5 entries. Gained 0g 8s 90c, spent 0g 6s 30c, profit 0g 2s 60c.")
  summary, lines = report({ period = ns.PERIODS[6] })
  check("a period with nothing in it shows no entries",
    summary == "0 entries. Gained 0g 0s 0c, spent 0g 0s 0c, profit 0g 0s 0c." and #lines == 0)
  summary = report({ char = "Alt" })
  check("a loss is shown as a loss",
    summary == "1 entry. Gained 0g 0s 0c, spent 0g 3s 0c, loss 0g 3s 0c.")
  check("the window can be limited by words", select(3, report({ text = "copper" }))[2].price == 2000)
  lines = select(2, report({ view = ns.VIEWS[2] }))
  check("totals are shown one line for each group",
    #lines == 5 and lines[1] == "Auction house: gained 1g 97s 50c, spent 0g 26s 50c, profit 1g 71s 0c (8 entries)"
      and lines[4] == "Repairs: gained 0g 0s 0c, spent 0g 3s 0c, loss 0g 3s 0c (1 entry)")
  lines = select(2, report({ view = ns.VIEWS[6] }))
  check("profit and loss are shown for each item",
    #lines == 3 and lines[1] == "Linen Cloth: gained 1g 97s 50c, spent 0g 1s 50c, profit 1g 96s 0c (5 entries)"
      and lines[3] == "Copper Ore: gained 0g 0s 0c, spent 0g 25s 0c, loss 0g 25s 0c (2 entries)")
  lines = select(2, report({ view = ns.VIEWS[7] }))
  check("auction items are shown with how many sold, came back and were bought, and the average price",
    #lines == 2 and lines[1] == "Copper Ore: bought 15 at 0g 1s 67c each"
      and lines[2] == "Linen Cloth: sold 25 at 0g 8s 24c each, 30 came back unsold, 45% sold")
  check("the views are entries, totals by each group, auction items and two charts",
    #ns.VIEWS == 9 and ns.VIEWS[3].name == "Totals by character" and ns.VIEWS[6].name == "Totals by item"
      and ns.VIEWS[7].name == "Auction items" and ns.VIEWS[8].chart == "net" and ns.VIEWS[9].chart == "running")
  local names = ns.Characters(saved)
  check("the characters in the record are listed in order",
    #names == 2 and names[1] == "Alt" and names[2] == "Tester")
  time = os.time

  check("every group of entries is recorded until it is switched off", ns.Option("record Loot"))
  check("the sale rate is left off item tooltips until it is switched on", not ns.Option("tooltip sale rate"))
  -- Item tooltips. Pointing at an item fills in its tooltip.
  local function hover(tooltip, item)
    tooltip.item, tooltip.lines = item, {}
    for _, call in ipairs(tooltipCalls) do
      if call.dataType == Enum.TooltipDataType.Item then
        call.fn(tooltip, {})
      end
    end
    return tooltip.lines
  end
  local tip = hover(GameTooltip, "Linen Cloth")
  check("an item's tooltip shows the last price one sold for", #tip == 1 and tip[1] == "Last sold: 0g 10s 0c")
  tip = hover(ItemRefTooltip, "Copper Ore")
  check("an item's tooltip shows the last price one was bought for",
    #tip == 1 and tip[1] == "Last bought: 0g 2s 0c")
  check("an item the record does not know gets no lines", #hover(GameTooltip, "Mystery Item") == 0)
  check("a tooltip that names no item gets no lines", #hover(GameTooltip, nil) == 0)
  check("a tooltip other than the game's main two is left alone", #hover(new_tooltip(), "Linen Cloth") == 0)
  for _, line in ipairs(ns.TOOLTIP_LINES) do
    ns.SetOption(line.option, true)
  end
  tip = hover(GameTooltip, "Linen Cloth")
  check("the sale rate and the range of sale prices can be switched on",
    #tip == 3 and tip[2] == "Sale rate: 40% (20 of 50 sold)"
      and tip[3] == "Sold for: 0g 10s 0c to 0g 10s 0c, average 0g 10s 0c")
  tip = hover(GameTooltip, "Copper Ore")
  check("the range of prices paid is shown with the average",
    #tip == 2 and tip[2] == "Bought for: 0g 1s 0c to 0g 2s 0c, average 0g 1s 67c")
  ns.SetOption("tooltip last sold", false)
  tip = hover(GameTooltip, "Linen Cloth")
  check("a tooltip line can be switched off", #tip == 2 and tip[1] == "Sale rate: 40% (20 of 50 sold)")

  -- The window. The clock is two hours past the last entry again.
  time = function() return start + 3 * DAY + 7200 end
  -- The frame of a kind made from a template. With text given, the one showing it.
  local function widget(kind, template, text)
    for _, made in ipairs(frames) do
      if made.kind == kind and made.template == template and (not text or made.text == text) then
        return made
      end
    end
  end
  local function click(text)
    run(widget("Button", "UIPanelButtonTemplate", text), "OnClick")
  end
  -- Clicks a button, then picks the entry with this text from the menu it opens.
  local function choose(buttonText, entryText)
    click(buttonText)
    for _, item in ipairs(menu) do
      if item.text == entryText then
        item.pick()
        return item
      end
    end
  end
  check("no window is made until it is asked for", named.AuctionReceiptsWindow == nil)
  SlashCmdList.AUCTIONRECEIPTS("")
  local window = named.AuctionReceiptsWindow
  local function summed() return named.AuctionReceiptsPanel.strings[1]:GetText() end
  local function row(index) return named.AuctionReceiptsPanel.strings[index + 1]:GetText() end
  check("/ahr opens the window", window.shown and window.TitleText:GetText() == "AuctionReceipts")
  check("the Escape key closes the window", UISpecialFrames[1] == "AuctionReceiptsWindow")
  check("the window opens on the entries of the last 30 days, newest first",
    summed() == "12 entries. Gained 2g 0s 40c, spent 0g 35s 80c, profit 1g 64s 60c."
      and row(1) == "2026-11-23 12:00  Tester  sold 5x Linen Cloth for 0g 6s 0c" and row(13) == "")

  local view = choose("Entries", "Totals by category")
  check("another view can be picked from a menu, which marks the one on show",
    view.isSelected() and not menu[1].isSelected() and row(6) == ""
      and row(1) == "Auction house: gained 1g 97s 50c, spent 0g 26s 50c, profit 1g 71s 0c (8 entries)")
  choose("Totals by category", "Entries")
  choose("All characters", "Alt")
  check("the window can be limited to one character",
    summed() == "1 entry. Gained 0g 0s 0c, spent 0g 3s 0c, loss 0g 3s 0c."
      and row(1) == "2026-11-22 12:00  Alt  repaired gear for 0g 3s 0c" and row(2) == "")
  choose("Alt", "All characters")
  choose("All categories", "Quests")
  check("the window can be limited to one category",
    row(1) == "2026-11-23 12:00  Tester  handed in A Fine Quest for 1x [Sturdy Belt], 0g 2s 50c" and row(2) == "")
  choose("Quests", "All categories")
  choose("Last 30 days", "Last 24 hours")
  check("the window can be limited to a period",
    summed() == "5 entries. Gained 0g 8s 90c, spent 0g 6s 30c, profit 0g 2s 60c.")
  choose("Last 24 hours", "All time")
  local search = widget("EditBox", "SearchBoxTemplate")
  search:SetText("copper")
  check("typing in the search box limits the window to entries with those words",
    row(1) == "2026-11-22 12:00  Tester  bought 10x Copper Ore for 0g 20s 0c" and row(3) == "")
  search:SetText("")

  for index = 1, 30 do
    table.insert(saved, entry("repair", 3, { cost = index }))
  end
  SlashCmdList.AUCTIONRECEIPTS("")
  check("/ahr closes the window when it is open", not window.shown)
  AuctionReceipts_OnAddonCompartmentClick()
  check("the game's list of addons opens the window, which then shows what has been recorded since",
    window.shown and row(1) == "2026-11-23 12:00  Tester  repaired gear for 0g 0s 30c")
  local list = widget("ScrollFrame", "FauxScrollFrameTemplate")
  run(list, "OnVerticalScroll", 5 * 16)
  check("scrolling moves the list by whole lines",
    row(1) == "2026-11-23 12:00  Tester  repaired gear for 0g 0s 25c")
  choose("Entries", "Totals by month")
  check("picking another view goes back to the top of the list",
    FauxScrollFrame_GetOffset(list) == 0 and row(1):find("2026-11: gained", 1, true) == 1)
  choose("Totals by month", "Entries")

  choose("All categories", "Quests")
  click("Export CSV")
  check("the export shows the entries on show as CSV",
    named.AuctionReceiptsExport.shown and widget("EditBox", nil):GetText() == ns.Csv({ saved[8] }))
  choose("Quests", "All categories")

  click("Options")
  local boxes = 0
  for _, item in ipairs(menu) do
    boxes = boxes + (item.kind == "checkbox" and 1 or 0)
  end
  check("the options menu has a box for each group of entries and each tooltip line", boxes == 15)
  local loot = choose("Options", "Loot")
  check("unticking a group in the options menu stops it being recorded",
    not ns.Option("record Loot") and not loot.isSelected())
  choose("Options", "Loot")
  check("ticking it again starts it being recorded", ns.Option("record Loot"))
  time = os.time

  local before = #saved
  ns.SetOption("record Repairs", false)
  ns.Record("repair", { cost = 5 })
  check("a group that is switched off is not recorded", #saved == before)
  ns.Record("flight", { to = "Ironforge", cost = 5 })
  check("the other groups are still recorded", #saved == before + 1)
  check("a choice is kept with the saved record", AuctionReceiptsDB.options["record Repairs"] == false)
  check("nothing failed while adding up", #reported == 0)
end

-- Keeping the record. A saved table with no list of entries, as an older
-- version or a hand edit could leave.
load_addon({ options = { ["record Loot"] = false } })
fire("ADDON_LOADED", ADDON)
ns.Guarded(ns.Record, "flight", { to = "Ironforge", cost = 5 })
check("a saved table with no list of entries is given one and keeps its choices",
  type(AuctionReceiptsDB.records) == "table" and #AuctionReceiptsDB.records == 1
    and AuctionReceiptsDB.options["record Loot"] == false and #reported == 0)

inbox = { { links = {} } }
fire("MAIL_INBOX_UPDATE")
close_mail(1)
check("a mail with no subject is passed over without a failure",
  #AuctionReceiptsDB.records == 1 and #reported == 0)

-- Something saved where the list of entries should be is not thrown away.
load_addon({ records = "not a list", setAside = { "kept earlier" }, trades = { "from 0.1.0" } })
fire("ADDON_LOADED", ADDON)
check("what is found in place of the list of entries is set aside, after anything set aside before",
  type(AuctionReceiptsDB.records) == "table" and #AuctionReceiptsDB.setAside == 2
    and AuctionReceiptsDB.setAside[1] == "kept earlier" and AuctionReceiptsDB.setAside[2] == "not a list")
check("a part of the saved table this version does not use is left as it was",
  AuctionReceiptsDB.trades[1] == "from 0.1.0")
load_addon("not a table")
fire("ADDON_LOADED", ADDON)
check("what is found in place of the saved table is set aside",
  #AuctionReceiptsDB.records == 0 and AuctionReceiptsDB.setAside[1] == "not a table")

-- Two characters with one name, on different realms.
do
  local twins = {
    { kind = "repair", time = 1764000000, char = "Tester", realm = "Realm", cost = 100 },
    { kind = "repair", time = 1764000001, char = "Tester", realm = "Other Realm", cost = 200 },
    { kind = "repair", time = 1764000002, char = "Tester", cost = 400 },
  }
  load_addon({ records = twins })
  fire("ADDON_LOADED", ADDON)
  local names = ns.Characters(twins)
  check("characters with one name on different realms are listed apart",
    #names == 3 and names[1] == "Tester" and names[2] == "Tester-Other Realm" and names[3] == "Tester-Realm")
  check("a character whose realm the game gave as empty is named without one",
    ns.Character({ char = "Tester", realm = "" }) == "Tester")
  local theirs = ns.Select(twins, { char = "Tester-Other Realm" })
  check("entries can be picked for one of them", #theirs == 1 and theirs[1].cost == 200)
  local byChar = select(2, ns.Totals(twins, ns.GROUPS[2]))
  check("totals by character keep them apart", #byChar == 3 and byChar[2].spent == 200)
  check("the game's picture codes are taken out of text",
    ns.Plain("|A:Professions-Icon-Quality-Tier2:20:20|a |T134400:16|t[Fine Robe]") == " [Fine Robe]")
  local gained, spent = ns.Gold({ kind = "mailSent" })
  check("a sent mail that lacks its gold and price counts as none", gained == 0 and spent == 0)

  local before = #twins
  ns.Guarded(ns.Record, "kindWithNoGroup", { note = "kept" })
  check("an entry of a kind with no group is recorded all the same",
    #twins == before + 1 and twins[#twins].kind == "kindWithNoGroup" and #reported == 0)
  -- The exact words for an entry of each kind: one with its fields, then one
  -- with none of them. Where the words cannot be made without the fields,
  -- the entry is shown as one that cannot be read.
  local function unread_kind(kind)
    return ("an entry this version cannot read (kind: %s)"):format(kind)
  end
  local cloth, belt = { { link = "[Linen Cloth]", count = 20 } }, { { link = "[Sturdy Belt]", count = 1 } }
  local worded = {
    buy = { { item = "Copper Ore", link = "[Copper Ore]", count = 5, price = 12345 },
      "bought 5x [Copper Ore] for 1g 23s 45c", "bought 1x unknown item for an unknown amount" },
    sell = { { item = "Linen Cloth", count = 20, price = 20000 },
      "sold 20x Linen Cloth for 2g 0s 0c", "sold 1x unknown item for an unknown amount" },
    post = { { item = "Iron Bar", count = 3, unitBid = 400, unitPrice = 500 },
      "posted 3x Iron Bar at 0g 5s 0c each", "posted 1x unknown item at an unknown amount each" },
    expired = { { item = "Linen Cloth", count = 20 }, "20x Linen Cloth expired unsold",
      "1x unknown item expired unsold" },
    cancelled = { { item = "Rough Stone", count = 2 }, "2x Rough Stone cancelled", "1x unknown item cancelled" },
    outbid = { { item = "Silver Bar", count = 1, refund = 700 },
      "outbid on 1x Silver Bar, 0g 7s 0c returned", "outbid on 1x unknown item, an unknown amount returned" },
    tokenBuy = { { item = "WoW Token", link = "[WoW Token]", count = 1, price = 9000000 },
      "bought 1x [WoW Token] for 900g 0s 0c", "bought 1x unknown item for an unknown amount" },
    vendorSell = { { item = "Linen Cloth", count = 20, price = 260 },
      "sold 20x Linen Cloth to a vendor for 0g 2s 60c", "sold 1x unknown item to a vendor for an unknown amount" },
    vendorBuy = { { item = "Honor Blade", count = 1, price = 0, paidWith = { { currency = "Honor", count = 30 } } },
      "bought 1x Honor Blade from a vendor for 0g 0s 0c and other costs",
      "bought 1x unknown item from a vendor for an unknown amount" },
    vendorBuyback = { { item = "Linen Cloth", count = 20, price = 260 },
      "bought back 20x Linen Cloth from a vendor for 0g 2s 60c",
      "bought back 1x unknown item from a vendor for an unknown amount" },
    vendorRefund = { { item = "Fine Robe", count = 1, price = 5000, returned = { { currency = "Honor", count = 30 } } },
      "refunded 1x Fine Robe at a vendor for 0g 50s 0c and its other costs",
      "refunded 1x unknown item at a vendor for an unknown amount" },
    flight = { { from = "Stormwind", to = "Ironforge", cost = 110 },
      "flew from Stormwind to Ironforge for 0g 1s 10c", unread_kind("flight") },
    repair = { { cost = 300 }, "repaired gear for 0g 3s 0c", "repaired gear for an unknown amount" },
    training = { { item = "Fireball", rank = "Rank 2", trainer = "Lyria", cost = 100 },
      "learned Fireball (Rank 2) from Lyria for 0g 1s 0c", unread_kind("training") },
    quest = { { quest = "A Fine Quest", questID = 101, gold = 250, items = belt },
      "handed in A Fine Quest for 1x [Sturdy Belt], 0g 2s 50c", unread_kind("quest") },
    loot = { { source = "Gray Wolf", gold = 120, items = { { link = "[Wolf Fang]", count = 2 } } },
      "looted 2x [Wolf Fang], 0g 1s 20c from Gray Wolf", unread_kind("loot") },
    mailSent = { { other = "Bob", gold = 500, items = cloth }, "mailed Bob: 20x [Linen Cloth], 0g 5s 0c",
      unread_kind("mailSent") },
    mailCollected = { { other = "Bob", gold = 300 }, "collected 0g 3s 0c from Bob's mail",
      "collected an unknown amount from an unknown player's mail" },
    codPaid = { { other = "Carol", cost = 800 }, "paid Carol the 0g 8s 0c charge on a mail",
      "paid an unknown player the an unknown amount charge on a mail" },
    trade = { { other = "Bob", goldGiven = 250, goldReceived = 0, itemsGiven = cloth,
      itemsReceived = { { link = "[Iron Bar]", count = 3 } } },
      "traded with Bob: gave 20x [Linen Cloth], 0g 2s 50c; received 3x [Iron Bar], 0g 0s 0c", unread_kind("trade") },
  }
  local kinds, known = {}, 0
  for kind in pairs(ns.CATEGORY) do
    table.insert(kinds, kind)
    known = known + (worded[kind] and 1 or 0)
  end
  table.sort(kinds)
  check("there are twenty kinds of entry, each with the words it is expected to be put into",
    #kinds == 20 and known == 20)
  for _, kind in ipairs(kinds) do
    local entry, full, bare = unpack(worded[kind] or { {} })
    entry.kind = kind
    check(("an entry of the kind %s is put into the exact words expected"):format(kind),
      ns.Describe(entry) == full)
    check(("an entry of the kind %s that lacks its fields is put into the exact words expected"):format(kind),
      ns.Describe({ kind = kind }) == bare)
  end
  check("an entry of a kind this version does not know says so and names the kind",
    ns.Describe({ kind = "futureKind" }) == unread_kind("futureKind") and ns.Describe({}) == unread_kind("nil"))
end

-- Entries this version cannot read are kept as they are and still shown.
do
  local odd = {
    { kind = "futureKind", time = 1764000000, char = "Tester", note = "kept" },
    { kind = "trade", time = 1764000001, char = "Tester" },
    { note = "nothing else" },
    { kind = "sell", time = 1764000002, char = "Tester", item = "Linen Cloth" },
    { kind = "repair", time = 1764000003, char = "Tester", cost = 300 },
  }
  local copies = {}
  for index, row in ipairs(odd) do
    copies[index] = {}
    for key, value in pairs(row) do
      copies[index][key] = value
    end
  end
  load_addon({ records = odd })
  fire("ADDON_LOADED", ADDON)

  local choice = { period = ns.PERIODS[1], view = ns.VIEWS[1] }
  local ok, summary, lines = pcall(ns.Report, odd, choice)
  check("entries that cannot be read are still listed and counted",
    ok and #lines == 5 and summary:find("5 entries", 1, true) == 1
      and summary:find("spent 0g 3s 0c", 1, true) ~= nil)
  check("an entry that cannot be read says so and names its kind",
    ok and lines[5]:find("futureKind", 1, true) ~= nil)
  local every = true
  for _, view in ipairs(ns.VIEWS) do
    choice.view = view
    every = every and pcall(ns.Report, odd, choice)
  end
  check("every view can be shown over entries that cannot be read", every)
  choice.view, choice.text = ns.VIEWS[1], "repaired"
  ok, summary = pcall(ns.Report, odd, choice)
  check("a search passes over entries that cannot be read", ok and summary:find("1 entry", 1, true) == 1)
  local csvOk, csv = pcall(ns.Csv, odd)
  check("the CSV has a line for each entry that cannot be read",
    csvOk and select(2, csv:gsub("\n", "\n")) == 5)
  check("the tally for tooltips passes over entries that cannot be read", (pcall(ns.ItemStats)))
  check("the list of characters passes over an entry with none", (pcall(ns.Characters, odd)))
  printed = {}
  check("/ahr lists entries that cannot be read",
    pcall(SlashCmdList.AUCTIONRECEIPTS, "10") and #printed == 6)
  check("the window opens over entries that cannot be read",
    pcall(SlashCmdList.AUCTIONRECEIPTS, "") and named.AuctionReceiptsWindow ~= nil
      and named.AuctionReceiptsWindow.shown == true)

  local same = #odd == #copies
  for index, row in ipairs(copies) do
    for key, value in pairs(row) do
      same = same and odd[index][key] == value
    end
    for key in pairs(odd[index]) do
      same = same and row[key] ~= nil
    end
  end
  check("showing the record changes nothing in it", same)
  check("nothing failed while showing entries that cannot be read", #reported == 0)
end


-- Months kept as packed text. From here the addon is given the stand-in for
-- the game's packing functions.
packing.on = true
-- What the game would load after saving: the saved table written out as Lua
-- and read back, so nothing is shared with the table the addon was using.
local function saved_again(saved)
  return assert(loadstring("return " .. written(saved)))()
end
local function noon(year, month, day)
  return os.time({ year = year, month = month, day = day, hour = 12 })
end
-- Whether two values are the same all the way down: every key of each table
-- is in the other, under a value that is the same.
local function same_values(a, b)
  if type(a) ~= "table" or type(b) ~= "table" then
    return a == b
  end
  for key, value in pairs(a) do
    if not same_values(value, b[key]) then
      return false
    end
  end
  for key in pairs(b) do
    if a[key] == nil then
      return false
    end
  end
  return true
end

do
  load_addon({ options = {}, records = {
    { kind = "repair", time = noon(2026, 9, 3), char = "Tester", realm = "Realm", cost = 100 },
    { kind = "repair", time = noon(2026, 10, 5), char = "Tester", realm = "Realm", cost = 200 },
    { kind = "buy", time = noon(2026, 10, 9), char = "Tester", realm = "Realm", item = "Copper Ore", count = 5,
      price = 500, link = "|cffffffff|Hitem:2770|h[Copper Ore]|h|r", ruleset = "PvE" },
    { kind = "futureKind", note = "kept" },
  } })
  fire("ADDON_LOADED", ADDON)
  local db = AuctionReceiptsDB
  check("at load, the entries in the plain list are packed into a text for each month",
    #db.records == 0 and type(db.months["2026-09"]) == "string" and type(db.months["2026-10"]) == "string"
      and type(db.months.undated) == "string")
  local everything = ns.Records()
  check("every entry is still in the record: those with no time first, then the oldest month first",
    #everything == 4 and everything[1].note == "kept" and everything[2].cost == 100
      and everything[4].item == "Copper Ore")
  printed = {}
  SlashCmdList.AUCTIONRECEIPTS("1")
  check("/ahr 1 lists the latest entry with a time, not one with none",
    #printed == 2 and listed("bought 5x"))
  ns.Record("repair", { cost = 300 })
  check("a new entry waits in the plain list and is part of the record at once",
    #db.records == 1 and #ns.Records() == 5 and db.records[1].cost == 300)
  check("item tooltips count entries kept as packed text",
    (ns.ItemStats()["Copper Ore"] or { bought = {} }).bought.count == 5)

  load_addon(saved_again(db))
  fire("ADDON_LOADED", ADDON)
  db = AuctionReceiptsDB
  local found = false
  for _, record in ipairs(ns.Records()) do
    found = found or record.cost == 300
  end
  check("after a reload the waiting entry has joined its month and nothing is lost",
    #db.records == 0 and #ns.Records() == 5 and found and #reported == 0)

  local damaged = saved_again(db)
  damaged.months["2026-09"] = "not packed text"
  table.insert(damaged.records, { kind = "repair", time = noon(2026, 9, 20), char = "Tester", cost = 7 })
  load_addon(damaged)
  fire("ADDON_LOADED", ADDON)
  db = AuctionReceiptsDB
  check("a month's text that cannot be read is left as it is and reported",
    db.months["2026-09"] == "not packed text" and raised("the entries saved for 2026-09 could not be read"))
  check("a new entry for that month is kept beside it, and the other months are still read",
    type(db.months["2026-09.2"]) == "string" and #db.records == 0 and #ns.Records() == 5)

  packing.fails = true
  load_addon({ records = { { kind = "repair", time = noon(2026, 9, 3), char = "Tester", cost = 100 } } })
  fire("ADDON_LOADED", ADDON)
  check("entries that cannot be packed stay in the plain list and are reported",
    #AuctionReceiptsDB.records == 1 and next(AuctionReceiptsDB.months) == nil and #ns.Records() == 1
      and raised("1 entries could not be packed and stay in the plain list"))
  packing.fails = false

  load_addon({ records = {}, months = "not a table" })
  fire("ADDON_LOADED", ADDON)
  check("what is found in place of the months is set aside",
    type(AuctionReceiptsDB.months) == "table" and AuctionReceiptsDB.setAside[1] == "not a table")
end

-- Packing that does not give back what it was given. The stand-in drops the
-- cost from every entry it reads, as a fault in the game's packing could.
do
  local function mended(month, day, cost)
    return { kind = "repair", time = noon(2026, month, day), char = "Tester", cost = cost }
  end
  load_addon({ options = {}, records = { mended(9, 3, 100), mended(9, 4, 150), mended(10, 5, 200) } })
  fire("ADDON_LOADED", ADDON)
  local db = AuctionReceiptsDB
  local sound = saved_again(db)

  -- The packing goes wrong while the game is running.
  packing.drops = "cost"
  local gone, month = ns.Delete({ ns.Records()[1] })
  check("a delete changes nothing when the month left over does not read back the same",
    gone == nil and month == "2026-09" and same_values(db.months, sound.months) and #ns.Records() == 3)

  -- It is still wrong at the next load, with two new entries waiting.
  local reloaded = saved_again(sound)
  table.insert(reloaded.records, mended(9, 20, 7))
  table.insert(reloaded.records, mended(11, 2, 9))
  local waiting = saved_again(reloaded.records)
  load_addon(reloaded)
  fire("ADDON_LOADED", ADDON)
  db = AuctionReceiptsDB
  check("entries whose packed text does not read back the same stay in the plain list as they were",
    same_values(db.records, waiting) and raised("2 entries could not be packed and stay in the plain list"))
  check("no month's text is changed or added when what was packed does not read back the same",
    same_values(db.months, sound.months))
  packing.drops = nil

  load_addon(saved_again(db))
  fire("ADDON_LOADED", ADDON)
  local total = 0
  for _, record in ipairs(ns.Records()) do
    total = total + (record.cost or 0)
  end
  check("once packing works again every entry is still there with its cost, and the waiting ones are packed",
    #ns.Records() == 5 and total == 466 and #AuctionReceiptsDB.records == 0 and #reported == 0)
end
-- Entries of shapes the checks above do not pack: lists inside an entry, a
-- price that is not a whole number, the largest whole number the game keeps
-- exactly, and a month of nine thousand entries, which is more than Lua can
-- hand over as separate values in one call. All of it is made up.
do
  local function at(month, day, seconds)
    return noon(2026, month, day) + seconds
  end
  local fixtures = {
    { kind = "quest", time = at(3, 2, 0), char = "Tester", quest = "A Fine Quest", questID = 101, xp = 500,
      gold = 250, items = { { link = "[Sturdy Belt]", count = 1 }, { link = "[Old Boots]", count = 2 } },
      currencies = { { currencyID = 61, count = 3 } }, reputation = { { faction = "Stormwind", amount = -250 } } },
    { kind = "trade", time = at(3, 2, 1), char = "Tester", other = "Bob", goldGiven = 250, goldReceived = 0,
      itemsGiven = { { link = "[Linen Cloth]", count = 20 }, { link = "[Iron Bar]", count = 3 } },
      itemsReceived = {} },
    { kind = "buy", time = at(3, 2, 2), char = "Tester", item = "Copper Ore", count = 3, price = 1234.5 },
    { kind = "sell", time = at(3, 2, 3), char = "Tester", item = "Tin Ore", count = 7, price = 0.1 },
    { kind = "sell", time = at(3, 2, 4), char = "Tester", item = "Gold Bar", count = 1, price = 9007199254740991 },
  }
  local SPECIAL, MANY = #fixtures, 9000
  for index = 1, MANY do
    table.insert(fixtures, { kind = "repair", time = at(4, 1, index), char = "Tester", cost = index })
  end
  local expected = saved_again(fixtures)
  load_addon({ options = {}, records = fixtures })
  fire("ADDON_LOADED", ADDON)
  local db = AuctionReceiptsDB
  check("entries of every such shape are packed at load, leaving nothing in the plain list",
    #db.records == 0 and type(db.months["2026-03"]) == "string" and type(db.months["2026-04"]) == "string"
      and same_values(ns.Records(), expected))
  local texts = saved_again(db.months)

  load_addon(saved_again(db))
  fire("ADDON_LOADED", ADDON)
  local loaded = ns.Records()
  local handedIn, swap = loaded[1] or {}, loaded[2] or {}
  check("an entry's lists of items, currencies and reputation come back the same after a save and a second load",
    same_values(handedIn, expected[1]) and #(handedIn.items or {}) == 2 and handedIn.reputation[1].amount == -250)
  check("both sides of a trade come back the same, the empty side still an empty list",
    same_values(swap, expected[2]) and #(swap.itemsGiven or {}) == 2 and next(swap.itemsReceived or { 1 }) == nil)
  check("a price that is not a whole number comes back exactly",
    (loaded[3] or {}).price == 1234.5 and (loaded[4] or {}).price == 0.1)
  check("a very large whole number comes back exactly", (loaded[5] or {}).price == 9007199254740991)
  local whole = #loaded == SPECIAL + MANY
  for index = 1, MANY do
    whole = whole and (loaded[SPECIAL + index] or {}).cost == index
  end
  check("a month of nine thousand entries comes back whole and in order", whole)
  check("a second load with nothing new leaves each month's text as it was",
    same_values(AuctionReceiptsDB.months, texts) and #AuctionReceiptsDB.records == 0 and #reported == 0)

  -- One more entry is recorded for the big month, and joins it at the next load.
  time = function() return at(4, 20, 0) end
  ns.Record("repair", { cost = 5 })
  load_addon(saved_again(AuctionReceiptsDB))
  fire("ADDON_LOADED", ADDON)
  loaded = ns.Records()
  whole = #loaded == SPECIAL + MANY + 1 and (loaded[#loaded] or {}).cost == 5
  for index = 1, MANY do
    whole = whole and (loaded[SPECIAL + index] or {}).cost == index
  end
  check("a new entry joins a month of that size at the next load, and every entry of the month is still there",
    whole and #AuctionReceiptsDB.records == 0 and #reported == 0)
end
-- A delete that touches two months when the text of one cannot be made. The
-- stand-in refuses to pack any list holding an entry for Marked Ore, and
-- only the chosen month holds those. Each month takes its turn to fail, so
-- that a delete working through the months one at a time is caught whichever
-- of the two it reaches first.
do
  local MARKED = "Marked Ore"
  local function purchase(month, day, item)
    return { kind = "buy", time = noon(2026, month, day), char = "Tester", item = item, count = 1, price = 100 }
  end
  for _, months in ipairs({ { failing = 10, other = 9 }, { failing = 9, other = 10 } }) do
    local failing = ("2026-%02d"):format(months.failing)
    load_addon({ options = {}, records = {
      purchase(months.other, 3, "Tin Ore"), purchase(months.other, 4, "Tin Ore"),
      purchase(months.failing, 5, MARKED), purchase(months.failing, 6, MARKED),
    } })
    fire("ADDON_LOADED", ADDON)
    local db = AuctionReceiptsDB
    time = function() return noon(2026, months.failing, 20) end
    ns.Record("buy", { item = MARKED, count = 1, price = 300 })
    local before, everything = saved_again(db), saved_again(ns.Records())
    local all = ns.Records()
    local going = {}
    for _, record in ipairs(all) do
      -- One entry from each month's text and the one waiting in the plain list.
      if record.time == noon(2026, months.other, 3) or record.time == noon(2026, months.failing, 5)
        or record.price == 300 then
        table.insert(going, record)
      end
    end

    packing.failsWith = MARKED
    local gone, month = ns.Delete(going)
    check(("a delete of three entries across two months gives up and names %s, whose text cannot be made")
      :format(failing), #going == 3 and gone == nil and month == failing)
    check(("with %s failing, both months' texts and the plain list are as they were"):format(failing),
      same_values(db.months, before.months) and same_values(db.records, before.records)
        and same_values(ns.Records(), everything))

    load_addon(saved_again(db))
    fire("ADDON_LOADED", ADDON)
    check(("with %s failing, nothing has gone after a second load either"):format(failing),
      same_values(AuctionReceiptsDB.months, before.months)
        and same_values(AuctionReceiptsDB.records, before.records) and same_values(ns.Records(), everything)
        and raised("1 entries could not be packed and stay in the plain list"))
    packing.failsWith = nil
  end
end

-- Deleting. The window shows what would go, and nothing goes until the
-- question is answered.
do
  local function entry(kind, month, day, fields)
    fields.kind, fields.time, fields.char, fields.realm = kind, noon(2026, month, day), "Tester", "Realm"
    return fields
  end
  load_addon({ options = {}, records = {
    entry("repair", 9, 3, { cost = 100 }),
    entry("flight", 9, 4, { to = "Ironforge", cost = 50 }),
    entry("repair", 10, 5, { cost = 200 }),
    entry("flight", 10, 6, { to = "Stormwind", cost = 60 }),
  } })
  fire("ADDON_LOADED", ADDON)
  local db = AuctionReceiptsDB
  ns.Record("repair", { cost = 300 })
  time = function() return noon(2026, 10, 7) end

  local function button(text)
    for _, made in ipairs(frames) do
      if made.kind == "Button" and made.text == text then
        return made
      end
    end
  end
  local function pick(buttonText, entryText)
    run(button(buttonText), "OnClick")
    for _, item in ipairs(menu) do
      if item.text == entryText then
        item.pick()
      end
    end
  end

  printed = {}
  SlashCmdList.AUCTIONRECEIPTS("delete")
  local window = named.AuctionReceiptsWindow
  check("/ahr delete with the window closed opens it and asks nothing yet",
    window ~= nil and window.shown and packing.question == nil and #printed == 1 and #ns.Records() == 5)
  pick("Last 30 days", "All time")
  pick("All categories", "Repairs")
  SlashCmdList.AUCTIONRECEIPTS(" Delete ")
  local question = packing.question or {}
  check("/ahr delete asks before deleting, saying how many entries and what the window is limited to",
    question.text_arg1 == "3 entries" and question.text_arg2 == "All time, all characters, Repairs"
      and question.text:find("cannot be undone", 1, true) ~= nil and question.acceptText == "Delete")
  check("nothing is deleted until the question is answered", #ns.Records() == 5 and #db.records == 1)
  local september = db.months["2026-09"]

  packing.fails = true
  printed = {}
  question.callback()
  check("when a month cannot be rewritten nothing at all is deleted, and the player is told",
    #ns.Records() == 5 and #db.records == 1 and db.months["2026-09"] == september
      and printed[1]:find("nothing was deleted", 1, true) ~= nil)
  packing.fails = false

  printed = {}
  question.callback()
  local left = ns.Records()
  check("answering yes deletes the entries that were on show, from the months and the plain list",
    #left == 2 and left[1].kind == "flight" and left[2].kind == "flight" and #db.records == 0
      and printed[1] == "AuctionReceipts: deleted 3 entries.")
  check("the window then shows what is left",
    named.AuctionReceiptsPanel.strings[1]:GetText():find("0 entries", 1, true) == 1)

  load_addon(saved_again(db))
  fire("ADDON_LOADED", ADDON)
  check("deleted entries are still gone after a reload, and the rest are kept",
    #ns.Records() == 2 and ns.Records()[1].to == "Ironforge" and ns.Records()[2].to == "Stormwind")

  time = function() return noon(2026, 10, 7) end
  SlashCmdList.AUCTIONRECEIPTS("")
  pick("Last 30 days", "All time")
  run(button("Delete shown"), "OnClick")
  packing.question.callback()
  check("deleting everything on show empties the record and removes the months' texts",
    #ns.Records() == 0 and next(AuctionReceiptsDB.months) == nil and #AuctionReceiptsDB.records == 0)
  printed, packing.question = {}, nil
  run(button("Delete shown"), "OnClick")
  check("with no entries on show the button asks nothing",
    packing.question == nil and printed[1]:find("no entries to delete", 1, true) ~= nil)
  check("nothing failed while deleting", #reported == 0)
  time = os.time

  -- Without the game's packing functions the record stays a plain list.
  -- What is in it that is not an entry is set aside as the list is mended.
  packing.on = false
  local plain = { entry("repair", 9, 3, { cost = 100 }), "not an entry", entry("flight", 9, 4, { to = "A", cost = 5 }) }
  load_addon({ records = plain })
  fire("ADDON_LOADED", ADDON)
  local toldPlain = raised("1 things in the plain list were out of place and have been set aside")
  check("without the packing functions the entries stay in the plain list",
    #AuctionReceiptsDB.records == 2 and AuctionReceiptsDB.records[1] == plain[1]
      and AuctionReceiptsDB.records[2] == plain[3] and next(AuctionReceiptsDB.months) == nil)
  check("something in the list that is not an entry is set aside and not shown, and the player is told",
    #ns.Records() == 2 and #AuctionReceiptsDB.setAside == 1 and AuctionReceiptsDB.setAside[1] == "not an entry"
      and toldPlain)
  check("entries can be deleted from the plain list, which leaves what was set aside where it is",
    ns.Delete({ plain[1] }) == 1 and #ns.Records() == 1 and #AuctionReceiptsDB.records == 1
      and AuctionReceiptsDB.records[1] == plain[3] and AuctionReceiptsDB.setAside[1] == "not an entry"
      and #reported == 0)
  packing.on = true
end

-- The auction house tab and the minimap button. The stand-ins keep what the
-- addon hands the libraries. They are not the libraries.
do
  local tabs, made, icon = {}, 0, nil
  packing.libraries = {
    ["LibAHTab-1-0"] = {
      CreateTab = function(_, id, frame, text)
        tabs[id], made = { frame = frame, text = text }, made + 1
        frame:Hide()
      end,
      SetSelected = function(_, id) tabs[id].frame:Show() end,
    },
    ["LibDataBroker-1.1"] = { NewDataObject = function(_, _, object) return object end },
    ["LibDBIcon-1.0"] = {
      IsRegistered = function() return icon ~= nil end,
      Register = function(_, name, object, db) icon = { name = name, object = object, db = db } end,
    },
  }
  load_addon({ records = { { kind = "repair", time = os.time(), char = "Tester", cost = 100 } } })
  fire("ADDON_LOADED", ADDON)
  fire("PLAYER_LOGIN")
  icon = icon or { object = { OnClick = function() end } }
  check("a button is put on the minimap, and where it sits is kept with the record",
    icon.name == ADDON and icon.db == AuctionReceiptsDB.minimap and type(icon.object.icon) == "string")
  icon.object.OnClick()
  local window = named.AuctionReceiptsWindow or CreateFrame("Frame")
  check("clicking the minimap button opens the window", named.AuctionReceiptsWindow ~= nil and window.shown)

  fire("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", Enum.PlayerInteractionType.Auctioneer)
  check("no tab is made before the game has loaded the auction house window", made == 0)
  AuctionHouseFrame = CreateFrame("Frame")
  AuctionHouseFrame:SetSize(800, 538)
  next_frame()
  local tab = tabs[ADDON] or {}
  local frame = tab.frame or CreateFrame("Frame")
  check("a tab is added to the auction house window a frame later",
    made == 1 and tab.text == "Receipts" and not frame.shown)

  packing.libraries["LibAHTab-1-0"]:SetSelected(ADDON)
  local panel = named.AuctionReceiptsPanel
  check("picking the tab shows the record there and closes the addon's own window",
    frame.shown and not window.shown and panel.parent == frame and panel:IsVisible()
      and panel.strings[2]:GetText():find("repaired gear", 1, true) ~= nil)
  frame:Hide()
  SlashCmdList.AUCTIONRECEIPTS("")
  check("/ahr with the auction house open picks the tab and leaves the window closed",
    frame.shown and not window.shown)
  fire("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", Enum.PlayerInteractionType.Auctioneer)
  next_frame()
  check("the tab is only made once", made == 1)

  AuctionHouseFrame:Hide()
  SlashCmdList.AUCTIONRECEIPTS("")
  check("with the auction house closed /ahr opens the window, which takes the record back",
    window.shown and panel.parent == window and panel:IsVisible())
  check("nothing failed with the tab or the minimap button", #reported == 0)
  packing.libraries = nil
end

-- Profit and loss over time, as the bars of a chart.
do
  local function at(day, hour)
    return os.time({ year = 2026, month = 11, day = day, hour = hour or 12 })
  end
  local present = at(23, 18)
  local trail = {
    { kind = "vendorSell", time = at(20), char = "Tester", item = "Linen Cloth", price = 500 },
    { kind = "repair", time = at(20, 15), char = "Tester", cost = 200 },
    { kind = "repair", time = at(22), char = "Tester", cost = 1000 },
    { kind = "vendorSell", time = at(23), char = "Tester", item = "Linen Cloth", price = 50 },
    { kind = "repair", char = "Tester", cost = 7 },
  }
  load_addon({ records = trail })
  fire("ADDON_LOADED", ADDON)
  time = function() return present end

  local series = ns.Series(trail, nil, present)
  local bars = series.bars
  check("a chart of a few days has a bar for each day, with one for a day nothing happened",
    series.each == "day" and #bars == 4 and bars[1].name == "2026-11-20" and bars[2].count == 0
      and bars[4].name == "2026-11-23")
  check("a bar has the gold gained and spent in it, the difference, and the difference added up so far",
    bars[1].gained == 500 and bars[1].spent == 200 and bars[1].net == 300 and bars[2].running == 300
      and bars[3].net == -1000 and bars[3].running == -700 and bars[4].running == -650)
  check("a chart knows its best and worst bar, where it ends, and the entries with no time it left out",
    series.best == 300 and series.worst == -1000 and series.last == -650 and series.undated == 1
      and series.range.net.bottom == -1000 and series.range.running.top == 300)
  local hour = ns.Series({}, present - 3600, present)
  check("the last hour is charted in five-minute spans", hour.each == "five-minute span" and #hour.bars == 13)
  local day = ns.Series({}, present - 86400, present)
  check("the last day is charted in hours", day.each == "hour" and #day.bars == 25)
  local months = ns.Series(trail, at(20) - 200 * 86400, present)
  check("a long stretch is charted in months, none of them stepped over",
    months.each == "month" and #months.bars == 7 and months.bars[1].name == "2026-05"
      and months.bars[7].name == "2026-11" and months.bars[7].net == -650)
  check("a chart of nothing has no bars", #ns.Series({}, nil, present).bars == 0)

  local function button(text)
    for _, made in ipairs(frames) do
      if made.kind == "Button" and made.text == text then
        return made
      end
    end
  end
  local function pick(buttonText, entryText)
    run(button(buttonText), "OnClick")
    for _, item in ipairs(menu) do
      if item.text == entryText then
        item.pick()
      end
    end
  end
  SlashCmdList.AUCTIONRECEIPTS("")
  local panel, drawn = named.AuctionReceiptsPanel, named.AuctionReceiptsChart
  -- The bars on show, in the order they were made, which is left to right.
  local function columns()
    local found = {}
    for _, made in ipairs(frames) do
      if made.parent == drawn and made.shown then
        table.insert(found, made)
      end
    end
    return found
  end
  check("no chart is on show while the entries are listed", not drawn.shown)
  pick("Last 30 days", "All time")
  pick("Entries", "Profit and loss chart")
  local shown = columns()
  local gainFill, lossFill = shown[1].fill, shown[3].fill
  check("picking the chart view draws a bar for each day in place of the lines",
    drawn.shown and #shown == 4 and panel.strings[2]:GetText() == "")
  check("a profit is drawn in green and a loss in red, and a day with neither has no bar",
    gainFill.shown and gainFill.colour[2] > gainFill.colour[1] and lossFill.shown
      and lossFill.colour[1] > lossFill.colour[2] and not shown[2].fill.shown)
  check("bars are as tall as their gold", math.abs(lossFill.height / gainFill.height - 1000 / 300) < 0.01)
  check("the chart says what its bars are, its best and worst, and what it left out",
    drawn.strings[1]:GetText() == "Profit or loss in each day. Best: profit 0g 3s 0c. Worst: loss 0g 10s 0c."
      .. " Left out, having no time: 1 entry. Point at a bar for its figures.")
  check("the chart is marked with its top, its bottom and the days it runs between",
    drawn.strings[2]:GetText() == "0g 3s 0c" and drawn.strings[3]:GetText() == "-0g 10s 0c"
      and drawn.strings[5]:GetText() == "2026-11-20" and drawn.strings[6]:GetText() == "2026-11-23")
  run(shown[1], "OnEnter")
  local tip = GameTooltip.lines
  check("pointing at a bar shows its figures",
    tip[1] == "2026-11-20" and tip[2] == "Gained 0g 5s 0c, spent 0g 2s 0c"
      and tip[3] == "In this day: profit 0g 3s 0c" and tip[4] == "Added up so far: profit 0g 3s 0c"
      and tip[5] == "2 entries")

  pick("Profit and loss chart", "Running profit chart")
  shown = columns()
  check("the running chart draws the profit added up so far",
    #shown == 4 and shown[2].fill.shown and shown[2].fill.colour[2] > shown[2].fill.colour[1]
      and shown[4].fill.colour[1] > shown[4].fill.colour[2]
      and drawn.strings[1]:GetText():find("Ends at loss 0g 6s 50c.", 1, true) ~= nil)
  pick("All time", "Last 30 days")
  check("a longer period draws more bars", #columns() == 31)
  pick("Last 30 days", "All time")
  check("bars a shorter chart has no use for are hidden", #columns() == 4)
  pick("Running profit chart", "Entries")
  check("going back to the entries hides the chart and lists them again, the one with no time last",
    not drawn.shown and panel.strings[2]:GetText():find("to a vendor for 0g 0s 50c", 1, true) ~= nil
      and panel.strings[6]:GetText():find("repaired gear for 0g 0s 7c", 1, true) ~= nil)
  check("nothing failed while charting", #reported == 0)
  time = os.time
end

-- Surnames. On Forever two characters can share a first name, and the game
-- gives an empty realm.
do
  load_addon({ records = { { kind = "repair", time = 1764000000, char = "Tester", realm = "", cost = 100 } } })
  fire("ADDON_LOADED", ADDON)
  realm, surname = "", "Stone"
  ns.Record("repair", { cost = 200 })
  local all = ns.Records()
  check("an entry is stamped with the character's surname", #all == 2 and all[2].surname == "Stone")
  check("a character is named with its surname, and an empty realm adds nothing",
    ns.Character(all[2]) == "Tester Stone")
  check("an older entry with no surname is taken to be the one character known by that first name",
    all[1].surname == nil and ns.Character(all[1]) == "Tester Stone" and #ns.Characters(all) == 1)
  surname = "Brook"
  ns.Record("repair", { cost = 300 })
  all = ns.Records()
  local known = ns.Characters(all)
  check("with two surnames known for a first name, an older entry is named by its first name alone",
    ns.Character(all[1]) == "Tester" and #known == 3 and known[2] == "Tester Brook" and known[3] == "Tester Stone")
  check("entries can be picked for one of the two", #ns.Select(all, { char = "Tester Brook" }) == 1)
  surname = nil
  ns.Record("repair", { cost = 400 })
  check("when the game gives no surname none is kept", ns.Records()[4].surname == nil)
  check("nothing failed with surnames", #reported == 0)
end

-- Saved choices that are not a table are not thrown away.
load_addon({ records = {}, options = "not a table" })
fire("ADDON_LOADED", ADDON)
check("what is found in place of the saved choices is set aside",
  type(AuctionReceiptsDB.options) == "table" and type(AuctionReceiptsDB.setAside) == "table"
    and AuctionReceiptsDB.setAside[1] == "not a table" and ns.Option("record Loot"))

-- A plain list with a gap in it, or with something under a key that is not a
-- place in a list. The list is mended as the saved data loads: every entry
-- stays, in order, and only what is not an entry in a place is set aside.
do
  local function mended(day, cost)
    return { kind = "repair", time = noon(2026, 9, day), char = "Tester", cost = cost }
  end
  -- True when the list of things set aside holds one whose field is value.
  local function aside(field, value)
    for _, kept in ipairs(AuctionReceiptsDB.setAside or {}) do
      if kept == value or (type(kept) == "table" and kept[field] == value) then
        return true
      end
    end
    return false
  end
  load_addon({ records = { mended(3, 100), nil, mended(5, 300), note = "a hand edit" } })
  fire("ADDON_LOADED", ADDON)
  local db = AuctionReceiptsDB
  local told = raised("1 things in the plain list were out of place and have been set aside")
  check("at load, an entry after a gap in the plain list is kept and shown, after the one before the gap",
    #ns.Records() == 2 and ns.Records()[1].cost == 100 and ns.Records()[2].cost == 300
      and not aside("cost", 300) and next(db.records) == nil)
  check("what was under a key that is not a place in the list is set aside, and nothing else is",
    aside(nil, "a hand edit") and #db.setAside == 1)
  check("the player is told that something was set aside", told)
  load_addon(saved_again(db))
  fire("ADDON_LOADED", ADDON)
  check("after a reload what was set aside is still there, and the record holds each entry once",
    #ns.Records() == 2 and aside(nil, "a hand edit") and #AuctionReceiptsDB.setAside == 1 and #reported == 0)

  packing.on = false
  local holed = { mended(3, 100), mended(4, 200), nil, mended(6, 400), [7.5] = "half a place", [0] = mended(9, 700) }
  load_addon({ records = holed })
  fire("ADDON_LOADED", ADDON)
  db = AuctionReceiptsDB
  local toldHoled = raised("2 things in the plain list were out of place and have been set aside")
  check("without the game's packing functions a plain list with a gap is mended at load, every entry kept in order",
    #db.records == 3 and db.records[1] == holed[1] and db.records[2] == holed[2] and db.records[3] == holed[4]
      and #ns.Records() == 3 and ns.Records()[3].cost == 400)
  check("what was under a number that is not a place is set aside, in the order of the numbers",
    #db.setAside == 2 and db.setAside[1] == holed[0] and db.setAside[2] == "half a place" and toldHoled)
  ns.Record("repair", { cost = 500 })
  check("an entry recorded after the mending joins the end of the list and is shown",
    #db.records == 4 and #ns.Records() == 4 and ns.Records()[4].cost == 500)
  check("a delete from the mended list removes what was asked for and sets nothing more aside",
    ns.Delete({ holed[1] }) == 1 and #ns.Records() == 3 and #db.setAside == 2 and #reported == 0)

  -- The backstop: a list damaged after the load, which the mending cannot
  -- have seen. A delete still collects what sits past the gap.
  load_addon({ records = {} })
  fire("ADDON_LOADED", ADDON)
  holed = { mended(3, 100), mended(4, 200), nil, mended(6, 400) }
  AuctionReceiptsDB.records = holed
  local gone = ns.Delete({ holed[1] })
  check("a delete from a plain list with a gap counts what went and sets aside what was past the gap",
    gone == 1 and #AuctionReceiptsDB.records == 1 and AuctionReceiptsDB.records[1].cost == 200
      and aside("cost", 400) and raised("1 things in the plain list were out of place and have been set aside"))

  -- A new entry is put past the gap, which is where the length the language
  -- gives for such a list ends.
  load_addon({ records = {} })
  fire("ADDON_LOADED", ADDON)
  local gapped = { mended(3, 100), mended(4, 200), nil, mended(6, 400) }
  AuctionReceiptsDB.records = gapped
  local shown = ns.Records()
  ns.Record("repair", { cost = 500 })
  check("an entry that joins a plain list past a gap is kept, and a later look reads the list no further than before",
    (gapped[5] or {}).cost == 500 and ns.Records() == shown and #shown == 2)
  check("a delete reads the list the same way, and sets aside all that was past the gap",
    ns.Delete({ gapped[1] }) == 1 and #ns.Records() == 1 and aside("cost", 400) and aside("cost", 500)
      and raised("2 things in the plain list were out of place and have been set aside"))
  packing.on = true

  -- Something in the plain list that is not an entry can never be packed.
  load_addon({ options = {}, records = { mended(3, 100), "not an entry", mended(5, 300) } })
  fire("ADDON_LOADED", ADDON)
  db = AuctionReceiptsDB
  check("at load, something in the plain list that is not an entry is set aside, and the player is told",
    next(db.records) == nil and #ns.Records() == 2 and aside(nil, "not an entry")
      and raised("1 things in the plain list were out of place and have been set aside"))
  check("it is not reported as an entry that could not be packed", #reported == 0)
  load_addon(saved_again(db))
  fire("ADDON_LOADED", ADDON)
  check("after a reload it is still set aside, once, and nothing more is reported",
    #(AuctionReceiptsDB.setAside or {}) == 1 and #ns.Records() == 2 and #reported == 0)

  packing.fails = true
  load_addon({ options = {}, records = { mended(3, 100), false, mended(5, 300) } })
  fire("ADDON_LOADED", ADDON)
  db = AuctionReceiptsDB
  check("entries that cannot be packed still wait in the plain list when something beside them is set aside",
    #db.records == 2 and db.records[1].cost == 100 and db.records[2].cost == 300
      and #(db.setAside or {}) == 1 and db.setAside[1] == false
      and raised("1 things in the plain list were out of place and have been set aside")
      and raised("2 entries could not be packed and stay in the plain list"))
  packing.fails = false

  load_addon({ options = {}, records = { nil, mended(5, 300) } })
  fire("ADDON_LOADED", ADDON)
  check("an entry after a gap at the very start of the plain list is kept and shown, and nothing is set aside",
    next(AuctionReceiptsDB.records) == nil and #ns.Records() == 1 and ns.Records()[1].cost == 300
      and AuctionReceiptsDB.setAside == nil and #reported == 0)

  -- The game's error handler fails as a delete reports what it set aside.
  load_addon({ options = {}, records = { mended(3, 100), mended(4, 200) } })
  fire("ADDON_LOADED", ADDON)
  db = AuctionReceiptsDB
  local packed = ns.Records()
  db.records.note = "a hand edit"
  local handler = geterrorhandler
  geterrorhandler = function() return function() error("the error handler failed") end end
  local reportedWell = pcall(ns.Delete, { packed[1] })
  geterrorhandler = handler
  check("a delete whose report fails has still gone through, and the record is read afresh after it",
    not reportedWell and #ns.Records() == 1 and ns.Records()[1].cost == 200 and aside(nil, "a hand edit")
      and db.records.note == nil)

  -- The game's error handler fails while the saved record loads. The plain
  -- list holds something out of place, so the load has a report to make.
  load_addon({ options = {}, records = { mended(3, 100), note = "a hand edit" } })
  geterrorhandler = function() return function() error("the error handler failed") end end
  local loaded = pcall(fire, "ADDON_LOADED", ADDON)
  geterrorhandler = handler
  inbox = { { sender = "Bob", subject = "Thanks", money = 300, links = {} } }
  TakeInboxMoney(1)
  fire("MAIL_SUCCESS")
  local kept = ns.Records()
  check("a load during which the game's error handler fails still sets up the recorders",
    loaded and #kept == 2 and (kept[2] or {}).kind == "mailCollected")
  check("nothing saved is lost in such a load, and what was out of place is set aside",
    (kept[1] or {}).cost == 100 and aside(nil, "a hand edit"))

  -- Collecting what is out of place fails part way, as a fault in the game
  -- could make it. Sorting numbers, which only the collecting does, is made
  -- to fail for the moment.
  local sort = table.sort
  local function failing_sort(list, ...)
    if type(list[1]) == "number" then
      error("sorting failed")
    end
    return sort(list, ...)
  end
  load_addon({ options = {}, records = { mended(3, 100), mended(4, 200) } })
  fire("ADDON_LOADED", ADDON)
  db = AuctionReceiptsDB
  ns.Record("repair", { cost = 300 })
  db.records[3] = mended(6, 400)
  local before, held = saved_again(db), ns.Records()
  rawset(table, "sort", failing_sort)
  local deleted = pcall(ns.Delete, { held[1], held[3] })
  rawset(table, "sort", sort)
  check("a delete that fails while collecting what is out of place leaves the months and the plain list as they were",
    not deleted and same_values(db.months, before.months) and same_values(db.records, before.records)
      and db.setAside == nil and #ns.Records() == 3)

  local unpacked = { mended(3, 100), mended(4, 200), nil, mended(6, 400) }
  load_addon({ options = {}, records = unpacked })
  rawset(table, "sort", failing_sort)
  fire("ADDON_LOADED", ADDON)
  rawset(table, "sort", sort)
  db = AuctionReceiptsDB
  check("a load that fails while collecting what is out of place writes no month and leaves the plain list whole",
    next(db.months) == nil and db.records == unpacked and unpacked[1].cost == 100 and unpacked[2].cost == 200
      and unpacked[4].cost == 400 and db.setAside == nil and #ns.Records() == 2 and raised("sorting failed", 2))
end

-- A month's text that unpacks to something other than a clean list of
-- entries is treated like one that cannot be read.
do
  local function text_of(value)
    return packing.standIn.EncodeBase64("packed:" .. written(value))
  end
  local kept = { kind = "repair", time = noon(2026, 8, 3), char = "Tester", cost = 100 }
  local unclean = {
    ["2026-06"] = text_of({ kept, note = "under a name" }),
    ["2026-07"] = text_of({ [1] = kept, [3] = kept }),
    ["2026-08"] = text_of({ kept, "not an entry" }),
    ["2026-09"] = text_of({ kept }),
  }
  load_addon({ options = {}, months = saved_again(unclean), records = {
    { kind = "repair", time = noon(2026, 7, 9), char = "Tester", cost = 7 },
  } })
  fire("ADDON_LOADED", ADDON)
  local db = AuctionReceiptsDB
  check("a month that unpacks to a list with a gap, a name or something that is not an entry is left as it is",
    db.months["2026-06"] == unclean["2026-06"] and db.months["2026-07"] == unclean["2026-07"]
      and db.months["2026-08"] == unclean["2026-08"]
      and raised("the entries saved for 2026-06 could not be read")
      and raised("the entries saved for 2026-07 could not be read")
      and raised("the entries saved for 2026-08 could not be read"))
  check("a new entry for such a month is kept beside it, and the clean month is still read",
    type(db.months["2026-07.2"]) == "string" and #db.records == 0 and #ns.Records() == 2)
  check("the window can be filled in with such months saved",
    pcall(SlashCmdList.AUCTIONRECEIPTS, "") and named.AuctionReceiptsWindow.shown == true and #reported == 0)
end

-- Entries with no time come first, and the latest price follows the time.
do
  local function sold_at(at, price)
    return { kind = "sell", time = at, char = "Tester", item = "Linen Cloth", count = 1, price = price }
  end
  packing.on = false
  load_addon({ records = { sold_at(noon(2026, 9, 3), 100), sold_at(nil, 900), sold_at(noon(2026, 9, 5), 300) } })
  fire("ADDON_LOADED", ADDON)
  local order = ns.Records()
  check("in a plain list too, an entry with no time comes before those with one",
    #order == 3 and order[1].price == 900 and order[2].price == 100 and order[3].price == 300)
  -- Something other than the addon's own recording puts an entry with no
  -- time on the end of the plain list, after the list of entries was made.
  table.insert(AuctionReceiptsDB.records, sold_at(nil, 700))
  order = ns.Records()
  check("an entry with no time that joins the plain list later still comes before those with a time",
    #order == 4 and order[1].price == 900 and order[2].price == 700 and order[3].price == 100
      and order[4].price == 300)
  packing.on = true
  local dated = { sold_at(noon(2026, 9, 3), 100), sold_at(nil, 900), sold_at(noon(2026, 10, 5), 300) }
  local byDay, byMonth = select(2, ns.Totals(dated, ns.GROUPS[3])), select(2, ns.Totals(dated, ns.GROUPS[4]))
  check("in totals by day and by month the entries with no time come after every date",
    #byDay == 3 and byDay[1].name == "2026-10-05" and byDay[2].name == "2026-09-03"
      and byDay[3].name == "unknown time" and byDay[3].gained == 900
      and #byMonth == 3 and byMonth[1].name == "2026-10" and byMonth[3].name == "unknown time")
  -- The sales of the one item in entries, as the tally has them.
  local function tallied(entries)
    return (ns.Tally(entries)["Linen Cloth"] or { sold = {} }).sold
  end
  local sold = tallied({ sold_at(200, 500), sold_at(100, 400), sold_at(nil, 900) })
  check("the last price is the one with the latest time, wherever it is in the list", sold.last == 500)
  sold = tallied({ sold_at(nil, 900), sold_at(nil, 800) })
  check("with no times to go by, the last price is the one listed last", sold.last == 800)

  -- A count below 1 is counted as one item.
  local zero = sold_at(100, 500)
  zero.count = 0
  local minus = sold_at(200, 700)
  minus.count = -3
  sold = tallied({ zero, minus })
  check("a sale with a count below 1 is counted as one item, so its price for one is its price",
    sold.count == 2 and sold.total == 1200 and sold.min == 500 and sold.max == 700 and sold.last == 700)
  -- Nothing divided by nothing is a number that equals no number, itself included.
  local unknown = sold_at(300, 900)
  unknown.count = 0 / 0
  sold = tallied({ unknown })
  check("a sale whose count is not a number is counted as one item too",
    sold.count == 1 and sold.total == 900 and sold.min == 900 and sold.max == 900 and sold.last == 900)
end

-- A new entry is added to the tally item tooltips read. The tally is not
-- made again from the whole record.
do
  load_addon({ options = {}, records = {
    { kind = "sell", time = noon(2026, 9, 3), char = "Tester", item = "Linen Cloth", count = 2, price = 200,
      ruleset = "PvE" },
  } })
  fire("ADDON_LOADED", ADDON)
  local before, list = ns.ItemStats(), ns.Records()
  ns.Record("sell", { item = "Linen Cloth", count = 1, price = 500 })
  ns.Record("buy", { item = "Tin Ore", count = 4, price = 80 })
  local after = ns.ItemStats()
  local cloth, tin = after["Linen Cloth"] or { sold = {} }, after["Tin Ore"] or { bought = {} }
  check("new entries are put on the end of the list of entries already made",
    ns.Records() == list and #list == 3 and list[3].item == "Tin Ore")
  check("new entries are added to the tally already made, each counted once",
    after == before and cloth.sold.count == 3 and cloth.sold.total == 700 and cloth.sold.last == 500
      and tin.bought.count == 4 and tin.bought.last == 20)
  check("asking again with nothing new changes nothing",
    ns.ItemStats() == before and cloth.sold.count == 3 and tin.bought.count == 4)
  ns.Delete({ list[1] })
  local fresh = ns.ItemStats()
  check("after a delete the tally is made afresh from what is left",
    fresh ~= before and fresh["Linen Cloth"].sold.count == 1 and fresh["Tin Ore"].bought.count == 4)
  check("nothing failed while tallying new entries", #reported == 0)
end

-- CSV cells a spreadsheet could misread.
do
  load_addon({ records = {} })
  fire("ADDON_LOADED", ADDON)
  local csv = ns.Csv({
    { kind = "mailCollected", char = "=Tester", other = "@Bob", gold = 5 },
    { kind = "buy", char = "+Alt", item = "-Ore\rmore", count = -2, price = 100 },
  })
  local function within(text) return csv:find(text, 1, true) ~= nil end
  check("a CSV text cell that begins with =, +, - or @ gets an apostrophe in front",
    within(",'=Tester,,,Mail,mailCollected,,,'@Bob,5,0,collected 0g 0s 5c from @Bob's mail")
      and within(",'+Alt,,,Auction house,buy,"))
  check("a CSV cell holding a carriage return is put in quotes",
    within(',buy,"\'-Ore\rmore",') and within(',"bought -2x -Ore\rmore for 0g 1s 0c"'))
  check("a CSV cell that is a number stays a number, below nothing or not", within('more",-2,,0,100,'))
end

-- /ahr with a number takes a whole number from 1 to 200.
do
  local many = {}
  for index = 1, 250 do
    many[index] = { kind = "repair", time = noon(2026, 9, 3) + index, char = "Tester", cost = index }
  end
  load_addon({ options = {}, records = many })
  fire("ADDON_LOADED", ADDON)
  printed = {}
  SlashCmdList.AUCTIONRECEIPTS("500")
  check("/ahr with a number above 200 lists 200 entries and says in one line that it was cut",
    #printed == 202 and printed[1]:find("500", 1, true) ~= nil and printed[1]:find("200", 1, true) ~= nil
      and printed[2] == "AuctionReceipts: 250 entries recorded" and listed("repaired gear for 0g 0s 51c")
      and not listed("repaired gear for 0g 0s 50c"))
  printed = {}
  SlashCmdList.AUCTIONRECEIPTS(" 2 ")
  check("/ahr with a number up to 200 lists that many and says nothing more", #printed == 3)
  printed = {}
  local opened = true
  for _, typed in ipairs({ "1e9", "0", "2.5", "-3", "0x10", "12 13" }) do
    local was = named.AuctionReceiptsWindow and named.AuctionReceiptsWindow.shown or false
    SlashCmdList.AUCTIONRECEIPTS(typed)
    opened = opened and named.AuctionReceiptsWindow ~= nil and named.AuctionReceiptsWindow.shown == not was
  end
  check("/ahr with anything else where the number goes opens or closes the window and lists nothing",
    opened and #printed == 0)
  check("nothing failed with /ahr and a number", #reported == 0)
end

-- The delete question is asked about the entries the window's limits pick
-- at that moment, not the ones it listed when it was last filled in.
do
  local hour = noon(2026, 10, 7)
  load_addon({ options = {}, records = {
    { kind = "repair", time = hour - 30 * 60, char = "Tester", cost = 100 },
    { kind = "repair", time = hour - 10 * 60, char = "Tester", cost = 200 },
  } })
  fire("ADDON_LOADED", ADDON)
  time = function() return hour end
  SlashCmdList.AUCTIONRECEIPTS("")
  local function button(text)
    for _, made in ipairs(frames) do
      if made.kind == "Button" and made.text == text then
        return made
      end
    end
  end
  run(button("Last 30 days"), "OnClick")
  for _, item in ipairs(menu) do
    if item.text == "Last hour" then
      item.pick()
    end
  end
  local shown = named.AuctionReceiptsPanel.strings[1]:GetText()
  -- Forty-five minutes pass with the window left open.
  time = function() return hour + 45 * 60 end
  SlashCmdList.AUCTIONRECEIPTS("delete")
  local question = packing.question or {}
  check("the delete question counts the entries the period picks when it is asked",
    shown:find("2 entries", 1, true) == 1 and question.text_arg1 == "1 entry"
      and question.text_arg2 == "Last hour, all characters, all categories")
  check("the window is filled in again as the question is asked",
    named.AuctionReceiptsPanel.strings[1]:GetText():find("1 entry", 1, true) == 1)
  if question.callback then
    question.callback()
  end
  local left = ns.Records()
  check("answering yes deletes those entries and leaves the one the period no longer picks",
    #left == 1 and left[1].cost == 100)
  check("nothing failed while asking", #reported == 0)
  time = os.time
end

check("nothing failed unseen after the last load of the addon", true)

io.write(failures == 0 and "all checks passed\n" or (failures .. " checks failed\n"))
os.exit(failures == 0 and 0 or 1)
