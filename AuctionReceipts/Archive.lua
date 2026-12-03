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
-- Every entry, those with no time first and then oldest first, and what it
-- was put together from.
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

-- Adds value to the saved list of things set aside for the player to look at.
local function SetAside(value)
  local saved = AuctionReceiptsDB
  if type(saved.setAside) ~= "table" then
    saved.setAside = { saved.setAside }
  end
  table.insert(saved.setAside, value)
end

-- How many places a list has, counted from the first up to the first gap.
local function Places(list)
  local places = 0
  for _ in ipairs(list) do
    places = places + 1
  end
  return places
end

-- What reading list from its first place to its first gap leaves behind:
-- whatever sits past the gap, in order, then whatever is under a key that
-- is not a place in a list.
local function Strays(list)
  local places, numbered, strays = Places(list), {}, {}
  for key in pairs(list) do
    if type(key) == "number" and (key < 1 or key > places or key % 1 ~= 0) then
      table.insert(numbered, key)
    end
  end
  table.sort(numbered)
  for _, key in ipairs(numbered) do
    table.insert(strays, list[key])
  end
  for key, value in pairs(list) do
    if type(key) ~= "number" then
      table.insert(strays, value)
    end
  end
  return strays
end

-- Sets aside what a rebuild of the plain list will not carry over. A rebuild
-- reads the list up to its first gap and keeps only entries, so what a
-- damaged or hand-edited list holds besides is set aside and not lost.
local function SetAsideAll(values)
  for _, value in ipairs(values) do
    SetAside(value)
  end
end

local function ReportSetAside(count)
  if count > 0 then
    Complain("%d things in the plain list were out of place and have been set aside.", count)
  end
end

-- Whether key is a place a list can have: a whole number of 1 or more.
local function IsPlace(key)
  return type(key) == "number" and key >= 1 and key % 1 == 0
end

-- The entries a damaged plain list holds, in the order of their places, and
-- everything else it holds: what is under a number first, in order, then
-- what is under any other key.
local function Sift(list)
  local places, numbered, entries, strays = {}, {}, {}, {}
  for key, value in pairs(list) do
    if IsPlace(key) and type(value) == "table" then
      table.insert(places, key)
    elseif type(key) == "number" then
      table.insert(numbered, key)
    end
  end
  table.sort(places)
  table.sort(numbered)
  for _, key in ipairs(places) do
    table.insert(entries, list[key])
  end
  for _, key in ipairs(numbered) do
    table.insert(strays, list[key])
  end
  for key, value in pairs(list) do
    if type(key) ~= "number" then
      table.insert(strays, value)
    end
  end
  return entries, strays
end

-- Moves the entries waiting in the plain list into the text of their months.
local function Fold()
  local saved = AuctionReceiptsDB
  -- Asked of the table itself: a list whose first place is empty can still
  -- hold something further on.
  if not CanPack() or next(saved.records) == nil then
    return
  end
  -- All that can fail is done before anything saved is changed, so that a
  -- failure leaves the record as it was.
  local aside = Strays(saved.records)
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
    else
      -- Something that is not an entry can never be packed. Left waiting, it
      -- would be reported at every load.
      table.insert(aside, record)
    end
  end
  local texts = {}
  for month, list in pairs(grown) do
    texts[month] = Text(list)
  end
  local waiting = {}
  for _, record in ipairs(saved.records) do
    local month = MonthOf(record)
    if month and not texts[month] then
      table.insert(waiting, record)
    end
  end
  SetAsideAll(aside)
  for month, text in pairs(texts) do
    saved.months[month], lists[month] = text, grown[month]
  end
  saved.records = waiting
  -- Raised before anything is reported, so that a report that fails cannot
  -- leave the list of entries made before the change in use.
  revision = revision + 1
  ReportSetAside(#aside)
  if #waiting > 0 then
    Complain("%d entries could not be packed and stay in the plain list.", #waiting)
  end
end

-- Whether what a month's text unpacked to is a list of entries and nothing
-- else: a table in every place from the first on, with no gap and nothing
-- under any other key. Only such a list can be copied whole and written back.
local function IsCleanList(list)
  if type(list) ~= "table" then
    return false
  end
  local held = 0
  for _, value in pairs(list) do
    if type(value) ~= "table" then
      return false
    end
    held = held + 1
  end
  return held == Places(list)
end

-- Mends the plain list when it has come back from disk damaged: with a gap
-- in it, or holding something that is not an entry. Run once the saved
-- record has loaded, before anything reads the list, whether or not the
-- game's packing functions are there. Every entry stays, in the order it was
-- in, so one past a gap is still shown. The rest is set aside. A list
-- damaged after this is handled by the collecting in Fold and in a delete.
function ns.MendRecords()
  local saved = AuctionReceiptsDB
  if IsCleanList(saved.records) then
    return
  end
  -- All that can fail is done before anything saved is changed, and what is
  -- set aside is saved before the list it came from is let go.
  local entries, strays = Sift(saved.records)
  SetAsideAll(strays)
  saved.records = entries
  ReportSetAside(#strays)
end

-- Reads the saved months, then folds in what was waiting. Run once the
-- saved record has loaded.
function ns.LoadArchive()
  local saved = AuctionReceiptsDB
  lists, unread = {}, {}
  revision = revision + 1
  if type(saved.months) ~= "table" then
    if saved.months ~= nil then
      SetAside(saved.months)
    end
    saved.months = {}
  end
  for month, text in pairs(saved.months) do
    local list = CanPack() and type(text) == "string" and Try(Unpack, text)
    if IsCleanList(list) then
      lists[month] = list
    else
      unread[month] = true
      Complain("the entries saved for %s could not be read. They have been left as they are.", tostring(month))
    end
  end
  Fold()
end

local function HasTime(record)
  return type(record.time) == "number"
end

-- Every entry, put together afresh. An entry with no time cannot be placed
-- among the others and must not pass for the newest, so those come first.
local function Gather(waiting)
  local months = {}
  for month in pairs(lists) do
    table.insert(months, month)
  end
  table.sort(months)
  local gathered, timed = {}, {}
  local function Place(record)
    table.insert(HasTime(record) and timed or gathered, record)
  end
  for _, month in ipairs(months) do
    for _, record in ipairs(lists[month]) do
      Place(record)
    end
  end
  for _, record in ipairs(waiting) do
    -- Something in the list that is not an entry stays saved and is not shown.
    if type(record) == "table" then
      Place(record)
    end
  end
  for _, record in ipairs(timed) do
    table.insert(gathered, record)
  end
  return gathered
end

-- Puts the entries that have joined the plain list since the last look on
-- the end of the list already made. False, with nothing added, when one of
-- them has no time and so belongs at the front. The list is read up to
-- places, its first gap, as it is when every entry is put together afresh.
local function Extend(waiting, places)
  local added = {}
  for index = allWaiting + 1, places do
    local record = waiting[index]
    if type(record) == "table" then
      if not HasTime(record) then
        return false
      end
      table.insert(added, record)
    end
  end
  for _, record in ipairs(added) do
    table.insert(all, record)
  end
  return true
end

-- Every entry in the record: those with no time, then the rest oldest first,
-- the months in order and then what is waiting in the plain list. The list
-- returned is for reading only. Entries recorded since it was made are put
-- on its end, so that what was worked out from it need only take in the new
-- ones. After any other change to the record a new list is made.
function ns.Records()
  local waiting = AuctionReceiptsDB.records
  -- Counted to the first gap, as a delete and a fresh list read it. The
  -- length the language gives for a list with a gap can be past the gap.
  local places = Places(waiting)
  local onlyGrown = all and allRevision == revision and places >= allWaiting
  if not (onlyGrown and Extend(waiting, places)) then
    all = Gather(waiting)
  end
  allRevision, allWaiting = revision, places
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
    -- Counted one by one: the length of a list with a gap is not to be
    -- trusted.
    local left, removed = {}, 0
    for _, record in ipairs(list) do
      if going[record] then
        removed = removed + 1
      else
        table.insert(left, record)
      end
    end
    return left, removed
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
  -- Collected before anything saved is changed, so that a failure here
  -- leaves the record as it was.
  local strays = Strays(saved.records)
  SetAsideAll(strays)
  for month, left in pairs(shrunk) do
    if texts[month] then
      saved.months[month], lists[month] = texts[month], left
    else
      saved.months[month], lists[month] = nil, nil
    end
  end
  saved.records = waiting
  -- Raised before anything is reported, so that a report that fails cannot
  -- leave the list of entries made before the delete in use.
  revision = revision + 1
  ReportSetAside(#strays)
  return gone + removed
end
