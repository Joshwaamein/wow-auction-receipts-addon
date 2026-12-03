std = "lua51"

-- Other people's libraries, kept as they were published. The dist folder is
-- not part of the project: it holds release zips and copies of saved files.
exclude_files = { "AuctionReceipts/Libs", "dist" }

files["AuctionReceipts"] = {
  -- The game's tables are listed with the fields the addon uses, so that a
  -- misspelt field is reported. A field is added here when the addon starts
  -- to use it. A name handed to hooksecurefunc is text, which the lint
  -- cannot check: the tests' stand-in raises for one that is not a function.
  read_globals = {
    C_AuctionHouse = { fields = { "CalculateCommodityDeposit", "CalculateItemDeposit" } },
    C_Container = { fields = {
      "GetContainerItemInfo", "GetContainerItemPurchaseCurrency", "GetContainerItemPurchaseInfo",
      "GetContainerItemPurchaseItem", "GetContainerNumSlots",
    } },
    C_CurrencyInfo = { fields = { "GetCurrencyInfoFromLink" } },
    C_Cursor = { fields = { "GetCursorItem" } },
    C_EncodingUtil = { fields = {
      "CompressString", "DecodeBase64", "DecompressString", "DeserializeCBOR", "EncodeBase64", "SerializeCBOR",
    } },
    C_GameRules = { fields = { "IsGameRuleActive" } },
    C_Item = { fields = {
      "DoesItemExist", "GetItemCount", "GetItemGUID", "GetItemID", "GetItemInfo", "GetItemLink",
      "GetItemLinkByGUID", "GetItemName", "GetStackCount",
    } },
    C_MerchantFrame = { fields = { "GetItemInfo" } },
    C_QuestLog = { fields = { "GetTitleForQuestID", "RequestLoadQuestByID" } },
    C_Timer = { fields = { "After" } },
    C_WowTokenPublic = { fields = { "GetCurrentMarketPrice", "GetGuaranteedPrice" } },
    Enum = { fields = {
      BagIndex = { fields = { "Backpack", "ReagentBag" } },
      CompressionMethod = { fields = { "Deflate" } },
      GameRule = { fields = { "HardcoreRuleset", "PvPRuleset", "RPRuleset" } },
      ItemQuality = { fields = { "Poor" } },
      LootSlotType = { fields = { "Currency", "Money", "None" } },
      PlayerInteractionType = { fields = { "Auctioneer", "Merchant", "TaxiNode", "Trainer" } },
      TooltipDataType = { fields = { "Item" } },
    } },
    AuctionHouseFrame = { fields = { "GetHeight", "GetWidth", "IsVisible" } },
    GameTooltip = { fields = { "AddLine", "Hide", "SetOwner", "Show" } },
    ItemLocation = { fields = { "CreateFromBagAndSlot", "CreateFromEquipmentSlot" } },
    MenuUtil = { fields = { "CreateContextMenu" } },
    TooltipDataProcessor = { fields = { "AddTooltipPostCall" } },
    TooltipUtil = { fields = { "GetDisplayedItem" } },
    "ATTACHMENTS_MAX", "AUCTION_EXPIRED_MAIL_SUBJECT", "AUCTION_MAIL_ITEM_STACK",
    "AUCTION_OUTBID_MAIL_SUBJECT", "AUCTION_REMOVED_MAIL_SUBJECT",
    "CreateFrame", "GetInboxHeaderInfo", "GetInboxInvoiceInfo", "GetInboxItemLink",
    "GetInboxNumItems", "GetRealmName", "UnitFactionGroup", "UnitFullName", "UnitName", "date", "hooksecurefunc",
    "time",
    "CanMerchantRepair", "GetMoney", "GetRepairAllCost", "NumTaxiNodes", "TaxiNodeCost", "TaxiNodeGetType",
    "TaxiNodeName", "UnitOnTaxi", "ERR_NOT_ENOUGH_MONEY",
    "ERR_TRADE_COMPLETE", "GetPlayerTradeMoney", "GetTargetTradeMoney", "GetTradePlayerItemInfo",
    "GetTradePlayerItemLink", "GetTradeTargetItemInfo", "GetTradeTargetItemLink", "MAX_TRADABLE_ITEMS",
    "ATTACHMENTS_MAX_SEND", "GetSendMailCOD", "GetSendMailItem", "GetSendMailItemLink", "GetSendMailMoney",
    "GetSendMailPrice",
    "GetBuybackItemInfo", "GetBuybackItemLink",
    "GetMerchantItemCostInfo", "GetMerchantItemCostItem", "GetMerchantItemLink", "GetMerchantItemMaxStack",
    "GetNumTrainerServices", "GetTrainerServiceCost", "GetTrainerServiceInfo",
    "GetTrainerServiceSkillLine",
    "FACTION_STANDING_DECREASED", "FACTION_STANDING_DECREASED_ACCOUNT_WIDE",
    "FACTION_STANDING_INCREASED", "FACTION_STANDING_INCREASED_ACCOUNT_WIDE", "GetTime", "issecretvalue",
    "GetLootSlotInfo", "GetLootSlotLink", "GetLootSlotType", "GetLootSourceInfo", "GetNumLootItems",
    "UnitNameFromGUID",
    "LE_TOKEN_RESULT_SUCCESS", "WOW_TOKEN_ITEM_ID", "geterrorhandler",
    "StaticPopup_ShowCustomGenericConfirmation",
    "LibStub",
    "ChatFontNormal", "FauxScrollFrame_GetOffset", "FauxScrollFrame_OnVerticalScroll", "FauxScrollFrame_SetOffset",
    "FauxScrollFrame_Update", "ItemRefTooltip",
    "UIParent", "UISpecialFrames",
  },
  globals = {
    "AuctionReceiptsDB", "AuctionReceipts_OnAddonCompartmentClick", "SLASH_AUCTIONRECEIPTS1", "SlashCmdList",
  },
}

-- The tests stand in for the game client, so they define its API.
files["tests"] = {
  globals = {
    "ATTACHMENTS_MAX", "AUCTION_EXPIRED_MAIL_SUBJECT", "AUCTION_MAIL_ITEM_STACK",
    "AUCTION_OUTBID_MAIL_SUBJECT", "AUCTION_REMOVED_MAIL_SUBJECT", "AuctionReceiptsDB", "C_AuctionHouse",
    "C_GameRules", "C_Item", "CreateFrame", "Enum", "GetInboxHeaderInfo", "GetInboxInvoiceInfo",
    "GetInboxItemLink", "GetInboxNumItems", "GetRealmName", "SlashCmdList", "UnitFactionGroup", "UnitFullName",
    "UnitName",
    "date", "hooksecurefunc", "print", "time",
    "CanMerchantRepair", "GetMoney", "GetRepairAllCost", "NumTaxiNodes", "RepairAllItems", "TakeTaxiNode",
    "TaxiNodeCost", "TaxiNodeGetType", "TaxiNodeName", "UnitOnTaxi", "ERR_NOT_ENOUGH_MONEY",
    "ERR_TRADE_COMPLETE", "GetPlayerTradeMoney", "GetTargetTradeMoney", "GetTradePlayerItemInfo",
    "GetTradePlayerItemLink", "GetTradeTargetItemInfo", "GetTradeTargetItemLink", "MAX_TRADABLE_ITEMS",
    "ATTACHMENTS_MAX_SEND", "AutoLootMailItem", "GetSendMailCOD", "GetSendMailItem", "GetSendMailItemLink",
    "GetSendMailMoney", "GetSendMailPrice", "SendMail", "TakeInboxItem", "TakeInboxMoney",
    "BuyMerchantItem", "BuybackItem", "C_Container", "C_CurrencyInfo", "C_Cursor", "C_MerchantFrame",
    "GetBuybackItemInfo",
    "GetBuybackItemLink", "GetMerchantItemCostInfo", "GetMerchantItemCostItem", "GetMerchantItemLink",
    "GetMerchantItemMaxStack", "ItemLocation", "PickupInventoryItem", "PickupMerchantItem", "SellCursorItem",
    "BuyTrainerService", "C_Timer", "GetNumTrainerServices", "GetTrainerServiceCost", "GetTrainerServiceInfo",
    "GetTrainerServiceSkillLine",
    "C_QuestLog", "FACTION_STANDING_DECREASED", "FACTION_STANDING_DECREASED_ACCOUNT_WIDE",
    "FACTION_STANDING_INCREASED", "FACTION_STANDING_INCREASED_ACCOUNT_WIDE", "GetTime", "issecretvalue",
    "GetLootSlotInfo", "GetLootSlotLink", "GetLootSlotType", "GetLootSourceInfo", "GetNumLootItems",
    "UnitNameFromGUID",
    "C_WowTokenPublic", "LE_TOKEN_RESULT_SUCCESS", "WOW_TOKEN_ITEM_ID", "geterrorhandler",
    "C_EncodingUtil", "StaticPopup_ShowCustomGenericConfirmation",
    "AuctionHouseFrame", "LibStub",
    "AuctionReceipts_OnAddonCompartmentClick", "FauxScrollFrame_GetOffset", "FauxScrollFrame_OnVerticalScroll",
    "FauxScrollFrame_SetOffset", "FauxScrollFrame_Update", "GameTooltip", "ItemRefTooltip", "MenuUtil",
    "TooltipDataProcessor", "TooltipUtil", "UIParent", "UISpecialFrames",
  },
}
