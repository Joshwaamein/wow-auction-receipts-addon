-- Records mail with other players: gold and items sent, gold collected, and
-- charges paid to collect a mail. Following Journalator, each is held until
-- the game says it worked.

local _, ns = ...

-- The mail most recently sent, held until the game answers.
local sending
-- The gold taken and the charges paid that the game has yet to answer, in
-- the order they were asked for. Each keeps when it was asked for beside
-- what will be recorded. Holding only the latest would lose a take when a
-- second is made before the first is answered.
local takes = {}

-- How long, in seconds, the game is given to answer a take. A guess: the
-- time an answer takes has not been measured in the game.
local ANSWER_WAIT = 5

-- Forgets the takes the game has left unanswered for longer than the wait,
-- so that none is recorded on the answer to a later one. A take asked for
-- moments ago is kept, since its answer may be on its way.
local function ForgetUnanswered()
  local waiting = {}
  for _, held in ipairs(takes) do
    if GetTime() - held.asked <= ANSWER_WAIT then
      table.insert(waiting, held)
    end
  end
  takes = waiting
end

local function HoldTake(take)
  table.insert(takes, { asked = GetTime(), take = take })
end

local function Attachments()
  local items = {}
  for slot = 1, ATTACHMENTS_MAX_SEND do
    local link = GetSendMailItemLink(slot)
    if link then
      local _, _, _, count = GetSendMailItem(slot)
      table.insert(items, { link = link, count = count })
    end
  end
  return items
end

hooksecurefunc("SendMail", function(recipient)
  sending = {
    other = recipient,
    gold = GetSendMailMoney(),
    cod = GetSendMailCOD(),
    -- Stored as the game gives it. Journalator takes it to include the gold.
    sendPrice = GetSendMailPrice(),
    items = Attachments(),
  }
end)

ns.On("MAIL_SEND_SUCCESS", function()
  if sending then
    ns.Record("mailSent", sending)
    sending = nil
  end
end)

local function Take(mailIndex, paysCharge)
  ForgetUnanswered()
  local _, _, sender, _, gold, charge, _, _, _, _, _, canReply = GetInboxHeaderInfo(mailIndex)
  -- Only mail from another player can be replied to.
  if not canReply then
    return
  end
  if paysCharge and charge > 0 then
    HoldTake({ kind = "codPaid", other = sender, cost = charge })
  elseif not paysCharge and gold > 0 then
    HoldTake({ kind = "mailCollected", other = sender, gold = gold })
  end
end

hooksecurefunc("TakeInboxMoney", function(mailIndex)
  Take(mailIndex, false)
end)

hooksecurefunc("TakeInboxItem", function(mailIndex)
  Take(mailIndex, true)
end)

hooksecurefunc("AutoLootMailItem", function(mailIndex)
  Take(mailIndex, true)
end)

-- The place of the oldest take an answer can be for. Taking an item reports
-- its id and taking gold reports none, so a report with an id is not the
-- answer to taking gold. Passing over such a take, and not dropping the
-- answer, keeps a charge paid after it from being lost.
local function OldestFor(itemID)
  for index, held in ipairs(takes) do
    if not (itemID and held.take.kind == "mailCollected") then
      return index
    end
  end
end

ns.On("MAIL_SUCCESS", function(itemID)
  -- The game answers takes in the order they were asked for, so an answer
  -- is for the oldest take still held that it can be for. One held past the
  -- wait is forgotten first, so that this answer is not taken for its own.
  ForgetUnanswered()
  local index = OldestFor(itemID)
  if not index then
    return
  end
  local answered = table.remove(takes, index)
  ns.Record(answered.take.kind, answered.take)
end)

-- The game refused a mail or a take and does not say which. The mail being
-- sent is forgotten, and so is the oldest take still held.
ns.On("MAIL_FAILED", function()
  sending = nil
  ForgetUnanswered()
  table.remove(takes, 1)
end)

ns.On("MAIL_CLOSED", ForgetUnanswered)
