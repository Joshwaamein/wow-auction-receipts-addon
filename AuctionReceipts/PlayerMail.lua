-- Records mail with other players: gold and items sent, gold collected, and
-- charges paid to collect a mail. Following Journalator, each is held until
-- the game says it worked.

local _, ns = ...

-- The mail most recently sent, held until the game answers.
local sending
-- The gold taken and the charges paid that the game has yet to answer, in
-- the order they were asked for. Each keeps when it was asked for and which
-- mail it is for beside what will be recorded. Holding only the latest would
-- lose a take when a second is made before the first is answered.
local takes = {}

-- How long, in seconds, the game is given to answer a take. A guess: the
-- time an answer takes has not been measured in the game.
local ANSWER_WAIT = 5

-- Forgets the takes asked for before the one at place that the game has
-- left unanswered for longer than the wait. The one at place and any after
-- it are kept however long they have been held.
local function ForgetUnansweredBefore(place)
  local waiting = {}
  for index, held in ipairs(takes) do
    if index >= place or GetTime() - held.asked <= ANSWER_WAIT then
      table.insert(waiting, held)
    end
  end
  takes = waiting
end

-- Forgets the takes the game has left unanswered for longer than the wait,
-- so that none is recorded on the answer to a later one. A take asked for
-- moments ago is kept, since its answer may be on its way.
local function ForgetUnanswered()
  ForgetUnansweredBefore(#takes + 1)
end

-- Whether two held takes are one and the same: a second click on a mail
-- before the game answered the first. A mail moves up a place when one
-- before it leaves the inbox, so the place alone could be another mail's.
-- The inbox must hold what it did, by both of the game's counts, and the
-- take must read the same. When in doubt the two are kept apart, so that no
-- real take is lost.
local function IsSameTake(a, b)
  return a.mail == b.mail and a.shown == b.shown and a.total == b.total and a.take.kind == b.take.kind
    and a.take.other == b.take.other and a.take.gold == b.take.gold and a.take.cost == b.take.cost
end

-- Holds a take with the mail it is for. One asked for again takes the place
-- of the one waiting, where it stood in the order. Holding both would leave
-- a spare to be recorded on a later answer: the same gold in the record twice.
-- Takes left unanswered past the wait are forgotten first. That is done here
-- and not on every click: a click that holds nothing forgets nothing, so
-- that a take whose answer comes late is still recorded.
local function HoldTake(mailIndex, take)
  ForgetUnanswered()
  local shown, total = GetInboxNumItems()
  local asked = { asked = GetTime(), mail = mailIndex, shown = shown, total = total, take = take }
  for index, held in ipairs(takes) do
    if IsSameTake(held, asked) then
      takes[index] = asked
      return
    end
  end
  table.insert(takes, asked)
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
  local _, _, sender, _, gold, charge, _, _, _, _, _, canReply = GetInboxHeaderInfo(mailIndex)
  -- Only mail from another player can be replied to.
  if not canReply then
    return
  end
  if paysCharge and charge > 0 then
    HoldTake(mailIndex, { kind = "codPaid", other = sender, cost = charge })
  elseif not paysCharge and gold > 0 then
    HoldTake(mailIndex, { kind = "mailCollected", other = sender, gold = gold })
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

-- Whether an answer can be for a held take. Taking an item reports its id
-- and taking gold reports none, so a report with an id is not the answer to
-- taking gold.
local function CanBeFor(itemID, held)
  return not (itemID and held.take.kind == "mailCollected")
end

-- The place of the oldest take an answer can be for. Passing over a take it
-- cannot be for, and not dropping the answer, keeps a charge paid after it
-- from being lost.
local function OldestFor(itemID)
  for index, held in ipairs(takes) do
    if CanBeFor(itemID, held) then
      return index
    end
  end
end

-- The place of the newest take an answer can be for.
local function NewestFor(itemID)
  for index = #takes, 1, -1 do
    if CanBeFor(itemID, takes[index]) then
      return index
    end
  end
end

ns.On("MAIL_SUCCESS", function(itemID)
  local newest = NewestFor(itemID)
  if not newest then
    return
  end
  -- The game answers takes in the order they were asked for, so an answer
  -- is for the oldest take still held that it can be for. One held past the
  -- wait is forgotten first, so that this answer is not taken for its own.
  -- The newest take the answer can be for is never forgotten: none it could
  -- be for was asked for after that one, so however late the answer comes it
  -- is not a later take's.
  ForgetUnansweredBefore(newest)
  local answered = table.remove(takes, OldestFor(itemID))
  ns.Record(answered.take.kind, answered.take)
end)

-- The game refused a mail or a take and does not say which. The mail being
-- sent is forgotten, and so is the oldest take still held.
ns.On("MAIL_FAILED", function()
  sending = nil
  ForgetUnanswered()
  table.remove(takes, 1)
end)
