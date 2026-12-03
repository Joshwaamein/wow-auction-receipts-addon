-- Records an auction once the game confirms it was created. Recording when
-- the post is asked for would also record posts the game refuses.

local _, ns = ...

-- How long, in seconds, the game is given to confirm a post. A guess: the
-- time a confirmation takes has not been measured in the game.
local CONFIRM_WAIT = 5

-- The posts asked for and not yet confirmed, oldest first. Each keeps when it
-- was asked for beside what will be recorded. Keeping only the latest would
-- lose a post when a second is made before the first is confirmed.
local held = {}

-- Drops the posts the game has left unconfirmed for longer than the wait. A
-- post asked for moments ago is kept, since its confirmation may be on its way.
local function DropUnconfirmed()
  local waiting = {}
  for _, post in ipairs(held) do
    if GetTime() - post.asked <= CONFIRM_WAIT then
      table.insert(waiting, post)
    end
  end
  held = waiting
end

local function Hold(location, quantity, unitBid, unitPrice, deposit)
  -- A post left waiting would otherwise be recorded on a later post's second
  -- confirmation.
  DropUnconfirmed()
  table.insert(held, {
    asked = GetTime(),
    post = {
      item = C_Item.GetItemName(location),
      link = C_Item.GetItemLink(location),
      count = quantity,
      unitBid = unitBid,
      unitPrice = unitPrice,
      deposit = deposit,
    },
  })
end

-- These run straight after the game's own function, with the same arguments.
-- A post the game asks to have confirmed is confirmed with those arguments
-- too, so the confirming functions need no hook of their own.
hooksecurefunc(C_AuctionHouse, "PostItem", function(location, duration, quantity, bid, buyout)
  Hold(location, quantity, bid, buyout, C_AuctionHouse.CalculateItemDeposit(location, duration, quantity))
end)

hooksecurefunc(C_AuctionHouse, "PostCommodity", function(location, duration, quantity, unitPrice)
  local deposit = C_AuctionHouse.CalculateCommodityDeposit(C_Item.GetItemID(location), duration, quantity)
  Hold(location, quantity, nil, unitPrice, deposit)
end)

ns.On("AUCTION_HOUSE_AUCTION_CREATED", function()
  -- Each confirmation records the newest post still waiting. Taking the
  -- oldest would record a post the game refused in place of the real one
  -- made after it. One post of several items can create several auctions,
  -- and the first of its confirmations records the whole post.
  local newest = table.remove(held)
  if newest then
    ns.Record("post", newest.post)
  end
end)

-- The game says it refused a post. The refusal names no post. The game
-- answers posts in the order they were asked for, so it is taken to be for
-- the oldest one waiting. Removing the newest would drop a real post asked
-- for before the refusal arrived, and record the refused one in its place.
ns.On("AUCTION_HOUSE_POST_ERROR", function()
  table.remove(held, 1)
end)

ns.On("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", function(interaction)
  if interaction == Enum.PlayerInteractionType.Auctioneer then
    DropUnconfirmed()
  end
end)
