-- Records a WoW Token bought with gold at the auction house.
--
-- The game asks for a token purchase to be confirmed, and the confirmation
-- shows the price it guarantees. That is taken as the price paid. Journalator
-- records the market price at the moment the purchase succeeds, which is
-- used here only when no price was guaranteed.

local _, ns = ...

-- The price guaranteed for the purchase waiting to be confirmed.
local guaranteed

ns.On("TOKEN_BUY_CONFIRM_REQUIRED", function()
  guaranteed = C_WowTokenPublic.GetGuaranteedPrice()
end)

ns.On("TOKEN_BUY_RESULT", function(result)
  if result == LE_TOKEN_RESULT_SUCCESS then
    local name, link = C_Item.GetItemInfo(WOW_TOKEN_ITEM_ID)
    ns.Record("tokenBuy", {
      item = name,
      link = link,
      count = 1,
      price = guaranteed or C_WowTokenPublic.GetCurrentMarketPrice(),
    })
  end
  guaranteed = nil
end)
