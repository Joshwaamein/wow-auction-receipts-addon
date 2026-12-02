std = "lua51"

-- Other people's libraries, kept as they were published.
exclude_files = { "AuctionReceipts/Libs" }

files["AuctionReceipts"] = {
  read_globals = {
    "ATTACHMENTS_MAX", "AUCTION_EXPIRED_MAIL_SUBJECT", "AUCTION_MAIL_ITEM_STACK",
    "AUCTION_OUTBID_MAIL_SUBJECT", "AUCTION_REMOVED_MAIL_SUBJECT", "C_AuctionHouse", "C_GameRules",
    "C_Item", "CreateFrame", "Enum", "GetInboxHeaderInfo", "GetInboxInvoiceInfo", "GetInboxItemLink",
    "GetInboxNumItems", "GetRealmName", "UnitFactionGroup", "UnitFullName", "UnitName", "date", "hooksecurefunc", "time",
    "CanMerchantRepair", "GetMoney", "GetRepairAllCost", "NumTaxiNodes", "TaxiNodeCost", "TaxiNodeGetType",
    "TaxiNodeName", "ERR_NOT_ENOUGH_MONEY",
    "ERR_TRADE_COMPLETE", "GetPlayerTradeMoney", "GetTargetTradeMoney", "GetTradePlayerItemInfo",
    "GetTradePlayerItemLink", "GetTradeTargetItemInfo", "GetTradeTargetItemLink", "MAX_TRADABLE_ITEMS",
    "ATTACHMENTS_MAX_SEND", "GetSendMailCOD", "GetSendMailItem", "GetSendMailItemLink", "GetSendMailMoney",
    "GetSendMailPrice",
    "C_Container", "C_CurrencyInfo", "C_Cursor", "C_MerchantFrame", "GetBuybackItemInfo", "GetBuybackItemLink",
    "GetMerchantItemCostInfo", "GetMerchantItemCostItem", "GetMerchantItemLink", "GetMerchantItemMaxStack",
    "ItemLocation",
    "C_Timer", "GetNumTrainerServices", "GetTrainerServiceCost", "GetTrainerServiceInfo",
    "GetTrainerServiceSkillLine",
    "C_QuestLog", "FACTION_STANDING_DECREASED", "FACTION_STANDING_DECREASED_ACCOUNT_WIDE",
    "FACTION_STANDING_INCREASED", "FACTION_STANDING_INCREASED_ACCOUNT_WIDE", "GetTime", "issecretvalue",
    "GetLootSlotInfo", "GetLootSlotLink", "GetLootSlotType", "GetLootSourceInfo", "GetNumLootItems",
    "UnitNameFromGUID",
    "C_WowTokenPublic", "LE_TOKEN_RESULT_SUCCESS", "WOW_TOKEN_ITEM_ID", "geterrorhandler",
    "C_EncodingUtil", "StaticPopup_ShowCustomGenericConfirmation",
    "AuctionHouseFrame", "LibStub",
    "ChatFontNormal", "FauxScrollFrame_GetOffset", "FauxScrollFrame_OnVerticalScroll", "FauxScrollFrame_SetOffset",
    "FauxScrollFrame_Update", "GameTooltip", "ItemRefTooltip", "MenuUtil", "TooltipDataProcessor", "TooltipUtil",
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
    "GetInboxItemLink", "GetInboxNumItems", "GetRealmName", "SlashCmdList", "UnitFactionGroup", "UnitFullName", "UnitName",
    "date", "hooksecurefunc", "print", "time",
    "CanMerchantRepair", "GetMoney", "GetRepairAllCost", "NumTaxiNodes", "RepairAllItems", "TakeTaxiNode",
    "TaxiNodeCost", "TaxiNodeGetType", "TaxiNodeName", "ERR_NOT_ENOUGH_MONEY",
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
