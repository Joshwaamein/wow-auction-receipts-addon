-- The record as lines of text, with menus for what is shown, a search box,
-- an export to CSV and the addon's options. All of it sits in one panel,
-- which is shown in the addon's own window or in a tab of the game's auction
-- house window. Each is built the first time it is asked for.

local _, ns = ...

local ROWS, ROW_HEIGHT = 20, 16
local WIDTH, HEIGHT = 720, 440
-- The height of the window's title bar, which the panel sits below.
local TITLE_HEIGHT = 24

-- What the window is showing. Journalator's window also opens on the last
-- thirty days.
local chosen = { view = ns.VIEWS[1], period = ns.PERIODS[3] }
local window, panel, tabFrame, tabTried, summary, scroll, exportWindow, exportBox
-- The size of the panel where it is on show. It is worked out from sizes
-- that were set by number, because the game may not have laid the panel out
-- yet when the chart is first drawn.
local panelWidth, panelHeight = WIDTH, HEIGHT - TITLE_HEIGHT
local rows = {}
-- The lines of the view on show, and the entries they were made from.
local lines, entries = {}, {}

-- The chart: a bar for each stretch of time, up from a line for a profit
-- and down from it for a loss. It sits where the lines do, with room on the
-- left for what the top and bottom of it stand for.
local CHART_TOP, CHART_BOTTOM, CHART_LEFT, CHART_RIGHT = 112, 30, 120, 40
local PROFIT, LOSS = { 0.2, 0.8, 0.2 }, { 0.9, 0.2, 0.2 }
local chart, caption, zeroLine
local scale, columns = {}, {}

-- The figures of the bar the pointer is on.
local function ShowBar(column)
  local bar = column.bar
  GameTooltip:SetOwner(column, "ANCHOR_TOP")
  GameTooltip:AddLine(bar.name)
  GameTooltip:AddLine(("Gained %s, spent %s"):format(ns.FormatMoney(bar.gained), ns.FormatMoney(bar.spent)),
    1, 1, 1)
  GameTooltip:AddLine(("In this %s: %s"):format(column.each, ns.Net(bar.net)), 1, 1, 1)
  GameTooltip:AddLine(("Added up so far: %s"):format(ns.Net(bar.running)), 1, 1, 1)
  GameTooltip:AddLine(ns.Count(bar.count), 1, 1, 1)
  GameTooltip:Show()
end

-- The place for one bar, as tall as the chart so that pointing anywhere
-- above or below a bar finds it. Made the first time a chart needs it.
local function Column(index)
  local column = columns[index]
  if not column then
    column = CreateFrame("Frame", nil, chart)
    column.fill = column:CreateTexture(nil, "ARTWORK")
    column:EnableMouse(true)
    column:SetScript("OnEnter", ShowBar)
    column:SetScript("OnLeave", function() GameTooltip:Hide() end)
    columns[index] = column
  end
  return column
end

local function BuildChart()
  chart = CreateFrame("Frame", "AuctionReceiptsChart", panel)
  chart:SetPoint("TOPLEFT", CHART_LEFT, -CHART_TOP)
  chart:SetPoint("BOTTOMRIGHT", -CHART_RIGHT, CHART_BOTTOM)
  -- Above the list, so that the bars are what the pointer finds.
  chart:SetFrameLevel(scroll:GetFrameLevel() + 5)
  local function Label(point, corner, x, y)
    local label = chart:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    label:SetPoint(point, chart, corner, x, y)
    return label
  end
  -- Two lines of words above the bars, wrapped to the width of the panel.
  caption = Label("TOPLEFT", "TOPLEFT", 16 - CHART_LEFT, CHART_TOP - 84)
  caption:SetJustifyH("LEFT")
  caption:SetWordWrap(true)
  scale.top = Label("TOPRIGHT", "TOPLEFT", -6, 0)
  scale.bottom = Label("BOTTOMRIGHT", "BOTTOMLEFT", -6, 0)
  scale.zero = Label("RIGHT", "BOTTOMLEFT", -6, 0)
  scale.first = Label("TOPLEFT", "BOTTOMLEFT", 0, -4)
  scale.last = Label("TOPRIGHT", "BOTTOMRIGHT", 0, -4)
  zeroLine = chart:CreateTexture(nil, "ARTWORK")
  zeroLine:SetColorTexture(1, 1, 1, 0.5)
  zeroLine:SetHeight(1)
  chart:Hide()
end

-- What the chart says above its bars.
local function Caption(series, mode)
  local bars = series.bars
  if #bars == 0 then
    return "No entries with a time to chart."
  end
  local text
  if mode == "running" then
    text = ("Profit added up from %s, a bar for each %s. Ends at %s."):format(bars[1].name, series.each,
      ns.Net(series.last))
  else
    text = ("Profit or loss in each %s. Best: %s. Worst: %s."):format(series.each, ns.Net(series.best),
      ns.Net(series.worst))
  end
  if series.undated > 0 then
    text = text .. (" Left out, having no time: %s."):format(ns.Count(series.undated))
  end
  return text .. " Point at a bar for its figures."
end

-- Draws the bars of series. mode is the figure each bar stands for: its own
-- profit or loss ("net"), or the profit added up so far ("running").
local function DrawChart(series, mode)
  local bars = series.bars
  local width = panelWidth - CHART_LEFT - CHART_RIGHT
  local height = panelHeight - CHART_TOP - CHART_BOTTOM
  local range = series.range[mode]
  local span = math.max(range.top - range.bottom, 1)
  -- How far up the chart the line for no profit and no loss is.
  local zero = -range.bottom / span * height
  local each = width / math.max(#bars, 1)
  for index, bar in ipairs(bars) do
    local column, value = Column(index), bar[mode]
    column.bar, column.each = bar, series.each
    column:ClearAllPoints()
    column:SetPoint("BOTTOMLEFT", chart, "BOTTOMLEFT", (index - 1) * each, 0)
    column:SetSize(math.max(each - 1, 1), height)
    local fill = column.fill
    fill:ClearAllPoints()
    if value == 0 then
      fill:Hide()
    else
      local colour, edge = value > 0 and PROFIT or LOSS, value > 0 and "BOTTOM" or "TOP"
      fill:SetColorTexture(colour[1], colour[2], colour[3], 1)
      fill:SetPoint(edge .. "LEFT", column, "BOTTOMLEFT", 0, zero)
      fill:SetPoint(edge .. "RIGHT", column, "BOTTOMRIGHT", 0, zero)
      fill:SetHeight(math.max(math.abs(value) / span * height, 1))
      fill:Show()
    end
    column:Show()
  end
  for index = #bars + 1, #columns do
    columns[index]:Hide()
  end
  zeroLine:ClearAllPoints()
  zeroLine:SetPoint("BOTTOMLEFT", chart, "BOTTOMLEFT", 0, zero)
  zeroLine:SetPoint("BOTTOMRIGHT", chart, "BOTTOMRIGHT", 0, zero)
  scale.zero:ClearAllPoints()
  scale.zero:SetPoint("RIGHT", chart, "BOTTOMLEFT", -6, zero)
  scale.zero:SetText(#bars > 0 and "0" or "")
  -- Left empty where the line for nothing is the top or bottom of the chart.
  scale.top:SetText(range.top > 0 and ns.FormatMoney(range.top) or "")
  scale.bottom:SetText(range.bottom < 0 and "-" .. ns.FormatMoney(-range.bottom) or "")
  scale.first:SetText(bars[1] and bars[1].name or "")
  scale.last:SetText(#bars > 1 and bars[#bars].name or "")
  caption:SetWidth(panelWidth - 32)
  caption:SetText(Caption(series, mode))
  chart:Show()
end

local function ShowRows()
  local offset = FauxScrollFrame_GetOffset(scroll)
  for index, row in ipairs(rows) do
    row:SetText(lines[offset + index] or "")
  end
  -- Shows the scroll bar only when there are more lines than rows.
  FauxScrollFrame_Update(scroll, #lines, ROWS, ROW_HEIGHT)
end

local function Refresh()
  local text, series
  text, lines, entries, series = ns.Report(ns.Records(), chosen)
  summary:SetText(text)
  -- The lines have changed, so the list goes back to its top.
  FauxScrollFrame_SetOffset(scroll, 0)
  scroll.ScrollBar:SetValue(0)
  ShowRows()
  -- A chart view has no lines, and its bars are drawn where they would be.
  if series then
    DrawChart(series, chosen.view.chart)
  else
    chart:Hide()
  end
end

-- A choice for each thing in list, under that thing's own name.
local function Named(list)
  local options = {}
  for _, item in ipairs(list) do
    table.insert(options, { name = item.name, value = item })
  end
  return options
end

-- A choice of no limit, under the name given, then one for each name.
local function AnyOr(any, names)
  local options = { { name = any } }
  for _, name in ipairs(names) do
    table.insert(options, { name = name, value = name })
  end
  return options
end

-- A button showing what is chosen for field. Clicking it opens a menu of the
-- options, which are asked for each time because they can change.
local function Chooser(field, column, options)
  local button = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
  button:SetSize(168, 22)
  button:SetPoint("TOPLEFT", 12 + (column - 1) * 174, -6)
  local function ShowChoice()
    for _, option in ipairs(options()) do
      if chosen[field] == option.value then
        button:SetText(option.name)
      end
    end
  end
  button:SetScript("OnClick", function()
    MenuUtil.CreateContextMenu(button, function(_, menu)
      for _, option in ipairs(options()) do
        menu:CreateRadio(option.name, function()
          return chosen[field] == option.value
        end, function()
          chosen[field] = option.value
          ShowChoice()
          Refresh()
        end)
      end
    end)
  end)
  ShowChoice()
end

-- Shows the entries on show as CSV in a box, selected and ready to copy.
local function Export()
  if not exportWindow then
    exportWindow = CreateFrame("Frame", "AuctionReceiptsExport", UIParent, "BasicFrameTemplateWithInset")
    exportWindow:SetSize(600, 400)
    exportWindow:SetPoint("CENTER")
    exportWindow:SetFrameStrata("DIALOG")
    exportWindow.TitleText:SetText("AuctionReceipts: press Ctrl+C to copy")
    local holder = CreateFrame("ScrollFrame", nil, exportWindow, "UIPanelScrollFrameTemplate")
    holder:SetPoint("TOPLEFT", 12, -32)
    holder:SetPoint("BOTTOMRIGHT", -34, 12)
    exportBox = CreateFrame("EditBox", nil, holder)
    exportBox:SetMultiLine(true)
    exportBox:SetAutoFocus(false)
    exportBox:SetFontObject(ChatFontNormal)
    exportBox:SetWidth(540)
    exportBox:SetScript("OnEscapePressed", function()
      exportWindow:Hide()
    end)
    holder:SetScrollChild(exportBox)
    table.insert(UISpecialFrames, "AuctionReceiptsExport")
  end
  exportBox:SetText(ns.Csv(entries))
  exportWindow:Show()
  exportBox:SetFocus()
  exportBox:HighlightText()
end

-- What the window is limited to, in words, for the question asked before
-- anything is deleted.
local function Limits()
  local parts = { chosen.period.name, chosen.char or "all characters", chosen.category or "all categories" }
  if chosen.text and chosen.text ~= "" then
    table.insert(parts, ('containing "%s"'):format(chosen.text))
  end
  return table.concat(parts, ", ")
end

-- Asks, then deletes the entries the window is limited to. They are the
-- entries behind every view, so the totals views delete what they add up.
local function Delete()
  -- The panel may have been open a long while, and the question names the
  -- period, character, category and search. Filling the panel in again makes
  -- the entries on show the ones those pick at this moment.
  Refresh()
  -- The entries on show now are the ones that go, whatever is recorded
  -- while the question is on screen.
  local going = entries
  if #going == 0 then
    print("AuctionReceipts: the window shows no entries to delete.")
    return
  end
  -- The game puts the two arguments into the text where it says %s.
  StaticPopup_ShowCustomGenericConfirmation({
    text = "Delete %s from the AuctionReceipts record for good?\n\n%s\n\nThis cannot be undone.",
    text_arg1 = ns.Count(#going),
    text_arg2 = Limits(),
    acceptText = "Delete",
    cancelText = "Cancel",
    showAlert = true,
    callback = function()
      local gone, month = ns.Delete(going)
      if gone then
        print(("AuctionReceipts: deleted %s."):format(ns.Count(gone)))
      else
        print(("AuctionReceipts: nothing was deleted, because the entries saved for %s could not be rewritten.")
          :format(month))
      end
      if panel:IsVisible() then
        Refresh()
      end
    end,
  })
end

local function Checkbox(menu, text, option)
  menu:CreateCheckbox(text, function()
    return ns.Option(option)
  end, function()
    ns.SetOption(option, not ns.Option(option))
  end)
end

local function ShowOptions(button)
  MenuUtil.CreateContextMenu(button, function(_, menu)
    menu:CreateTitle("Record")
    for _, category in ipairs(ns.CATEGORIES) do
      Checkbox(menu, category, "record " .. category)
    end
    menu:CreateDivider()
    menu:CreateTitle("Show on item tooltips")
    for _, line in ipairs(ns.TOOLTIP_LINES) do
      Checkbox(menu, line.label, line.option)
    end
  end)
end

local function Button(text, fromRight, onClick)
  local button = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
  button:SetSize(110, 22)
  button:SetPoint("TOPRIGHT", -fromRight, -32)
  button:SetText(text)
  button:SetScript("OnClick", onClick)
end

-- The panel holds everything the record is shown with. There is one, and it
-- is put into whichever of the window and the auction house tab is on show.
local function BuildPanel()
  panel = CreateFrame("Frame", "AuctionReceiptsPanel", UIParent)

  summary = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  summary:SetPoint("TOPLEFT", 16, -62)
  for index = 1, ROWS do
    local row = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row:SetPoint("TOPLEFT", 16, -66 - index * ROW_HEIGHT)
    row:SetSize(WIDTH - 56, ROW_HEIGHT)
    row:SetJustifyH("LEFT")
    row:SetWordWrap(false)
    rows[index] = row
  end
  scroll = CreateFrame("ScrollFrame", nil, panel, "FauxScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 12, -82)
  scroll:SetPoint("BOTTOMRIGHT", -34, 12)
  scroll:SetScript("OnVerticalScroll", function(_, value)
    FauxScrollFrame_OnVerticalScroll(scroll, value, ROW_HEIGHT, ShowRows)
  end)
  BuildChart()

  Chooser("view", 1, function() return Named(ns.VIEWS) end)
  Chooser("period", 2, function() return Named(ns.PERIODS) end)
  Chooser("char", 3, function() return AnyOr("All characters", ns.Characters(ns.Records())) end)
  Chooser("category", 4, function() return AnyOr("All categories", ns.CATEGORIES) end)
  Button("Delete shown", 244, Delete)
  Button("Export CSV", 128, Export)
  Button("Options", 12, ShowOptions)

  -- Made last: typing refreshes the list, which needs everything above.
  local search = CreateFrame("EditBox", nil, panel, "SearchBoxTemplate")
  search:SetSize(220, 20)
  search:SetPoint("TOPLEFT", 18, -33)
  -- Hooked, so that the template's own handling of typing still runs.
  search:HookScript("OnTextChanged", function()
    chosen.text = search:GetText()
    Refresh()
  end)

  -- A new frame starts shown. The panel is shown once it is put somewhere.
  panel:Hide()
end

-- Puts the panel into host, below top and above bottom, and fills it in.
-- width and height are the size that gives the panel.
local function Attach(host, top, bottom, width, height)
  panelWidth, panelHeight = width, height
  panel:SetParent(host)
  panel:ClearAllPoints()
  panel:SetPoint("TOPLEFT", host, "TOPLEFT", 0, top)
  panel:SetPoint("BOTTOMRIGHT", host, "BOTTOMRIGHT", 0, bottom)
  panel:Show()
  Refresh()
end

local function Build()
  if not panel then
    BuildPanel()
  end
  window = CreateFrame("Frame", "AuctionReceiptsWindow", UIParent, "BasicFrameTemplateWithInset")
  window:SetSize(WIDTH, HEIGHT)
  window:SetPoint("CENTER")
  window:SetFrameStrata("HIGH")
  window:SetClampedToScreen(true)
  window:SetMovable(true)
  window:EnableMouse(true)
  window:RegisterForDrag("LeftButton")
  window:SetScript("OnDragStart", window.StartMoving)
  window:SetScript("OnDragStop", window.StopMovingOrSizing)
  window.TitleText:SetText("AuctionReceipts")
  -- The Escape key closes the windows named in this list.
  table.insert(UISpecialFrames, "AuctionReceiptsWindow")

  window:SetScript("OnShow", function()
    Attach(window, -TITLE_HEIGHT, 0, WIDTH, HEIGHT - TITLE_HEIGHT)
  end)
  -- A new frame starts shown. Hidden here, showing it fills in the list.
  window:Hide()
end

-- The name the tab and the minimap button are known by to their libraries.
local NAME = "AuctionReceipts"
-- How far the tab's contents sit inside the auction house window, clear of
-- its portrait and title at the top and its row of tabs at the bottom.
local TAB_TOP, TAB_BOTTOM, TAB_SIDE = 64, 27, 4

-- Whether the auction house window is open and has this addon's tab.
local function TabOpen()
  return tabFrame ~= nil and AuctionHouseFrame:IsVisible()
end

-- Adds a tab to the game's auction house window, through the library
-- Auctionator uses for its own tabs. The game only loads that window when an
-- auctioneer is first spoken to, so this waits a frame for it once.
local function BuildTab(waited)
  if tabTried then
    return
  end
  local tabs = LibStub and LibStub("LibAHTab-1-0", true)
  if tabs and not AuctionHouseFrame and not waited then
    C_Timer.After(0, function() BuildTab(true) end)
    return
  end
  tabTried = true
  if not tabs or not AuctionHouseFrame then
    return
  end
  if not panel then
    BuildPanel()
  end
  local frame = CreateFrame("Frame", "AuctionReceiptsTab", AuctionHouseFrame)
  frame:SetPoint("TOPLEFT", AuctionHouseFrame, "TOPLEFT", TAB_SIDE, -TAB_TOP)
  frame:SetPoint("BOTTOMRIGHT", AuctionHouseFrame, "BOTTOMRIGHT", -TAB_SIDE, TAB_BOTTOM)
  frame:Hide()
  frame:SetScript("OnShow", function()
    -- There is one panel, so the addon's own window gives it up.
    if window and window:IsShown() then
      window:Hide()
    end
    Attach(frame, 0, 0, AuctionHouseFrame:GetWidth() - 2 * TAB_SIDE,
      AuctionHouseFrame:GetHeight() - TAB_TOP - TAB_BOTTOM)
  end)
  tabs:CreateTab(NAME, frame, "Receipts", NAME)
  tabFrame = frame
end

ns.On("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", function(interaction)
  if interaction == Enum.PlayerInteractionType.Auctioneer then
    BuildTab()
  end
end)

-- A button on the minimap, made the way the other addons make theirs. Where
-- it has been dragged to is kept with the record.
ns.On("PLAYER_LOGIN", function()
  local broker = LibStub and LibStub("LibDataBroker-1.1", true)
  local icons = LibStub and LibStub("LibDBIcon-1.0", true)
  if not broker or not icons or icons:IsRegistered(NAME) then
    return
  end
  if type(AuctionReceiptsDB.minimap) ~= "table" then
    AuctionReceiptsDB.minimap = {}
  end
  local launcher = broker:NewDataObject(NAME, {
    type = "launcher",
    label = NAME,
    icon = "Interface\\Icons\\INV_Misc_Coin_01",
    OnClick = function()
      ns.ToggleWindow()
    end,
    OnTooltipShow = function(tooltip)
      tooltip:AddLine(NAME)
      tooltip:AddLine("Click to open the record.", 1, 1, 1)
    end,
  })
  icons:Register(NAME, launcher, AuctionReceiptsDB.minimap)
end)

-- Opens the window, or closes it when it is open. With the auction house
-- open, the record is shown in the tab there instead.
function ns.ToggleWindow()
  if TabOpen() then
    if not tabFrame:IsVisible() then
      LibStub("LibAHTab-1-0"):SetSelected(NAME)
    end
    return
  end
  if not window then
    Build()
  end
  window:SetShown(not window:IsShown())
end

-- What /ahr delete does. With nothing on show there is nothing to delete, so
-- it opens the record and says what to do next.
function ns.AskDelete()
  if panel and panel:IsVisible() then
    Delete()
    return
  end
  ns.ToggleWindow()
  print("AuctionReceipts: the window shows the entries that would be deleted. Narrow it down, then press "
    .. "Delete shown or type /ahr delete again.")
end

-- Named in the .toc file, which puts the addon in the game's list of addons
-- by the minimap. Clicking it there calls this.
function AuctionReceipts_OnAddonCompartmentClick()
  ns.ToggleWindow()
end
