-- Records the cost of a flight. Following Journalator, a flight counts as
-- taken when the flight map closes after a destination was picked.

local _, ns = ...

-- The flight most recently picked, held until the flight map closes.
local pending

local function CurrentNodeName()
  for slot = 1, NumTaxiNodes() do
    if TaxiNodeGetType(slot) == "CURRENT" then
      return TaxiNodeName(slot)
    end
  end
end

hooksecurefunc("TakeTaxiNode", function(slot)
  -- The game ignores a pick that cannot be reached or paid for.
  if NumTaxiNodes() == 0 or TaxiNodeGetType(slot) ~= "REACHABLE" then
    return
  end
  local cost = TaxiNodeCost(slot)
  if GetMoney() >= cost then
    pending = { from = CurrentNodeName(), to = TaxiNodeName(slot), cost = cost }
  end
end)

ns.On("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", function(interaction)
  if interaction == Enum.PlayerInteractionType.TaxiNode and pending then
    ns.Record("flight", pending)
    pending = nil
  end
end)
