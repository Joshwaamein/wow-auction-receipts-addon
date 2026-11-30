-- Keeps the record small enough for the game to load. A saved file holding
-- every entry as a table stops loading once it holds too many different
-- values, so the entries of each month are kept as one piece of packed text
-- in AuctionReceiptsDB.months. Entries recorded since the game last loaded
-- wait in the plain list, AuctionReceiptsDB.records, and join their months
-- at the next load.
--
-- Nothing here gives up an entry. A month's text is replaced only by text
-- that reads back the same, an entry leaves the plain list only once its
-- month's text holds it, and text that cannot be read is never written over.

local _, ns = ...

local UNDATED = "undated"

-- The entries read from each month's text, and the months whose text could
-- not be read.
local lists, unread = {}, {}
-- Every entry, oldest first, and what it was put together from.
local all, allRevision, allWaiting
local revision = 0

-- The game's own functions for packing values into text. Without them the
-- record stays a plain list, as it was before version 0.4.0.
local function CanPack()
  return type(C_EncodingUtil) == "table" and type(Enum.CompressionMethod) == "table"
end

local function Pack(list)
  local written = C_EncodingUtil.SerializeCBOR(list)
  local squeezed = written and C_EncodingUtil.CompressString(written, Enum.CompressionMethod.Deflate)
  return squeezed and C_EncodingUtil.EncodeBase64(squeezed)
end

local function Unpack(text)
  local squeezed = C_EncodingUtil.DecodeBase64(text)
  local written = squeezed and C_EncodingUtil.DecompressString(squeezed, Enum.CompressionMethod.Deflate)
  return written and C_EncodingUtil.DeserializeCBOR(written)
end

-- What fn makes of value, or nil when it fails.
local function Try(fn, value)
  local ok, result = pcall(fn, value)
  return ok and result or nil
end

local function Same(a, b)
  if type(a) ~= "table" or type(b) ~= "table" then
    return a == b
  end
  for key, value in pairs(a) do
    if not Same(value, b[key]) then
      return false
    end
  end
  for key in pairs(b) do
    if a[key] == nil then
      return false
    end
  end
  return true
end

-- The text to save for a list of entries. Nil when it cannot be made, or
-- when reading it back does not give the same entries.
local function Text(list)
  local text = Try(Pack, list)
  if type(text) == "string" and Same(Try(Unpack, text), list) then
    return text
  end
end

-- The month an entry is kept under. Entries for a month whose text cannot
-- be read are kept beside it, under the month's name with a number added.
local function MonthOf(record)
  if type(record) ~= "table" then
    return nil
  end
  local month = type(record.time) == "number" and date("%Y-%m", record.time) or UNDATED
  local key, number = month, 1
  while unread[key] do
    number = number + 1
    key = month .. "." .. number
  end
  return key
end

local function Complain(message, ...)
  geterrorhandler()("AuctionReceipts: " .. message:format(...))
end

-- Moves the entries waiting in the plain list into the text of their months.
local function Fold()
  local saved = AuctionReceiptsDB
  if not CanPack() or #saved.records == 0 then
    return
  end
  local grown = {}
  for _, record in ipairs(saved.records) do
    local month = MonthOf(record)
    if month then
      if not grown[month] then
        grown[month] = {}
        for _, earlier in ipairs(lists[month] or {}) do
          table.insert(grown[month], earlier)
        end
      end
      table.insert(grown[month], record)
    end
  end
  local texts = {}
  for month, list in pairs(grown) do
    texts[month] = Text(list)
  end
  local waiting = {}
  for _, record in ipairs(saved.records) do
    local month = MonthOf(record)
    if not (month and texts[month]) then
      table.insert(waiting, record)
    end
  end
  for month, text in pairs(texts) do
    saved.months[month], lists[month] = text, grown[month]
  end
  saved.records = waiting
  revision = revision + 1
  if #waiting > 0 then
    Complain("%d entries could not be packed and stay in the plain list.", #waiting)
  end
end

-- Reads the saved months, then folds in what was waiting. Run once the
-- saved record has loaded.
function ns.LoadArchive()
  local saved = AuctionReceiptsDB
  lists, unread = {}, {}
  revision = revision + 1
  if type(saved.months) ~= "table" then
    if saved.months ~= nil then
      saved.setAside = type(saved.setAside) == "table" and saved.setAside or { saved.setAside }
      table.insert(saved.setAside, saved.months)
    end
    saved.months = {}
  end
  for month, text in pairs(saved.months) do
    local list = CanPack() and type(text) == "string" and Try(Unpack, text)
    if type(list) == "table" then
      lists[month] = list
    else
      unread[month] = true
      Complain("the entries saved for %s could not be read. They have been left as they are.", tostring(month))
    end
  end
  Fold()
end

-- Every entry in the record, oldest first: the months in order, then what
-- is waiting in the plain list. The list returned is for reading only, and
-- a new one is made whenever the record changes.
function ns.Records()
  local waiting = AuctionReceiptsDB.records
  if all and allRevision == revision and allWaiting == #waiting then
    return all
  end
  local months = {}
  for month in pairs(lists) do
    table.insert(months, month)
  end
  table.sort(months)
  all = {}
  for _, month in ipairs(months) do
    for _, record in ipairs(lists[month]) do
      table.insert(all, record)
    end
  end
  for _, record in ipairs(waiting) do
    -- Something in the list that is not an entry stays saved and is not shown.
    if type(record) == "table" then
      table.insert(all, record)
    end
  end
  allRevision, allWaiting = revision, #waiting
  return all
end

-- Removes the given entries from the record for good, and returns how many
-- went. Either all of them go or none do: when a month's text cannot be
-- rewritten without them, nothing changes and nil is returned with the month.
function ns.Delete(entries)
  local saved = AuctionReceiptsDB
  local going = {}
  for _, record in ipairs(entries) do
    going[record] = true
  end
  local function Without(list)
    local left = {}
    for _, record in ipairs(list) do
      if not going[record] then
        table.insert(left, record)
      end
    end
    return left, #list - #left
  end

  local shrunk, texts, gone = {}, {}, 0
  for month, list in pairs(lists) do
    local left, removed = Without(list)
    if removed > 0 then
      -- A month left with no entries has its text removed.
      local text = #left > 0 and Text(left)
      if #left > 0 and not text then
        return nil, month
      end
      shrunk[month], texts[month], gone = left, text, gone + removed
    end
  end
  local waiting, removed = Without(saved.records)
  for month, left in pairs(shrunk) do
    if texts[month] then
      saved.months[month], lists[month] = texts[month], left
    else
      saved.months[month], lists[month] = nil, nil
    end
  end
  saved.records = waiting
  revision = revision + 1
  return gone + removed
end
