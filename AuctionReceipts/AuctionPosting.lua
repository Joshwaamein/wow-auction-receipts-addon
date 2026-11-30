-- Records an auction once the game confirms it was created. Recording when
-- the post is asked for would also record posts the game refuses.

local _, ns = ...

-- The post most recently asked for, held until the game answers.
local pending

local function Hold(location, quantity, unitBid, unitPrice, deposit)
  pending = {
    item = C_Item.GetItemName(location),
    link = C_Item.GetItemLink(location),
    count = quantity,
    unitBid = unitBid,
    unitPrice = unitPrice,
    deposit = deposit,
  }
end

-- These run straight after the game's own function, with the same arguments.
-- A post the game asks to have confirmed is confirmed with those arguments
-- too, so the confirming functions need no hook of their own.
hooksecurefunc(C_AuctionHouse, "PostItem", function(location, duration, quantity, bid, buyout)
  Hold(location, quantity, bid, buyout, C_AuctionHouse.CalculateItemDeposit(location, duration, quantity))
end)

hooksecurefunc(C_AuctionHouse, "PostCommodity", function(location, duration, quantity, unitPrice)
  local deposit = C_AuctionHouse.CalculateCommodityDeposit(C_Item.GetItemID(location), duration, quantity)
  Hold(location, quantity, nil, unitPrice, deposit)
end)

ns.On("AUCTION_HOUSE_AUCTION_CREATED", function()
  -- One post of several items can create several auctions. Whichever
  -- confirmation arrives first records the whole post.
  if pending then
    ns.Record("post", pending)
    pending = nil
  end
end)
