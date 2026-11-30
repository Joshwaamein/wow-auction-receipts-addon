-- Records what a repair cost. Following Journalator, the cost is the drop in
-- the repair bill once the character's gold has moved.

local _, ns = ...

-- The bill when a repair was asked for; nil when no repair is under way.
local bill
-- Whether the character's gold has changed since that repair was asked for.
local goldMoved = false

hooksecurefunc("RepairAllItems", function(guildPays)
  if guildPays or not CanMerchantRepair() then
    return
  end
  -- GetRepairAllCost returns two values; only the cost is wanted.
  local cost = GetRepairAllCost()
  if cost > 0 then
    bill, goldMoved = cost, false
  end
end)

ns.On("PLAYER_MONEY", function()
  goldMoved = true
end)

ns.On("UPDATE_INVENTORY_DURABILITY", function()
  if not bill or not goldMoved then
    return
  end
  local remaining = GetRepairAllCost()
  if remaining < bill then
    ns.Record("repair", { cost = bill - remaining })
    bill = nil
  else
    bill = remaining
  end
end)

-- The guild's gold paid for it, so the character spent nothing.
ns.On("GUILDBANK_UPDATE_MONEY", function()
  bill = nil
end)

ns.On("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", function(interaction)
  if interaction == Enum.PlayerInteractionType.Merchant then
    bill = nil
  end
end)
