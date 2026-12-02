-- Records what a repair cost. Following Journalator, the cost is the drop in
-- the repair bill once the character's gold has moved.

local _, ns = ...

-- The bill when a repair was asked for; nil when no repair is under way.
local bill
-- When that repair was asked for.
local billAsked = 0
-- Whether the character's gold has changed since that repair was asked for.
local goldMoved = false
-- Whether something since has said the game will not answer that request.
local doubted = false

-- How long, in seconds, the game is given to answer a request that is in
-- doubt. A guess: the time an answer takes has not been measured in the game.
local ANSWER_WAIT = 5

hooksecurefunc("RepairAllItems", function(guildPays)
  if not CanMerchantRepair() then
    return
  end
  -- The guild is paying, so a bill left from an earlier request is in doubt.
  if guildPays then
    doubted = true
    return
  end
  -- GetRepairAllCost returns two values; only the cost is wanted.
  local cost = GetRepairAllCost()
  if cost > 0 then
    bill, billAsked, goldMoved, doubted = cost, GetTime(), false, false
  end
end)

ns.On("PLAYER_MONEY", function()
  goldMoved = true
end)

-- Journalator ends a repair on this message. The game may still have
-- repaired what the character could pay for, so the bill is put in doubt.
-- Text the game marks as secret cannot be compared, so it is passed over.
ns.On("CHAT_MSG_SYSTEM", function(message)
  if not issecretvalue(message) and message == ERR_NOT_ENOUGH_MONEY then
    doubted = true
  end
end)

ns.On("UPDATE_INVENTORY_DURABILITY", function()
  -- A bill in doubt is answered at once or not at all. Left armed, it would
  -- record a later change in gold as a repair.
  if doubted and GetTime() - billAsked > ANSWER_WAIT then
    bill = nil
  end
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
