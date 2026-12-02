-- Records mail with other players: gold and items sent, gold collected, and
-- charges paid to collect a mail. Following Journalator, each is held until
-- the game says it worked.

local _, ns = ...

-- The mail most recently sent, and the gold most recently taken or charge
-- most recently paid. Each is held until the game answers.
local sending, taking
-- When the take being held was asked for.
local takeAsked = 0

-- How long, in seconds, the game is given to answer a take. A guess: the
-- time an answer takes has not been measured in the game.
local ANSWER_WAIT = 5

-- Forgets a take the game has left unanswered for longer than the wait, so
-- that it is not recorded on the answer to a later one. A take asked for
-- moments ago is kept, since its answer may be on its way.
local function ForgetUnanswered()
  if taking and GetTime() - takeAsked > ANSWER_WAIT then
    taking = nil
  end
end

local function HoldTake(take)
  taking, takeAsked = take, GetTime()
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

ns.On("MAIL_SUCCESS", function(itemID)
  -- Taking an item reports its id and taking gold reports none, so a report
  -- with an id is not the answer to taking gold.
  if not taking or (taking.kind == "mailCollected" and itemID) then
    return
  end
  ns.Record(taking.kind, taking)
  taking = nil
end)

ns.On("MAIL_FAILED", function()
  sending, taking = nil, nil
end)

ns.On("MAIL_CLOSED", ForgetUnanswered)
