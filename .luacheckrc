-- luacheck: the add-on and its tests. WoW addons run Lua 5.1.
std = "lua51"
max_line_length = false
unused_args = false
self = false

exclude_files = { "dist/" }
files["tests/"] = { std = "+lua51c", globals = { "*" }, ignore = { "1", "2", "4" } }
-- Ported from HALO as it was: its shadowed locals are left alone.
files["Shield.lua"] = { ignore = { "421", "431" } }

-- What the add-on defines: the /aurahot command.
globals = { "DaylightHealerAurasRunDB", "SLASH_DAYLIGHTHEALERAURAHOT1", "SlashCmdList" }

-- What it reads: the WoW client and Daylight UI.
read_globals = { "GetPartyAssignment", "time", "GetInstanceInfo", "GameTooltip", "IsLoggedIn", "SOUNDKIT", "PlaySound", "RegisterStateDriver", "UnregisterStateDriver", "GetRaidRosterInfo", "GetNumSubgroupMembers",
	"DaylightUI", "Enum", "C_UnitAuras", "C_Timer", "C_Secrets", "C_CombatText", "C_EventUtils", "C_StringUtil",
	"CreateFrame", "GetTime", "UIParent", "issecretvalue", "issecrettable", "canaccesstable",
	"IsModifiedClick", "UnitFullName", "UnitName", "GetUnitName", "UnitIsUnit", "UnitIsDeadOrGhost", "UnitGetTotalAbsorbs",
	"UnitExists", "UnitCanAttack", "UnitAffectingCombat", "UnitDetailedThreatSituation", "UnitThreatSituation", "UnitGroupRolesAssigned",
	"IsInGroup", "IsInInstance", "IsInRaid", "GetNumGroupMembers", "InCombatLockdown",
	"UnitPower", "UnitPowerMax", "UnitStat", "GetSpellBonusHealing", "GetSpellCritChance", "GetSpellInfo", "GetSpellDescription", "UnitPowerPercent", "UnitHealth", "UnitHealthPercent", "UnitGetIncomingHeals", "C_LossOfControl", "GetSpellPowerCost", "GetManaRegen", "SendChatMessage", "C_DamageMeter", "GetSpellSubtext", "GetNumSpellTabs", "GetNumTalentTabs", "GetTalentTabInfo", "GetSpellTabInfo", "GetSpellBookItemName", "GetSpellBookItemInfo", "UnitClass", "UnitHasIncomingResurrection", "UnitIsGhost", "C_CurveUtil", "CreateColor", "CurveConstants",
	-- HoT prediction (ported from HALO)
	"C_ChatInfo", "C_Spell", "C_SpellBook", "EventUtil", "geterrorhandler", "GetNormalizedRealmName", "GetServerTime",
	"GetSpellDescription", "GetSpellInfo", "IsPlayerSpell", "IsSpellKnown", "LE_PARTY_CATEGORY_INSTANCE",
	"RegisterAddonMessagePrefix", "SendAddonMessage", "UnitAura", "UnitCanAssist", "UnitGUID", "UnitHealthMax", "UnitIsFriend", "wipe",
}
