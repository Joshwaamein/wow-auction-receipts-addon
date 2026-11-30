-- Records a trade with another player once the game says it completed.
--
-- Both sides are read each time either player accepts. Changing an offer
-- withdraws both acceptances, so the last read before the trade completes is
-- what changed hands, and it is taken while the trade window is still open.
-- The window sets the player's gold back to zero as it closes.

local _, ns = ...

-- Both sides as they stood at the last acceptance.
local offer

-- An offer left over from a trade that was cancelled is not this trade's.
ns.On("TRADE_SHOW", function()
  offer = nil
end)

local function Items(GetLink, GetInfo)
  local items = {}
  for slot = 1, MAX_TRADABLE_ITEMS do
    local link = GetLink(slot)
    if link then
      local _, _, count = GetInfo(slot)
      table.insert(items, { link = link, count = count })
    end
  end
  return items
end

ns.On("TRADE_ACCEPT_UPDATE", function(playerAccepted, partnerAccepted)
  if playerAccepted == 1 or partnerAccepted == 1 then
    offer = {
      -- The unit "NPC" is the other player while the trade window is open.
      other = UnitName("NPC"),
      goldGiven = GetPlayerTradeMoney(),
      goldReceived = GetTargetTradeMoney(),
      itemsGiven = Items(GetTradePlayerItemLink, GetTradePlayerItemInfo),
      itemsReceived = Items(GetTradeTargetItemLink, GetTradeTargetItemInfo),
    }
  end
end)

ns.On("UI_INFO_MESSAGE", function(_, message)
  if message == ERR_TRADE_COMPLETE and offer then
    ns.Record("trade", offer)
    offer = nil
  end
end)
