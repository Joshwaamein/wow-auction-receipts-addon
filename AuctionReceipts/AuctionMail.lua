-- Records what the auction house sends by mail: purchases, sales, auctions
-- returned unsold and bids returned.
--
-- A mail is recorded on CLOSE_INBOX_ITEM, the event Journalator records on:
-- it fires as an emptied mail is removed from the inbox, so each mail is
-- stored once.

local _, ns = ...

local NOTHING_HELD = { money = 0 }

-- Mail that comes without an invoice is told apart by its subject.
local RETURNS = {
  { kind = "expired", subject = ns.Capture(AUCTION_EXPIRED_MAIL_SUBJECT) },
  { kind = "cancelled", subject = ns.Capture(AUCTION_REMOVED_MAIL_SUBJECT) },
  { kind = "outbid", subject = ns.Capture(AUCTION_OUTBID_MAIL_SUBJECT) },
}
local STACK = ns.Capture(AUCTION_MAIL_ITEM_STACK)

-- What each mail held at the last look at the inbox, by inbox index. Its
-- gold and items have already been taken by the time a mail closes.
local held = {}

local function FirstAttachmentLink(mailIndex)
  for slot = 1, ATTACHMENTS_MAX do
    local link = GetInboxItemLink(mailIndex, slot)
    if link then
      return link
    end
  end
end

ns.On("MAIL_INBOX_UPDATE", function()
  held = {}
  -- GetInboxNumItems returns two numbers; the parentheses keep the first.
  for mailIndex = 1, (GetInboxNumItems()) do
    -- Journalator asks for every invoice here so that the other player's
    -- name has loaded by the time the mail closes. This does the same.
    GetInboxInvoiceInfo(mailIndex)
    local _, _, _, _, money = GetInboxHeaderInfo(mailIndex)
    held[mailIndex] = { money = money, link = FirstAttachmentLink(mailIndex) }
  end
end)

local function RecordReturn(subject, contents)
  for _, returned in ipairs(RETURNS) do
    local lot = subject:match(returned.subject)
    if lot then
      local item, count = lot:match(STACK)
      ns.Record(returned.kind, {
        item = item or lot,
        count = ns.Number(count) or 1,
        link = contents.link,
        refund = contents.money > 0 and contents.money or nil,
      })
      return
    end
  end
end

ns.On("CLOSE_INBOX_ITEM", function(mailIndex)
  -- Removing this mail renumbers the inbox, so what was seen is dropped and
  -- a mail closing before the next look is recorded without it.
  local contents = held[mailIndex] or NOTHING_HELD
  held = {}

  local invoiceType, item, other, price, _, deposit, cut, _, _, _, count = GetInboxInvoiceInfo(mailIndex)
  if invoiceType == "buyer" then
    ns.Record("buy", { item = item, link = contents.link, count = count, price = price, other = other })
  elseif invoiceType == "seller" then
    ns.Record("sell", { item = item, count = count, price = price, deposit = deposit, cut = cut, other = other })
  elseif not invoiceType then
    local _, _, _, subject, _, _, _, _, _, _, _, canReply = GetInboxHeaderInfo(mailIndex)
    -- Without a subject there is nothing to tell a returned auction by. A
    -- player can give a mail the subject of one, and only a player's mail
    -- can be replied to.
    if subject and not canReply then
      RecordReturn(subject, contents)
    end
  end
end)
