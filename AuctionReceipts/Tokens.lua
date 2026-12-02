-- Records a WoW Token bought with gold at the auction house.
--
-- The game asks for a token purchase to be confirmed, and the confirmation
-- shows the price it guarantees. That is taken as the price paid. Journalator
-- records the market price at the moment the purchase succeeds, which is
-- used here only when no price was guaranteed.

local _, ns = ...

-- The price guaranteed for the purchase waiting to be confirmed.
local guaranteed

-- The name recorded when the game has not loaded the token's item.
local UNLOADED_NAME = "WoW Token"

ns.On("TOKEN_BUY_CONFIRM_REQUIRED", function()
  guaranteed = C_WowTokenPublic.GetGuaranteedPrice()
end)

ns.On("TOKEN_BUY_RESULT", function(result)
  if result == LE_TOKEN_RESULT_SUCCESS then
    local name, link = C_Item.GetItemInfo(WOW_TOKEN_ITEM_ID)
    local price = guaranteed
    -- Nothing, or a price of nothing, is not a price the game guaranteed.
    if type(price) ~= "number" or price <= 0 then
      price = C_WowTokenPublic.GetCurrentMarketPrice()
    end
    -- The game gives no name or link for an item it has not loaded. The
    -- purchase happened all the same, so it is recorded under a fixed name.
    ns.Record("tokenBuy", { item = name or UNLOADED_NAME, link = link, count = 1, price = price })
  end
  guaranteed = nil
end)
