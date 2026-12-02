-- Records items sold to, handed back to and bought from vendors. Following
-- Journalator, each is held when it is asked for and recorded once the bags
-- show that it happened.

local _, ns = ...

local SELL_PRICE = 11 -- Where C_Item.GetItemInfo returns the vendor price.
local STACK_SIZE = 8 -- Where it returns how many of the item fit in one slot.
local LAST_WORN_SLOT = 19 -- The tabard, the last slot of worn gear.
-- How long, in seconds, the game is given to answer a sale or a purchase. A
-- guess: the time an answer takes has not been measured in the game.
local ANSWER_WAIT = 5

-- Whether a vendor's window is open. Nothing is held while it is closed.
local open = false
-- Sales and refunds asked for, by the unique id of the stack handed over.
-- Each keeps when it was asked for.
local selling = {}
-- Purchases asked for, oldest first. Each keeps when it was asked for beside
-- what will be recorded.
local buying = {}
-- When the vendor last answered a sale or a purchase.
local lastAnswer = 0
-- By item link: how many the character has that are already accounted for,
-- kept while a purchase of that item is waiting.
local counted = {}
-- The item on the cursor when it was last looked at.
local onCursor
-- Runs the look at the cursor on every frame while a vendor's window is open.
local watcher = CreateFrame("Frame")

local function Guid(location)
  return C_Item.DoesItemExist(location) and C_Item.GetItemGUID(location) or nil
end

-- Whether a request asked for at that time has gone unanswered for longer
-- than the wait. The vendor can work through several requests one after
-- another, so the wait starts again each time it answers one.
local function Unanswered(asked)
  return GetTime() - math.max(asked, lastAnswer) > ANSWER_WAIT
end

local function Hold(guid, sale)
  sale.asked = GetTime()
  selling[guid] = sale
end

-- The unique id of the stack at location and what recording a sale of it
-- needs. Nothing for an empty slot, an item no vendor buys, or an equipped
-- bag, which the search for what was sold does not cover.
local function Sale(location)
  local guid = Guid(location)
  local link = guid and C_Item.GetItemLink(location)
  if not link or (location:IsEquipmentSlot() and location:GetEquipmentSlot() > LAST_WORN_SLOT) then
    return
  end
  local unitPrice = select(SELL_PRICE, C_Item.GetItemInfo(link))
  if unitPrice == 0 then
    return
  end
  return guid, {
    kind = "vendorSell",
    item = C_Item.GetItemName(location),
    link = link,
    had = C_Item.GetStackCount(location),
    unitPrice = unitPrice,
  }
end

local function HoldSale(bag, slot)
  if not open then
    return
  end
  local guid, sale = Sale(ItemLocation:CreateFromBagAndSlot(bag, slot))
  if guid then
    Hold(guid, sale)
  end
end

-- The size of every stack in the bags and of each piece of worn gear, by
-- the stack's unique id.
local function StackSizes()
  local sizes = {}
  for bag = Enum.BagIndex.Backpack, Enum.BagIndex.ReagentBag do
    for slot = 1, C_Container.GetContainerNumSlots(bag) do
      local location = ItemLocation:CreateFromBagAndSlot(bag, slot)
      local guid = Guid(location)
      if guid then
        sizes[guid] = C_Item.GetStackCount(location)
      end
    end
  end
  for slot = 1, LAST_WORN_SLOT do
    local guid = Guid(ItemLocation:CreateFromEquipmentSlot(slot))
    if guid then
      sizes[guid] = 1
    end
  end
  return sizes
end

-- Forgets the sales and refunds the vendor has left unanswered for longer
-- than the wait. Left armed, one would be recorded when its stack shrank for
-- another reason, such as the item being used.
local function ForgetUnansweredSales()
  for guid, sale in pairs(selling) do
    if Unanswered(sale.asked) then
      selling[guid] = nil
    end
  end
end

-- Journalator records a sale once the stack is gone. Comparing sizes also
-- records the sale of part of a stack.
local function ConfirmSales()
  ForgetUnansweredSales()
  if not next(selling) then
    return
  end
  local sizes = StackSizes()
  for guid, sale in pairs(selling) do
    local sold = sale.had - (sizes[guid] or 0)
    if sold > 0 then
      selling[guid] = nil
      lastAnswer = GetTime()
      ns.Record(sale.kind, {
        item = sale.item,
        link = sale.link,
        count = sold,
        -- A refund gives back what the purchase cost, whatever its size.
        price = sale.refund or (sale.unitPrice and sale.unitPrice * sold),
        returned = sale.returned,
      })
    end
  end
end

-- Right-clicking a bag item at a vendor sells it.
hooksecurefunc(C_Container, "UseContainerItem", HoldSale)

hooksecurefunc(C_MerchantFrame, "SellAllJunkItems", function()
  for bag = Enum.BagIndex.Backpack, Enum.BagIndex.ReagentBag do
    for slot = 1, C_Container.GetContainerNumSlots(bag) do
      local info = C_Container.GetContainerItemInfo(bag, slot)
      if info and info.quality == Enum.ItemQuality.Poor and not info.hasNoValue then
        HoldSale(bag, slot)
      end
    end
  end
end)

-- What a refund gives back besides gold, as the game lists it.
local function Returned(bag, slot, isEquipped, info)
  local returned = {}
  for index = 1, info.itemCount do
    local item = C_Container.GetContainerItemPurchaseItem(bag, slot, index, isEquipped)
    if item then
      table.insert(returned, { link = item.hyperlink, count = item.itemCount })
    end
  end
  for index = 1, info.currencyCount do
    local currency = C_Container.GetContainerItemPurchaseCurrency(bag, slot, index, isEquipped)
    if currency then
      table.insert(returned, { currency = currency.name, count = currency.currencyCount })
    end
  end
  return returned
end

-- Handing a refundable item back returns what was paid for it. Journalator
-- records this as a sale and reads a worn item from the bags. This keeps it
-- as a refund and reads worn gear from where it is worn.
hooksecurefunc(C_Container, "ContainerRefundItemPurchase", function(bag, slot, isEquipped)
  if not open then
    return
  end
  -- The game's own calls leave out the bag of a worn item, and leave out
  -- isEquipped for an item in the bags.
  bag, isEquipped = bag or 0, isEquipped or false
  local location = isEquipped and ItemLocation:CreateFromEquipmentSlot(slot)
    or ItemLocation:CreateFromBagAndSlot(bag, slot)
  local guid = Guid(location)
  -- The game gives nothing here for an item that cannot be refunded.
  local info = guid and C_Container.GetContainerItemPurchaseInfo(bag, slot, isEquipped)
  if not info then
    return
  end
  local returned = Returned(bag, slot, isEquipped, info)
  Hold(guid, {
    kind = "vendorRefund",
    item = C_Item.GetItemName(location),
    link = C_Item.GetItemLink(location),
    had = C_Item.GetStackCount(location),
    refund = info.money,
    returned = #returned > 0 and returned or nil,
  })
end)

-- Journalator looks at the cursor on every frame while a vendor is open.
-- This does the same, so that an item put down again is not taken for one
-- being sold.
local function LookAtCursor()
  onCursor = nil
  local location = open and C_Cursor.GetCursorItem()
  if location and location:HasAnyLocation() then
    local guid, sale = Sale(location)
    if guid then
      -- Picked up again, so an earlier request to sell it is over.
      selling[guid] = nil
      onCursor = { guid = guid, sale = sale }
    end
  end
end

-- Dropping an item on the vendor's window sells it. Journalator takes the
-- item leaving the cursor as the sign that it was, and so does this.
local function SellFromCursor()
  if onCursor and not C_Cursor.GetCursorItem() then
    Hold(onCursor.guid, onCursor.sale)
  end
  onCursor = nil
end

hooksecurefunc("PickupMerchantItem", SellFromCursor)
hooksecurefunc("SellCursorItem", SellFromCursor)
-- An addon can pick an item up and sell it within one frame.
hooksecurefunc(C_Container, "PickupContainerItem", LookAtCursor)
hooksecurefunc("PickupInventoryItem", LookAtCursor)

-- Keeps those purchases waiting, and the count already accounted for only of
-- the items they are for.
local function KeepWaiting(waiting)
  local stillCounted = {}
  for _, held in ipairs(waiting) do
    stillCounted[held.purchase.link] = counted[held.purchase.link]
  end
  buying, counted = waiting, stillCounted
end

-- Forgets the purchases the vendor has left unanswered for longer than the
-- wait. One left waiting would be recorded in place of a later real purchase
-- of the same item. A purchase asked for moments ago is kept, since its
-- answer may be on its way.
local function ForgetUnansweredPurchases()
  local waiting = {}
  for _, held in ipairs(buying) do
    if not Unanswered(held.asked) then
      table.insert(waiting, held)
    end
  end
  KeepWaiting(waiting)
end

-- How many more of an item the bags could take: a full stack for each empty
-- slot, and what is missing from each stack of it. Journalator wants the
-- room to be in one bag. This adds the bags together, so that a purchase the
-- game splits between them is still held. Nothing when the game has not
-- loaded the item, or its link holds no number to know its stacks by.
local function Room(link)
  local itemID = tonumber(link:match("item:(%d+)"))
  local stackSize = select(STACK_SIZE, C_Item.GetItemInfo(link))
  if not itemID or not stackSize then
    return
  end
  local room = 0
  for bag = Enum.BagIndex.Backpack, Enum.BagIndex.ReagentBag do
    for slot = 1, C_Container.GetContainerNumSlots(bag) do
      local location = ItemLocation:CreateFromBagAndSlot(bag, slot)
      if not Guid(location) then
        room = room + stackSize
      elseif C_Item.GetItemID(location) == itemID then
        room = room + stackSize - C_Item.GetStackCount(location)
      end
    end
  end
  return room
end

-- Whether the bags have room for a purchase. A sale still waiting is about
-- to empty a slot, so the room is not judged while one is.
local function Fits(purchase)
  if next(selling) then
    return true
  end
  local room = Room(purchase.link)
  return not room or room >= purchase.count
end

local function HoldPurchase(kind, purchase)
  -- The game turns down a purchase the character cannot pay for or has no
  -- room for. Journalator drops one with no room a frame later.
  if not open or GetMoney() < purchase.price or not Fits(purchase) then
    return
  end
  ForgetUnansweredPurchases()
  purchase.kind = kind
  counted[purchase.link] = counted[purchase.link] or C_Item.GetItemCount(purchase.link)
  table.insert(buying, { asked = GetTime(), purchase = purchase })
end

-- What one purchase costs besides gold, as the game lists it.
local function OtherCosts(index)
  local costs = {}
  for cost = 1, GetMerchantItemCostInfo(index) do
    local _, count, link, currency = GetMerchantItemCostItem(index, cost)
    table.insert(costs, { link = link, currency = currency, count = count })
  end
  return costs
end

-- How many the character has of what a cost is paid in. Nothing when that
-- cannot be read: the game gave no link for it, or has no way to look a
-- currency up by its link.
local function Owned(cost)
  if not cost.link then
    return
  end
  if not cost.currency then
    -- The bank is counted too, in case the game takes a cost from there.
    return C_Item.GetItemCount(cost.link, true, false, true)
  end
  local read = C_CurrencyInfo and C_CurrencyInfo.GetCurrencyInfoFromLink
  local info = read and read(cost.link)
  return info and info.quantity
end

-- Whether the character has what one purchase costs besides gold. The game
-- turns down a purchase when not. A cost that cannot be read counts as paid,
-- so that a real purchase is not passed over.
local function CanPay(costs)
  for _, cost in ipairs(costs) do
    local owned = Owned(cost)
    if owned and cost.count and owned < cost.count then
      return false
    end
  end
  return true
end

hooksecurefunc("BuyMerchantItem", function(index, quantity)
  local info, link = C_MerchantFrame.GetItemInfo(index), GetMerchantItemLink(index)
  -- With a batch size of zero there is no price per item to work out.
  if not info or not link or info.stackCount == 0 then
    return
  end
  local count = quantity or info.stackCount
  local paidWith = OtherCosts(index)
  -- Journalator's checks for a purchase the game will turn down: sold out,
  -- more than one full stack, or nothing to pay.
  local inStock = info.numAvailable == -1 or info.numAvailable >= count
  local priced = info.price > 0 or #paidWith > 0
  if inStock and count <= GetMerchantItemMaxStack(index) and priced and CanPay(paidWith) then
    HoldPurchase("vendorBuy", {
      item = info.name,
      link = link,
      count = count,
      -- The vendor's price is for a batch of stackCount items.
      price = info.price * count / info.stackCount,
      paidWith = #paidWith > 0 and paidWith or nil,
    })
  end
end)

hooksecurefunc("BuybackItem", function(index)
  local name, _, price, count = GetBuybackItemInfo(index)
  local link = GetBuybackItemLink(index)
  if link then
    HoldPurchase("vendorBuyback", { item = name, link = link, count = count, price = price })
  end
end)

-- The purchases waiting, oldest first, by the link of the item they are for.
local function WaitingByItem()
  local byItem = {}
  for _, held in ipairs(buying) do
    local link = held.purchase.link
    byItem[link] = byItem[link] or {}
    table.insert(byItem[link], held)
  end
  return byItem
end

-- Of the purchases waiting for one item, those whose counts add up to
-- exactly how many arrived, the oldest first where there is a choice.
-- Nothing when no set of them adds up to it. Taking each purchase the
-- arrivals cover would record a request the game refused in place of a
-- larger real one made after it.
local function ExactlyArrived(waiting, arrived)
  -- By total, the place of the last purchase in the first set found to add
  -- up to that total.
  local last = { [0] = 0 }
  for place, held in ipairs(waiting) do
    local count = held.purchase.count
    for total = arrived, count, -1 do
      if last[total - count] and not last[total] then
        last[total] = place
      end
    end
  end
  if not last[arrived] then
    return
  end
  local picked, total = {}, arrived
  while total > 0 do
    local held = waiting[last[total]]
    picked[held] = true
    total = total - held.purchase.count
  end
  return picked
end

-- Of the purchases waiting for one item, each that the arrivals still
-- cover, oldest first. This is how Journalator matches them.
local function CoveredByArrived(waiting, arrived)
  local picked = {}
  for _, held in ipairs(waiting) do
    if arrived >= held.purchase.count then
      picked[held] = true
      arrived = arrived - held.purchase.count
    end
  end
  return picked
end

-- A purchase arrives whole, so purchases are confirmed once the character
-- has as many more of the item as they add up to. Where the arrivals match
-- no set of them exactly, each one the arrivals cover is confirmed.
local function ConfirmPurchases()
  if #buying == 0 then
    return
  end
  local confirmed = {}
  for link, waiting in pairs(WaitingByItem()) do
    local arrived = C_Item.GetItemCount(link) - counted[link]
    for held in pairs(ExactlyArrived(waiting, arrived) or CoveredByArrived(waiting, arrived)) do
      confirmed[held] = true
    end
  end
  local waiting = {}
  for _, held in ipairs(buying) do
    local purchase = held.purchase
    if confirmed[held] then
      counted[purchase.link] = counted[purchase.link] + purchase.count
      lastAnswer = GetTime()
      ns.Record(purchase.kind, purchase)
    else
      table.insert(waiting, held)
    end
  end
  KeepWaiting(waiting)
end

-- Anything still held when the vendor's window closes is dropped.
local function SetOpen(isOpen)
  open, selling, buying, counted, onCursor = isOpen, {}, {}, {}, nil
  watcher:SetScript("OnUpdate", isOpen and LookAtCursor or nil)
end

ns.On("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", function(interaction)
  if interaction == Enum.PlayerInteractionType.Merchant then
    SetOpen(true)
  end
end)

ns.On("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", function(interaction)
  if interaction == Enum.PlayerInteractionType.Merchant then
    SetOpen(false)
  end
end)

ns.On("MERCHANT_UPDATE", ConfirmSales)

ns.On("BAG_UPDATE", function()
  ConfirmSales()
  ConfirmPurchases()
end)
