-- Records the cost of a flight. Journalator counts a flight as taken when
-- the flight map closes after a destination was picked. The game can refuse
-- a pick and still close the map, so a flight with a cost is recorded only
-- once the character is seen on the flight or its gold is seen to have fallen.

local _, ns = ...

-- How long, in seconds, after the flight map closes the game is given to
-- take the cost. A guess: the time it takes has not been measured in the game.
local PAY_WAIT = 5

-- The flight most recently picked, with the character's gold at the pick
-- and, once the flight map has closed, when it closed.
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
  local purse = GetMoney()
  if purse >= cost then
    pending = { flight = { from = CurrentNodeName(), to = TaxiNodeName(slot), cost = cost }, purse = purse }
  end
end)

local function RecordPending()
  ns.Record("flight", pending.flight)
  pending = nil
end

-- Whether the game says the character is on a flight. A client without the
-- function says nothing, and the gold is then the only proof.
local function OnFlight()
  return UnitOnTaxi ~= nil and UnitOnTaxi("player")
end

-- Looks for proof that the flight picked was taken. Being on the flight is
-- proof whenever it is seen, since the game can report the gold late or not
-- at all. A flight that costs nothing moves no gold to wait for.
local function Settle()
  if OnFlight() then
    RecordPending()
    return
  end
  -- The gold is only looked at once the flight map has closed.
  if not pending.closed then
    return
  end
  -- Gold that moves long after the map closed is not the flight's.
  if GetTime() - pending.closed > PAY_WAIT then
    pending = nil
  elseif pending.flight.cost == 0 or GetMoney() < pending.purse then
    RecordPending()
  end
end

ns.On("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", function(interaction)
  if interaction ~= Enum.PlayerInteractionType.TaxiNode or not pending then
    return
  end
  -- The first closing after the pick starts the wait. A later one must not
  -- start it again for a pick the game refused.
  pending.closed = pending.closed or GetTime()
  Settle()
end)

local function SettlePending()
  if pending then
    Settle()
  end
end

ns.On("PLAYER_MONEY", SettlePending)

-- The game takes control of the character as a flight starts.
ns.On("PLAYER_CONTROL_LOST", SettlePending)
