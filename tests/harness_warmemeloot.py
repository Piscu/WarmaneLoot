# -*- coding: utf-8 -*-
# Offline harness for WarmemeLoot 0.4.0 (core sync / viewer mode).
# Loads core.lua with Lua 5.1 (lupa) and WoW API stubs, then simulates a
# master looter and an observer (viewer) exchanging addon messages.
import os
import sys
from lupa.lua51 import LuaRuntime

rt = LuaRuntime(unpack_returned_tuples=True)
G = rt.globals()

rt.execute(r'''
-- ---------------------------------------------------------------------------
-- Minimal WoW 3.3.5a stubs
-- ---------------------------------------------------------------------------
tinsert = table.insert
tremove = table.remove
UISpecialFrames = {}

local function makeWidget(kind, name)
    local obj = { _kind = kind, name = name, scripts = {}, events = {}, _shown = false, _disabled = false, _text = "", _checked = false }
    setmetatable(obj, { __index = function(t, k)
        local method = function(self, ...)
            if k == "CreateFontString" then return makeWidget("font") end
            if k == "CreateTexture" then return makeWidget("texture") end
            if k == "SetScript" then local n, fn = ...; self.scripts[n] = fn; return end
            if k == "RegisterEvent" then local e = ...; self.events[e] = true; return end
            if k == "Show" then self._shown = true; return end
            if k == "Hide" then self._shown = false; return end
            if k == "IsShown" then return self._shown == true end
            if k == "SetText" then self._text = tostring((...)); return end
            if k == "GetText" then return self._text or "" end
            if k == "Disable" then self._disabled = true; return end
            if k == "Enable" then self._disabled = false; return end
            if k == "SetChecked" then self._checked = (...); return end
            if k == "GetChecked" then return self._checked end
            if k == "GetFrameLevel" then return 1 end
            if k == "GetEffectiveScale" then return 1 end
            if k == "GetCenter" then return 0, 0 end
            if k == "GetPoint" then return "CENTER", nil, "CENTER", 0, 0 end
            if k == "GetVerticalScroll" or k == "GetVerticalScrollRange" then return 0 end
            return self
        end
        rawset(t, k, method)
        return method
    end })
    return obj
end

FRAMES = {}
function CreateFrame(kind, name)
    local f = makeWidget(kind, name)
    FRAMES[#FRAMES + 1] = f
    return f
end
UIParent = makeWidget("parent", "UIParent")
Minimap = makeWidget("minimap", "Minimap")

SlashCmdList = {}
DEFAULT_CHAT_FRAME = { AddMessage = function(self, msg) CHAT_LOG[#CHAT_LOG + 1] = msg end }
CHAT_LOG = {}
CHAT_SENT = {}
SENT = {}
RAID_CLASS_COLORS = {
    MAGE = { r = 0.25, g = 0.78, b = 0.92 },
    WARRIOR = { r = 0.78, g = 0.61, b = 0.43 },
    PRIEST = { r = 1.0, g = 1.0, b = 1.0 },
}
RANDOM_ROLL_RESULT = "%s rolls %d - %d (%d-%d)"
LOOT_ITEM = "%s receives loot: %s."
ERR_TRADE_COMPLETE = "Trade complete."

MOCK = {
    me = "Soylefa",
    raidN = 2,
    partyN = 0,
    lootMethod = "master",
    mlPartyIndex = 0,
    mlRaidIndex = 1,
    now = 1000,
    gtime = 100,
    zone = "Icecrown Citadel",
    raid = {
        { name = "Soylefa", rank = 2, class = "MAGE" },
        { name = "Obs", rank = 0, class = "WARRIOR" },
    },
}

function UnitName(u)
    if u == "player" then return MOCK.me end
    if u == "party1" then return MOCK.raid[2].name end
    if u == "target" or u == "mouseover" then return MOCK.target end
    return nil
end
function UnitClass(u)
    if u == "player" or u == "party1" then
        for _, p in ipairs(MOCK.raid) do
            if p.name == (u == "player" and MOCK.me or UnitName(u)) then
                return p.class, p.class
            end
        end
        return "Mage", "MAGE"
    end
    return nil
end
function UnitGUID(u) return "guid:" .. tostring(u) end
function GetNumRaidMembers() return MOCK.raidN end
function GetNumPartyMembers() return MOCK.partyN end
function GetLootMethod() return MOCK.lootMethod, MOCK.mlPartyIndex, MOCK.mlRaidIndex end
function GetRaidRosterInfo(i)
    local p = MOCK.raid[i]
    if not p then return nil end
    return p.name, p.rank, 1, 80, p.class, p.class
end
function IsRaidLeader() return false end
function IsRaidOfficer() return false end
function UnitIsPartyLeader() return false end
function GetRealZoneText() return MOCK.zone end
function time() return MOCK.now end
function GetTime() return MOCK.gtime end
function date(fmt, t) return "23/12 12:00" end
function GetItemQualityColor(q)
    if q == 4 then return 0.64, 0.21, 0.93 end
    if q == 3 then return 0.12, 0.50, 0.90 end
    return 1, 1, 1
end
function PlaySound() end
function RegisterAddonMessagePrefix() return true end

ITEMDB = {
    [49999] = {
        name = "Prueba de objeto",
        link = "|cffa335ee|Hitem:49999:0:0:0|h[Prueba de objeto]|h|r",
        quality = 4,
        icon = "Interface\\Icons\\INV_Chest_Cloth_01",
    },
    [50000] = {
        name = "Segundo objeto",
        link = "|cffa335ee|Hitem:50000:0:0:0|h[Segundo objeto]|h|r",
        quality = 4,
        icon = "Interface\\Icons\\INV_Chest_Cloth_02",
    },
    [50001] = {
        name = "Tercer objeto",
        link = "|cffa335ee|Hitem:50001:0:0:0|h[Tercer objeto]|h|r",
        quality = 4,
        icon = "Interface\\Icons\\INV_Chest_Cloth_03",
    },
    [50002] = {
        name = "Cuarto objeto",
        link = "|cffa335ee|Hitem:50002:0:0:0|h[Cuarto objeto]|h|r",
        quality = 4,
        icon = "Interface\\Icons\\INV_Chest_Cloth_04",
    },
}
function GetItemInfo(ref)
    local id = tonumber(ref)
    if not id and type(ref) == "string" then
        id = tonumber(string.match(ref, "item:(%d+)"))
    end
    local it = id and ITEMDB[id]
    if not it then return nil end
    return it.name, it.link, it.quality, 264, 80, "Armor", "Cloth", 1, "INVTYPE_CHEST", it.icon
end

function SendAddonMessage(prefix, msg, chan)
    SENT[#SENT + 1] = { prefix = prefix, msg = msg, chan = chan }
    return true
end
function SendChatMessage(msg, chan)
    CHAT_SENT[#CHAT_SENT + 1] = { msg = msg, chan = chan }
end
''')

# Load the addon core from the repository root
here = os.path.dirname(os.path.abspath(__file__))
core_path = os.path.join(here, '..', 'core.lua').replace('\\', '/')
rt.eval('loadfile')(core_path)()

rt.execute(r'''
assert(WarmemeLoot, "WarmemeLoot namespace not loaded")
WL = WarmemeLoot
if not WL.RefreshUI then WL.RefreshUI = function() end end
local ev = FRAMES[1]
assert(ev and ev.scripts.OnEvent, "event frame missing")
ev.scripts.OnEvent(ev, "ADDON_LOADED", "WarmemeLoot")
assert(WL.db and WL.db.pending and WL.db.history, "DB not initialised")

-- 1. Master looter starts in a 2-player raid and builds local state
assert(WL.IsViewer() == false)
assert(WL.EsMaestroDespojador() == true)
assert(WL.Me() == "Soylefa")

local function makeEntry(id, boss, state, extra)
    local it = ITEMDB[id]
    local e = {
        id = id, link = it.link, name = it.name, quality = it.quality, icon = it.icon,
        boss = boss, zone = "Icecrown Citadel", t = MOCK.now, tradeEnd = MOCK.now + 7200,
        state = state or "open", rolls = {},
    }
    for k, v in pairs(extra or {}) do e[k] = v end
    return e
end

WL.db.rollSeconds = 30
WL.db.pending = {
    makeEntry(49999, "Lord Marrowgar", "rolling", {
        mode = "MS", rolls = { Soylefa = 88, Obs = 42 }, rollStarted = 1000, rollDeadline = 1030,
    }),
    makeEntry(50000, "Lady Deathwhisper", "won", {
        mode = "OS", winner = "Obs", winRoll = 91, rolls = { Obs = 91, Soylefa = 12 },
    }),
}
WL.db.history = {
    {
        id = 50001, link = ITEMDB[50001].link, name = ITEMDB[50001].name, quality = 4,
        icon = ITEMDB[50001].icon, player = "Obs", boss = "Gunship Battle", zone = "Icecrown Citadel",
        t = 900, deliveredAt = 950, mode = "MS", roll = 77, ms = "Fury (DPS)",
    },
}
WL.db.ms = {
    soylefa = { specId = "MAGE_FIRE", nombre = "Fire", rol = "DPS", clase = "MAGE", t = 900, display = "Soylefa" },
    obs = { specId = "WARRIOR_FURY", nombre = "Fury", rol = "DPS", clase = "WARRIOR", t = 900, display = "Obs" },
}

-- 2. Encode / decode round-trip
local payload = WL.EncodeSnapshot(WL.db)
local decoded = WL.DecodeSnapshot(payload)
assert(decoded, "DecodeSnapshot returned nil")
assert(#decoded.pending == 2)
assert(#decoded.history == 1)
assert(decoded.pending[1].id == 49999 and decoded.pending[1].name == "Prueba de objeto")
assert(decoded.pending[1].state == "rolling" and decoded.pending[1].mode == "MS")
assert(decoded.pending[1].rolls["Soylefa"] == 88 and decoded.pending[1].rolls["Obs"] == 42)
assert(decoded.pending[2].state == "won" and decoded.pending[2].winner == "Obs" and decoded.pending[2].winRoll == 91)
assert(decoded.history[1].player == "Obs" and decoded.history[1].mode == "MS" and decoded.history[1].roll == 77)
assert(decoded.history[1].ms == "Fury (DPS)")
assert(decoded.ms["soylefa"].specId == "MAGE_FIRE")
assert(decoded.ms["obs"].specId == "WARRIOR_FURY")
assert(decoded.ms["obs"].nombre == "Fury" and decoded.ms["obs"].rol == "DPS")
print("OK  encode/decode round-trip (" .. #payload .. " bytes)")

-- Helper: flush the ML outbox and heartbeat/dirty work
local function flushML()
    local guard = 0
    while (WL.syncQueue or WL.syncDirty) and guard < 1000 do
        MOCK.gtime = MOCK.gtime + 0.15
        WL.UpdateSync()
        guard = guard + 1
    end
    assert(guard < 1000, "ML sync queue did not flush")
    MOCK.gtime = MOCK.gtime + 0.15
    WL.UpdateSync()
end

local function takeMessages()
    local out = {}
    for i = 1, #SENT do out[#out + 1] = SENT[i] end
    SENT = {}
    return out
end

local function onlyData(msgs)
    local out = {}
    for i = 1, #msgs do
        if string.sub(msgs[i].msg, 1, 2) == "D1" then out[#out + 1] = msgs[i] end
    end
    return out
end

local function feedObserver(msgs, sender)
    for i = 1, #msgs do
        WL.HandleSyncAddon(msgs[i].msg, sender or msgs[i].sender or "Soylefa")
    end
end

-- 3. ML broadcasts a snapshot (debounced dirty flag -> chunks)
WL.OnGroupChanged()
flushML()
local mlMsgs = onlyData(takeMessages())
assert(#mlMsgs >= 1, "ML did not send any sync message")
assert(#mlMsgs >= 2, "snapshot should be split in several chunks for this test")
for i = 1, #mlMsgs do
    local m = mlMsgs[i]
    assert(m.prefix == "WarmemeLoot" and m.chan == "RAID")
    assert(type(m.msg) == "string" and #m.msg <= 255, "addon message too long: " .. #m.msg)
    assert(string.sub(m.msg, 1, 2) == "D1", "expected data chunk, got " .. tostring(string.sub(m.msg, 1, 2)))
end
print("OK  ML queued " .. #mlMsgs .. " chunks, max length 255 respected")

-- 4. Observer receives the snapshot and exposes it read-only
MOCK.me = "Obs"
assert(WL.IsViewer() == true)
assert(WL.EsMaestroDespojador() == false)
WL.ResetRemoteData()
feedObserver(mlMsgs, "Soylefa")
assert(WL.remote ~= nil, "observer did not apply the snapshot")
assert(WL.remote.ml == "Soylefa")
assert(#WL.GetVisiblePending() == 2, "observer pending count mismatch")
assert(#WL.GetVisibleHistory() == 1, "observer history count mismatch")
assert(WL.GetVisiblePending()[1].name == "Prueba de objeto")
assert(WL.GetVisiblePending()[1].state == "rolling")
assert(WL.GetVisiblePending()[1].rollDeadline == 1030)
assert(WL.GetVisiblePending()[2].winner == "Obs" and WL.GetVisiblePending()[2].winRoll == 91)
assert(WL.GetVisibleHistory()[1].player == "Obs")
assert(WL.GetVisibleHistory()[1].name == "Tercer objeto")
assert(WL.GetPlayerMS("Obs").specId == "WARRIOR_FURY")
assert(WL.GetPlayerMS("Soylefa").specId == "MAGE_FIRE")
print("OK  observer applied snapshot: 2 pending, 1 history, 2 MS")

-- 5. A non-ML sender cannot inject data
WL.ResetRemoteData()
local fake = {}
for i = 1, #mlMsgs do fake[i] = { msg = mlMsgs[i].msg } end
feedObserver(fake, "FakePlayer")
assert(WL.remote == nil, "observer accepted data from a non-ML sender")
print("OK  data from non-ML sender ignored")

-- 6. Viewer cannot modify loot state (guards on local functions)
feedObserver(mlMsgs, "Soylefa")
local beforePending = #WL.db.pending
local beforeHistory = #WL.db.history
assert(WL.AddItem(49999) == nil, "AddItem should be blocked for viewers")
assert(#WL.db.pending == beforePending)
WL.SetWinner(WL.GetVisiblePending()[1], "Obs")
assert(WL.GetVisiblePending()[1].winner == nil, "SetWinner must not mutate remote entries")
WL.ClearHistory()
assert(#WL.db.history == beforeHistory)
print("OK  viewer mode blocks local edits")

-- 7. ML changes state (delivers an item) and broadcasts a newer snapshot
MOCK.me = "Soylefa"
WL.UpdateSync() -- as ML: clears remote and resumes ML role
assert(WL.IsViewer() == false)
local delivered = WL.db.pending[1]
WL.Deliver(delivered, "Obs")
assert(#WL.db.pending == 1 and #WL.db.history == 2)
flushML()
local updateMsgs = onlyData(takeMessages())
assert(#updateMsgs >= 1)
MOCK.me = "Obs"
feedObserver(updateMsgs, "Soylefa")
assert(WL.remote ~= nil)
local rp = WL.GetVisiblePending()
local rh = WL.GetVisibleHistory()
assert(#rp == 1 and rp[1].id == 50000, "observer pending did not refresh")
assert(#rh == 2 and rh[1].id == 49999 and rh[1].player == "Obs", "observer history did not refresh")
assert(rh[1].rolls == nil)
print("OK  observer receives deliveries and history updates")

-- 8. Chunk loss: observer keeps waiting, eventually sends REQ, ML resends
MOCK.me = "Soylefa"
WL.UpdateSync()
SENT = {}
WL.OnGroupChanged()
flushML()
local full = onlyData(takeMessages())
assert(#full >= 2)
MOCK.me = "Obs"
WL.ResetRemoteData()
WL.syncNextReq = nil
for i = 1, #full - 1 do
    WL.HandleSyncAddon(full[i].msg, "Soylefa")
end
assert(WL.remote == nil, "incomplete snapshot must not be applied")
assert(WL.syncIn ~= nil, "observer should keep an incomplete buffer")
-- Let the incomplete buffer expire and the periodic REQ kick in
MOCK.gtime = MOCK.gtime + 7
WL.UpdateSync()
assert(WL.syncIn == nil)
local reqSent = false
local guard = 0
while not reqSent and guard < 30 do
    MOCK.gtime = MOCK.gtime + 0.5
    WL.UpdateSync()
    for i = 1, #SENT do
        if SENT[i].msg == "REQ" then reqSent = true end
    end
    guard = guard + 1
end
assert(reqSent, "observer did not request a resync")
assert(WL.remote == nil)
print("OK  incomplete snapshot expires and observer sends REQ")

-- 9. ML answers REQ with a fresh snapshot; observer applies it
MOCK.me = "Soylefa"
WL.UpdateSync()
SENT = {}
WL.HandleSyncAddon("REQ", "Obs")
flushML()
local reply = onlyData(takeMessages())
assert(#reply >= 1)
MOCK.me = "Obs"
feedObserver(reply, "Soylefa")
assert(WL.remote ~= nil and #WL.GetVisiblePending() == 1 and #WL.GetVisibleHistory() == 2)
print("OK  ML answers REQ and observer is back in sync")

-- 10. Heartbeat with a newer revision triggers a REQ
MOCK.me = "Obs"
WL.remote.rev = (WL.remote.rev or 0) - 1
WL.syncNextReq = nil
WL.syncLastReq = 0
SENT = {}
MOCK.gtime = MOCK.gtime + 10
WL.HandleSyncAddon("H1" .. WL.SYNC_FS .. tostring(WL.remote.epoch) .. WL.SYNC_FS .. tostring(WL.remote.rev + 2), "Soylefa")
WL.UpdateSync()
local hbReq = false
for i = 1, #SENT do if SENT[i].msg == "REQ" then hbReq = true end end
assert(hbReq, "heartbeat mismatch did not trigger REQ")
print("OK  heartbeat with newer rev triggers REQ")

-- 11. Solo mode is not viewer mode
MOCK.me = "Soylefa"
MOCK.raidN = 0
MOCK.partyN = 0
assert(WL.IsViewer() == false)
assert(WL.EsMaestroDespojador() == true)
MOCK.raidN = 2

-- 12. Ask MS sends the MSQ addon message only from the master looter
MOCK.me = "Soylefa"
SENT = {}
WL.AskMS()
local askMsg = false
for i = 1, #SENT do if SENT[i].msg == "MSQ" then askMsg = true end end
assert(askMsg, "ML AskMS should broadcast MSQ")
MOCK.me = "Obs"
SENT = {}
WL.AskMS()
assert(#SENT == 0, "viewer must not broadcast MSQ")
MOCK.me = "Soylefa"
print("OK  solo mode keeps full master looter behaviour")
print("OK  Ask MS broadcasts MSQ only from the master looter")

print("OK  core sync tests finished")
''')

# ---------------------------------------------------------------------------
# UI phase: load ui.lua with widget stubs and test viewer / master UI states
# ---------------------------------------------------------------------------
ui_path = os.path.join(here, '..', 'ui.lua').replace('\\', '/')
rt.eval('loadfile')(ui_path)()

rt.execute(r'''
UI = WarmemeLoot.UI
assert(type(WarmemeLoot.RefreshUI) == "function")
assert(type(WL.CreateMinimapButton) == "function")

local function uiEntry(id, state, extra)
    local it = ITEMDB[id]
    local e = {
        id = id, link = it.link, name = it.name, quality = it.quality, icon = it.icon,
        boss = "Lord Marrowgar", zone = "Icecrown Citadel", t = 1000, tradeEnd = 8200,
        state = state, rolls = {},
    }
    for k, v in pairs(extra or {}) do e[k] = v end
    return e
end

-- Viewer with synchronized data
MOCK.me = "Obs"
assert(WL.IsViewer() == true)
WL.remote = {
    ml = "Soylefa", epoch = "ep", rev = 5, updatedAt = MOCK.now,
    pending = {
        uiEntry(49999, "rolling", { mode = "MS", rolls = { Soylefa = 88, Obs = 42 }, rollDeadline = MOCK.now + 20 }),
        uiEntry(50000, "won", { mode = "OS", winner = "Obs", winRoll = 91, rolls = { Obs = 91, Soylefa = 12 } }),
    },
    history = {
        {
            id = 50001, link = ITEMDB[50001].link, name = ITEMDB[50001].name, quality = 4,
            icon = ITEMDB[50001].icon, player = "Obs", boss = "Gunship Battle", zone = "Icecrown Citadel",
            t = 900, deliveredAt = 950, mode = "MS", roll = 77, ms = "Fury (DPS)",
        },
    },
    ms = {
        soylefa = { specId = "MAGE_FIRE", nombre = "Fire", rol = "DPS", clase = "MAGE", t = 0, display = "Soylefa" },
        obs = { specId = "WARRIOR_FURY", nombre = "Fury", rol = "DPS", clase = "WARRIOR", t = 0, display = "Obs" },
    },
    rollSeconds = 30,
}

WL.Toggle()
assert(UI.frame and UI.frame:IsShown(), "panel did not open")
assert(UI.modeBadge._text == "VIEWER · synced with Soylefa", tostring(UI.modeBadge._text))
assert(UI.tabPend._text == "Pending (2)", tostring(UI.tabPend._text))
assert(UI.tabHist._text == "History (1)", tostring(UI.tabHist._text))
assert(UI.btnAdd._disabled == true, "Add item must be disabled for viewer")
assert(UI.btnAskMS._disabled == true, "Ask MS must be disabled for viewer")
assert(UI.btnAskGroupMS._disabled == true, "Ask group MS must be disabled for viewer")
assert(UI.btnClearHist._disabled == true, "Clear history must be disabled for viewer")
assert(UI.detailTitle._text:find("Prueba de objeto", 1, true) ~= nil, tostring(UI.detailTitle._text))
assert(UI.btnMS._disabled == true and UI.btnOS._disabled == true and UI.btnFree._disabled == true)
assert(UI.btnCancel._disabled == true and UI.btnResolve._disabled == true and UI.btnAssign._disabled == true)
assert(UI.btnDeliver._disabled == true and UI.btnReopen._disabled == true)
assert(UI.rollLines[1]._text:find("Soylefa", 1, true) ~= nil and UI.rollLines[1]._text:find("88", 1, true) ~= nil, tostring(UI.rollLines[1]._text))
assert(UI.rollLines[2]._text:find("Obs", 1, true) ~= nil and UI.rollLines[2]._text:find("42", 1, true) ~= nil, tostring(UI.rollLines[2]._text))
assert(UI.detailStatus._text:find("Roll MS", 1, true) ~= nil, tostring(UI.detailStatus._text))
assert(UI.summary._text:find("Viewer", 1, true) ~= nil, tostring(UI.summary._text))
print("OK  viewer UI shows synced pending items and live rolls read-only")

-- Open item: viewer sees the waiting message
WL.remote.pending[1].state = "open"
WL.remote.pending[1].mode = nil
WL.remote.pending[1].rolls = {}
UI.selected = WL.remote.pending[1]
UI.Refresh()
assert(UI.detailStatus._text == "Pending distribution", tostring(UI.detailStatus._text))
assert(UI.rollLines[1]._text:find("Waiting for the master looter", 1, true) ~= nil, tostring(UI.rollLines[1]._text))
assert(UI.btnMS._disabled == true)
print("OK  viewer sees waiting message on open items")

-- Select the second (won) entry by clicking its row
UI.rows[2].scripts.OnClick(UI.rows[2])
assert(UI.selected == WL.remote.pending[2])
assert(UI.detailStatus._text:find("Winner", 1, true) ~= nil, tostring(UI.detailStatus._text))
assert(UI.btnMS._disabled == true and UI.btnDeliver._disabled == true and UI.btnReopen._disabled == true)
print("OK  viewer can select entries and see the winner, but action buttons stay disabled")

-- History tab
UI.tab = "history"
UI.Refresh()
assert(UI.histPanel:IsShown())
assert(UI.histInfo._text:find("Synced deliveries: 1", 1, true) ~= nil, tostring(UI.histInfo._text))
assert(UI.rows[1].entry.player == "Obs" and UI.rows[1].entry.id == 50001)
assert(UI.btnClearHist._disabled == true)
print("OK  viewer history tab shows synced recipient")

-- MS tab uses synced MS
UI.tab = "ms"
UI.Refresh()
assert(UI.msPanel:IsShown())
assert(UI.rows[1].entry.name == "Obs" and UI.rows[2].entry.name == "Soylefa")
assert(UI.rows[1].sub._text == "MS: Fury (DPS)", tostring(UI.rows[1].sub._text))
assert(UI.rows[2].sub._text == "MS: Fire (DPS)", tostring(UI.rows[2].sub._text))
assert(UI.btnAskGroupMS._disabled == true)
print("OK  viewer MS tab shows synced MS")

-- Back to pending; lose sync -> waiting state
UI.tab = "pending"
WL.remote = nil
WL.RefreshUI()
assert(UI.modeBadge._text == "VIEWER · waiting for Soylefa...", tostring(UI.modeBadge._text))
assert(UI.detailTitle._text == "No pending items", tostring(UI.detailTitle._text))
assert(UI.detailMeta._text:find("Waiting for Soylefa", 1, true) ~= nil, tostring(UI.detailMeta._text))
assert(UI.tabPend._text == "Pending (0)")
print("OK  viewer waiting state is clear before the first snapshot")

-- Master looter UI: local data and action buttons enabled
MOCK.me = "Soylefa"
WL.UpdateSync()
WL.RefreshUI()
assert(UI.modeBadge._text == "MASTER LOOTER", tostring(UI.modeBadge._text))
assert(UI.btnAdd._disabled == false, "Add item must be enabled for ML")
assert(UI.btnAskMS._disabled == false, "Ask MS must be enabled for ML")
assert(UI.btnClearHist._disabled == false, "Clear history must be enabled for ML")
assert(UI.tabPend._text == "Pending (1)", tostring(UI.tabPend._text))
assert(UI.tabHist._text == "History (2)", tostring(UI.tabHist._text))
assert(UI.btnMS._disabled == true, "won entry: roll buttons disabled")
assert(UI.btnDeliver._disabled == false, "won entry: Mark delivered enabled")
-- Reopen as pending and check editing buttons are back
WL.db.pending[1].state = "open"
WL.db.pending[1].winner = nil
UI.selected = WL.db.pending[1]
UI.Refresh()
assert(UI.btnMS._disabled == false and UI.btnOS._disabled == false and UI.btnFree._disabled == false)
assert(UI.btnAssign._disabled == false and UI.btnAdd._disabled == false)
assert(UI.summary._text:find("Pending: 1", 1, true) ~= nil, tostring(UI.summary._text))
print("OK  master looter UI keeps full controls")

print("ALL WARMEMELOOT ASSERTIONS PASSED")
''')
