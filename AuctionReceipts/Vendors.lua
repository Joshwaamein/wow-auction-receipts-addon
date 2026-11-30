-- Records items sold to, handed back to and bought from vendors. Following
-- Journalator, each is held when it is asked for and recorded once the bags
-- show that it happened.

local _, ns = ...

local SELL_PRICE = 11 -- Where C_Item.GetItemInfo returns the vendor price.
local LAST_WORN_SLOT = 19 -- The tabard, the last slot of worn gear.

-- Whether a vendor's window is open. Nothing is held while it is closed.
local open = false
-- Sales and refunds asked for, by the unique id of the stack handed over.
local selling = {}
-- Purchases asked for, oldest first.
local buying = {}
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
    selling[guid] = sale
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

-- Journalator records a sale once the stack is gone. Comparing sizes also
-- records the sale of part of a stack.
local function ConfirmSales()
  if not next(selling) then
    return
  end
  local sizes = StackSizes()
  for guid, sale in pairs(selling) do
    local sold = sale.had - (sizes[guid] or 0)
    if sold > 0 then
      selling[guid] = nil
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
  selling[guid] = {
    kind = "vendorRefund",
    item = C_Item.GetItemName(location),
    link = C_Item.GetItemLink(location),
    had = C_Item.GetStackCount(location),
    refund = info.money,
    returned = #returned > 0 and returned or nil,
  }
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
    selling[onCursor.guid] = onCursor.sale
  end
  onCursor = nil
end

hooksecurefunc("PickupMerchantItem", SellFromCursor)
hooksecurefunc("SellCursorItem", SellFromCursor)
-- An addon can pick an item up and sell it within one frame.
hooksecurefunc(C_Container, "PickupContainerItem", LookAtCursor)
hooksecurefunc("PickupInventoryItem", LookAtCursor)

local function HoldPurchase(kind, purchase)
  -- The game turns down a purchase the character cannot pay for.
  if not open or GetMoney() < purchase.price then
    return
  end
  purchase.kind = kind
  counted[purchase.link] = counted[purchase.link] or C_Item.GetItemCount(purchase.link)
  table.insert(buying, purchase)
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
  if inStock and count <= GetMerchantItemMaxStack(index) and (info.price > 0 or #paidWith > 0) then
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

-- A purchase arrives whole, so it is confirmed once the character has that
-- many more of the item than are accounted for.
local function ConfirmPurchases()
  if #buying == 0 then
    return
  end
  local waiting, stillCounted = {}, {}
  for _, purchase in ipairs(buying) do
    local link = purchase.link
    if C_Item.GetItemCount(link) - counted[link] >= purchase.count then
      counted[link] = counted[link] + purchase.count
      ns.Record(purchase.kind, purchase)
    else
      table.insert(waiting, purchase)
    end
  end
  for _, purchase in ipairs(waiting) do
    stillCounted[purchase.link] = counted[purchase.link]
  end
  buying, counted = waiting, stillCounted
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
