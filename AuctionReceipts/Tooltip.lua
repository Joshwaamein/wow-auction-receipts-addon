-- Adds what the record knows about an item to its tooltip: the last prices
-- it sold and was bought for at the auction house, and how well it sells.

local _, ns = ...

local function Money(copper)
  return ns.FormatMoney(math.floor(copper + 0.5))
end

local function Range(side)
  if side.count == 0 then
    return nil
  end
  return ("%s to %s, average %s"):format(Money(side.min), Money(side.max), Money(side.total / side.count))
end

-- The lines a tooltip can carry: the option that switches each one on, and
-- what it says about an item. A line with nothing to say gives nil. Prices
-- are for one of the item.
ns.TOOLTIP_LINES = {
  { option = "tooltip last sold", label = "Last sold", text = function(stats)
    return stats.sold.last and Money(stats.sold.last)
  end },
  { option = "tooltip last bought", label = "Last bought", text = function(stats)
    return stats.bought.last and Money(stats.bought.last)
  end },
  { option = "tooltip sale rate", label = "Sale rate", text = function(stats)
    local rate = ns.SaleRate(stats)
    return rate and ("%d%% (%d of %d sold)"):format(math.floor(rate * 100 + 0.5), stats.sold.count,
      stats.sold.count + stats.failed)
  end },
  { option = "tooltip sold range", label = "Sold for", text = function(stats)
    return Range(stats.sold)
  end },
  { option = "tooltip bought range", label = "Bought for", text = function(stats)
    return Range(stats.bought)
  end },
}

local function AddLines(tooltip)
  local name = TooltipUtil.GetDisplayedItem(tooltip)
  local stats = name and ns.ItemStats()[name]
  if not stats then
    return
  end
  for _, line in ipairs(ns.TOOLTIP_LINES) do
    local text = ns.Option(line.option) and line.text(stats)
    if text then
      tooltip:AddDoubleLine(line.label, text)
    end
  end
end

-- The game runs this as it fills in an item's tooltip, and shows the tooltip
-- afterwards. A failure here would break every item tooltip, so it is passed
-- to the game's error handler.
TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip)
  -- Other tooltips, such as those comparing gear, are left alone.
  if tooltip == GameTooltip or tooltip == ItemRefTooltip then
    ns.Guarded(AddLines, tooltip)
  end
end)
