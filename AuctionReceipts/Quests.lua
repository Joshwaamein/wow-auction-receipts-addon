-- Records what handing in a quest gave or cost. The game reports a quest's
-- rewards in separate events, so following Journalator they are gathered for
-- two seconds after the hand-in before the quest is recorded.

local _, ns = ...

local REWARD_WAIT = 2 -- Seconds. Journalator waits as long.

local CHANGES = {
  { sign = 1, pattern = ns.Capture(FACTION_STANDING_INCREASED) },
  { sign = 1, pattern = ns.Capture(FACTION_STANDING_INCREASED_ACCOUNT_WIDE) },
  { sign = -1, pattern = ns.Capture(FACTION_STANDING_DECREASED) },
  { sign = -1, pattern = ns.Capture(FACTION_STANDING_DECREASED_ACCOUNT_WIDE) },
}

-- Quests handed in and waiting for their rewards, by quest id.
local pending = {}
-- The quest most recently handed in, while it is waiting. Journalator puts
-- reputation changes down to that quest, and so does this.
local latest
-- Items and currencies received for a quest, by quest id, each with when it
-- was received. Kept apart from the hand-in so that it does not matter which
-- the game reports first.
local received = {}
-- The quests whose hand-in has been dealt with since the game started, by
-- quest id. Only one of these can have rewards left over from that hand-in.
local finished = {}
-- Reputation changes seen while no quest was waiting, oldest first.
local early = {}

local function Receive(questID, list, reward)
  received[questID] = received[questID] or {}
  table.insert(received[questID], { at = GetTime(), list = list, reward = reward })
end

-- Discards what was received for a quest longer ago than the wait. A reward
-- the game reported after an earlier hand-in was recorded would otherwise be
-- given to the next hand-in of the same quest.
local function DiscardOld(questID)
  local recent = {}
  for _, seen in ipairs(received[questID] or {}) do
    if GetTime() - seen.at <= REWARD_WAIT then
      table.insert(recent, seen)
    end
  end
  received[questID] = recent
end

-- Takes what was received for a quest, as its lists of items and currencies.
local function TakeRewards(questID)
  local rewards = { items = {}, currencies = {} }
  for _, seen in ipairs(received[questID] or {}) do
    table.insert(rewards[seen.list], seen.reward)
  end
  received[questID] = nil
  return rewards
end

ns.On("QUEST_LOOT_RECEIVED", function(questID, link, count)
  Receive(questID, "items", { link = link, count = count })
end)

ns.On("QUEST_CURRENCY_LOOT_RECEIVED", function(questID, currencyID, count)
  Receive(questID, "currencies", { currencyID = currencyID, count = count })
end)

ns.On("CHAT_MSG_COMBAT_FACTION_CHANGE", function(text)
  -- Journalator skips text the game marks as secret, and so does this.
  if issecretvalue(text) then
    return
  end
  local now = GetTime()
  -- Changes too old to belong to a later hand-in are dropped, so the list
  -- does not grow through a session with no quests handed in.
  local recent = {}
  for _, seen in ipairs(early) do
    if now - seen.at <= REWARD_WAIT then
      table.insert(recent, seen)
    end
  end
  early = recent
  for _, change in ipairs(CHANGES) do
    local faction, amountText = text:match(change.pattern)
    local amount = ns.Number(amountText)
    if faction and amount then
      local gained = { faction = faction, amount = change.sign * amount }
      if latest then
        table.insert(pending[latest].reputation, gained)
      else
        table.insert(early, { at = now, gained = gained })
      end
      return
    end
  end
end)

local function Finish(questID)
  local quest = pending[questID]
  pending[questID] = nil
  if latest == questID then
    latest = nil
  end
  local rewards = TakeRewards(questID)
  finished[questID] = true
  -- Like Journalator, a quest that gave nothing and cost nothing is left out.
  if quest.money == 0 and quest.xp == 0 and #rewards.items + #rewards.currencies + #quest.reputation == 0 then
    return
  end
  ns.Record("quest", {
    quest = C_QuestLog.GetTitleForQuestID(questID),
    questID = questID,
    xp = quest.xp,
    gold = quest.money > 0 and quest.money or nil,
    cost = quest.money < 0 and -quest.money or nil,
    items = rewards.items,
    currencies = rewards.currencies,
    reputation = quest.reputation,
  })
end

ns.On("QUEST_TURNED_IN", function(questID, xp, money)
  -- The same quest handed in again is a new hand-in, so the earlier one is
  -- recorded first.
  if pending[questID] then
    Finish(questID)
  end
  -- Before a quest's first hand-in nothing can be left over, so whatever was
  -- received for it is kept however long ago the game reported it.
  if finished[questID] then
    DiscardOld(questID)
  end
  local quest = { xp = xp, money = money, reputation = {} }
  -- Journalator counts a change seen up to two seconds before a hand-in as
  -- part of it, and so does this.
  local now = GetTime()
  for _, seen in ipairs(early) do
    if now - seen.at <= REWARD_WAIT then
      table.insert(quest.reputation, seen.gained)
    end
  end
  early = {}
  pending[questID], latest = quest, questID
  -- So that the quest's name has loaded by the time the quest is recorded.
  C_QuestLog.RequestLoadQuestByID(questID)
  C_Timer.After(REWARD_WAIT, function()
    if pending[questID] == quest then
      Finish(questID)
    end
  end)
end)

-- Leaving the world can be a logout, which the wait would not outlast, so
-- like Journalator this leaves nothing waiting.
ns.On("PLAYER_LEAVING_WORLD", function()
  for questID in pairs(pending) do
    Finish(questID)
  end
end)
