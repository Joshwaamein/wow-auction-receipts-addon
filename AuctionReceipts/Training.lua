-- Records what a trainer charged for a lesson. Following Journalator, a
-- lesson counts as bought once the trainer stops offering it and the
-- character's gold has fallen by its cost.

local _, ns = ...

-- Lessons asked for, held until the game shows they were bought.
local asked = {}
-- The character's gold when the first of those lessons was asked for, less
-- the cost of each one recorded since.
local expected = 0

-- A lesson's name, the text the trainer's window shows after it (a spell's
-- rank, for one) and whether the trainer is offering it. Where lessons share
-- a name that text tells them apart, so a lesson is known by the two together.
local function Lesson(index)
  local name, state, _, _, rank = GetTrainerServiceInfo(index)
  return name, rank ~= "" and rank or nil, state == "available"
end

local function StillOffered(lesson)
  for index = 1, GetNumTrainerServices() do
    local name, rank, offered = Lesson(index)
    if offered and name == lesson.item and rank == lesson.rank then
      return true
    end
  end
  return false
end

local function Held(name, rank)
  for _, lesson in ipairs(asked) do
    if lesson.item == name and lesson.rank == rank then
      return true
    end
  end
  return false
end

hooksecurefunc("BuyTrainerService", function(index)
  local name, rank, offered = Lesson(index)
  -- Asking again for a lesson that is already held buys it once.
  if not offered or Held(name, rank) then
    return
  end
  if #asked == 0 then
    expected = GetMoney()
  end
  -- GetTrainerServiceCost returns two values; only the cost is wanted.
  local cost = GetTrainerServiceCost(index)
  table.insert(asked, {
    item = name,
    rank = rank,
    skill = GetTrainerServiceSkillLine(index),
    cost = cost,
    trainer = UnitName("npc"),
  })
end)

local function Confirm()
  local waiting = {}
  for _, lesson in ipairs(asked) do
    if not StillOffered(lesson) and expected - GetMoney() >= lesson.cost then
      expected = expected - lesson.cost
      ns.Record("training", lesson)
    else
      table.insert(waiting, lesson)
    end
  end
  asked = waiting
end

ns.On("PLAYER_MONEY", Confirm)

-- Journalator looks a frame after the trainer's list changes, and so does
-- this.
ns.On("TRAINER_UPDATE", function()
  C_Timer.After(0, Confirm)
end)

-- Anything still held when the trainer's window closes is dropped.
ns.On("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", function(interaction)
  if interaction == Enum.PlayerInteractionType.Trainer then
    asked = {}
  end
end)
