-- Turns the record into the lines the window shows: the entries themselves,
-- totals by group, or what each item did at the auction house.

local _, ns = ...

local DAY = 24 * 60 * 60

-- How far back the window can look.
ns.PERIODS = {
  { name = "All time" },
  { name = "Last year", seconds = 365 * DAY },
  { name = "Last 30 days", seconds = 30 * DAY },
  { name = "Last 7 days", seconds = 7 * DAY },
  { name = "Last 24 hours", seconds = DAY },
  { name = "Last hour", seconds = 60 * 60 },
}

local function Count(entries)
  return entries == 1 and "1 entry" or entries .. " entries"
end
ns.Count = Count

-- What is left of the gold gained once the gold spent is taken off, in
-- words: a profit, or a loss.
local function Net(copper)
  return copper < 0 and "loss " .. ns.FormatMoney(-copper) or "profit " .. ns.FormatMoney(copper)
end
ns.Net = Net

-- What one bar of a chart can stand for, shortest first: about how long it
-- lasts, and the name its entries are gathered under. The names sort in
-- order of time.
local UNITS = {
  { each = "five-minute span", seconds = 5 * 60, key = function(at)
    local minute = tonumber(date("%M", at))
    return date("%Y-%m-%d %H:", at) .. ("%02d"):format(minute - minute % 5)
  end },
  { each = "hour", seconds = 60 * 60, key = function(at) return date("%Y-%m-%d %H:00", at) end },
  { each = "day", seconds = DAY, key = function(at) return date("%Y-%m-%d", at) end },
  { each = "month", seconds = 30 * DAY, key = function(at) return date("%Y-%m", at) end },
}
-- The most bars a chart is given before it moves to a longer unit.
local MOST_BARS = 62

-- Profit and loss over time, as the bars of a chart: one for each unit of
-- time from since, or from the earliest entry when there is no since, up to
-- now. Each bar has the gold gained and spent in it, the difference (net),
-- and the difference added up from the first bar (running). A stretch with
-- no entries still gets its bar. Entries with no time are counted apart.
function ns.Series(entries, since, now)
  local dated, first, undated = {}, since, 0
  for _, record in ipairs(entries) do
    if type(record.time) ~= "number" then
      undated = undated + 1
    else
      table.insert(dated, record)
      if not since and (not first or record.time < first) then
        first = record.time
      end
    end
  end
  local unit = UNITS[#UNITS]
  for _, candidate in ipairs(UNITS) do
    if first and (now - first) / candidate.seconds <= MOST_BARS then
      unit = candidate
      break
    end
  end
  local series = {
    each = unit.each, bars = {}, undated = undated, best = 0, worst = 0, last = 0,
    range = { net = { top = 0, bottom = 0 }, running = { top = 0, bottom = 0 } },
  }
  if not first then
    return series
  end
  local byName = {}
  local function Bar(at)
    local name = unit.key(at)
    if not byName[name] then
      byName[name] = { name = name, gained = 0, spent = 0, count = 0 }
      table.insert(series.bars, byName[name])
    end
    return byName[name]
  end
  -- Half a unit at a time, so that none is stepped over when a month is
  -- short or the clocks change.
  local at = first
  while at < now do
    Bar(at)
    at = at + unit.seconds / 2
  end
  Bar(now)
  for _, record in ipairs(dated) do
    local gained, spent = ns.Gold(record)
    local bar = Bar(record.time)
    bar.gained, bar.spent, bar.count = bar.gained + gained, bar.spent + spent, bar.count + 1
  end
  table.sort(series.bars, function(a, b) return a.name < b.name end)
  local running = 0
  for index, bar in ipairs(series.bars) do
    bar.net = bar.gained - bar.spent
    running = running + bar.net
    bar.running = running
    series.best = index == 1 and bar.net or math.max(series.best, bar.net)
    series.worst = index == 1 and bar.net or math.min(series.worst, bar.net)
    for mode, range in pairs(series.range) do
      range.top, range.bottom = math.max(range.top, bar[mode]), math.min(range.bottom, bar[mode])
    end
  end
  series.last = running
  return series
end

-- The average price paid or received for one.
local function Each(side)
  return ns.FormatMoney(math.floor(side.total / side.count + 0.5))
end

local function EntryLines(entries)
  local lines = {}
  -- Newest first.
  for index = #entries, 1, -1 do
    table.insert(lines, ns.Line(entries[index], "  "))
  end
  return lines
end

local function TotalLines(entries, group)
  local lines = {}
  local _, groups = ns.Totals(entries, group)
  for _, total in ipairs(groups) do
    table.insert(lines, ("%s: gained %s, spent %s, %s (%s)"):format(total.name, ns.FormatMoney(total.gained),
      ns.FormatMoney(total.spent), Net(total.gained - total.spent), Count(total.count)))
  end
  return lines
end

local function ItemLines(entries)
  local lines = {}
  for item, stats in pairs(ns.Tally(entries)) do
    local parts = {}
    if stats.sold.count > 0 then
      table.insert(parts, ("sold %d at %s each"):format(stats.sold.count, Each(stats.sold)))
    end
    if stats.failed > 0 then
      table.insert(parts, ("%d came back unsold"):format(stats.failed))
    end
    local rate = ns.SaleRate(stats)
    if rate then
      table.insert(parts, ("%d%% sold"):format(math.floor(rate * 100 + 0.5)))
    end
    if stats.bought.count > 0 then
      table.insert(parts, ("bought %d at %s each"):format(stats.bought.count, Each(stats.bought)))
    end
    table.insert(lines, item .. ": " .. table.concat(parts, ", "))
  end
  table.sort(lines)
  return lines
end

-- What the window can show, each with how its lines are made.
ns.VIEWS = { { name = "Entries", lines = EntryLines } }
for _, group in ipairs(ns.GROUPS) do
  table.insert(ns.VIEWS, {
    name = "Totals by " .. group.name:lower(),
    lines = function(entries) return TotalLines(entries, group) end,
  })
end
table.insert(ns.VIEWS, { name = "Auction items", lines = ItemLines })
-- A chart is drawn in place of lines. What it draws is a bar's net or its
-- running total.
local function NoLines() return {} end
table.insert(ns.VIEWS, { name = "Profit and loss chart", chart = "net", lines = NoLines })
table.insert(ns.VIEWS, { name = "Running profit chart", chart = "running", lines = NoLines })

-- The characters with entries in the record, in order. Each is named with
-- its realm, so two characters with one name are listed apart.
function ns.Characters(records)
  local names, seen = {}, {}
  for _, record in ipairs(records) do
    local name = ns.Character(record)
    if not seen[name] then
      seen[name] = true
      table.insert(names, name)
    end
  end
  table.sort(names)
  return names
end

-- What the window shows for chosen, which holds a period and a view and may
-- hold a character, a category and words to look for: a line summing up the
-- entries picked, the lines of the view, and the entries themselves.
function ns.Report(records, chosen)
  local now = time()
  local since = chosen.period.seconds and now - chosen.period.seconds
  local entries = ns.Select(records, {
    since = since,
    char = chosen.char,
    category = chosen.category,
    text = chosen.text,
  })
  local all = ns.Totals(entries, ns.GROUPS[1])
  local summary = ("%s. Gained %s, spent %s, %s."):format(Count(#entries), ns.FormatMoney(all.gained),
    ns.FormatMoney(all.spent), Net(all.gained - all.spent))
  -- A chart view is also given the bars to draw.
  local series = chosen.view.chart and ns.Series(entries, since, now) or nil
  return summary, chosen.view.lines(entries), entries, series
end
