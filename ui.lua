-- ===========================================================================
-- WarmaneLoot - interfaz
-- Panel de botin pendiente, tiradas e historial, mas boton de minimapa.
-- Solo FrameXML nativo de 3.3.5a: CreateFrame, SetBackdrop, FontStrings,
-- UIPanelButtonTemplate, UICheckButtonTemplate, UIPanelScrollFrameTemplate.
-- ===========================================================================
local WL = WarmaneLoot
local UI = WL.UI or {}
WL.UI = UI

local floor = math.floor
local ROW_H = 36
local MAX_LIST = WL.MAX_LIST or 120

local FRAME_W = 780
local FRAME_H = 500
local LIST_W = 350
local LIST_H = 360
local DETAIL_W = 372
local DETAIL_H = 360

local COLOR_TITLE = { 1.0, 0.82, 0.0 }
local COLOR_SUAVE = { 0.62, 0.70, 0.78 }
local COLOR_OK = { 0.35, 0.85, 0.50 }
local COLOR_WARN = { 1.0, 0.72, 0.20 }
local COLOR_BAD = { 1.0, 0.35, 0.30 }
local COLOR_INFO = { 0.45, 0.78, 1.0 }

local QUALITY_VALUES = { 0, 1, 2, 3, 4, 5 }
local TIME_VALUES = { 15, 20, 30, 45, 60, 90, 120 }

local function setColor(fs, c)
    fs:SetTextColor(c[1], c[2], c[3])
end

local function makeBackdrop(frame, alpha)
    frame:SetBackdrop({
        bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true,
        tileSize = 16,
        edgeSize = 16,
        insets = { left = 5, right = 5, top = 5, bottom = 5 },
    })
    frame:SetBackdropColor(0.04, 0.05, 0.08, alpha or 0.92)
    frame:SetBackdropBorderColor(0.55, 0.45, 0.20, 1)
end

local function makeButton(parent, text, w, h)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetWidth(w or 100)
    b:SetHeight(h or 24)
    b:SetText(text or "")
    return b
end

local function makeLabel(parent, font, text)
    local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlight")
    fs:SetText(text or "")
    return fs
end

local function cycleValue(list, current)
    local idx = 1
    for i, v in ipairs(list) do
        if v == current then idx = i break end
    end
    idx = idx + 1
    if idx > #list then idx = 1 end
    return list[idx]
end

-- ---------------------------------------------------------------------------
-- Creacion de la ventana principal
-- ---------------------------------------------------------------------------
function UI.Create()
    if UI.frame then return end

    local f = CreateFrame("Frame", "WarmaneLootFrame", UIParent)
    UI.frame = f
    f:SetWidth(FRAME_W)
    f:SetHeight(FRAME_H)
    f:SetFrameStrata("DIALOG")
    f:SetBackdrop({
        bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
        edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
        tile = true,
        tileSize = 32,
        edgeSize = 32,
        insets = { left = 11, right = 12, top = 12, bottom = 11 },
    })
    f:EnableMouse(true)
    f:SetMovable(true)
    f:SetClampedToScreen(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(self) self:StartMoving() end)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, relPoint, x, y = self:GetPoint(1)
        if WL.db then
            WL.db.winPos = { point = point, relPoint = relPoint, x = x, y = y }
        end
    end)
    local pos = WL.db and WL.db.winPos
    if pos and pos.point then
        f:SetPoint(pos.point, UIParent, pos.relPoint or pos.point, pos.x or 0, pos.y or 0)
    else
        f:SetPoint("CENTER")
    end
    tinsert(UISpecialFrames, "WarmaneLootFrame")
    f:SetScript("OnHide", function()
        if UI.optionsPanel then UI.optionsPanel:Hide() end
    end)

    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -6, -6)
    close:SetScript("OnClick", function() f:Hide() end)

    local title = makeLabel(f, "GameFontNormalLarge", "WarmaneLoot")
    title:SetPoint("TOPLEFT", 24, -14)
    setColor(title, COLOR_TITLE)
    local subtitle = makeLabel(f, "GameFontHighlightSmall", "Boss loot manager · viewers see drops, rolls and winners live")
    subtitle:SetPoint("TOPLEFT", 24, -34)
    setColor(subtitle, COLOR_SUAVE)

    UI.modeBadge = makeLabel(f, "GameFontNormalSmall", "")
    UI.modeBadge:SetPoint("TOPRIGHT", -38, -19)
    UI.modeBadge:SetWidth(330)
    UI.modeBadge:SetHeight(14)
    UI.modeBadge:SetJustifyH("RIGHT")

    -- Pestanas
    UI.tab = "pending"
    UI.tabPend = makeButton(f, "Pending", 140, 24)
    UI.tabPend:SetPoint("TOPLEFT", 24, -60)
    UI.tabPend:SetScript("OnClick", function()
        if UI.tab ~= "pending" then
            UI.tab = "pending"
            UI.selected = nil
            if UI.scroll then UI.scroll:SetVerticalScroll(0) end
            UI.Refresh()
        end
    end)
    UI.tabHist = makeButton(f, "History", 130, 24)
    UI.tabHist:SetPoint("TOPLEFT", 170, -60)
    UI.tabHist:SetScript("OnClick", function()
        if UI.tab ~= "history" then
            UI.tab = "history"
            UI.selected = nil
            if UI.scroll then UI.scroll:SetVerticalScroll(0) end
            UI.Refresh()
        end
    end)
    UI.tabMS = makeButton(f, "MS", 130, 24)
    UI.tabMS:SetPoint("TOPLEFT", 306, -60)
    UI.tabMS:SetScript("OnClick", function()
        if UI.tab ~= "ms" then
            UI.tab = "ms"
            UI.selected = nil
            if UI.scroll then UI.scroll:SetVerticalScroll(0) end
            UI.Refresh()
        end
    end)

    -- Lista con scroll
    local scroll = CreateFrame("ScrollFrame", "WarmaneLootScroll", f, "UIPanelScrollFrameTemplate")
    UI.scroll = scroll
    scroll:SetPoint("TOPLEFT", 22, -94)
    scroll:SetWidth(LIST_W)
    scroll:SetHeight(LIST_H)
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(self, delta)
        local cur = self:GetVerticalScroll()
        local maxScroll = self:GetVerticalScrollRange() or 0
        cur = cur - (delta or 0) * (ROW_H * 2)
        if cur < 0 then cur = 0 elseif cur > maxScroll then cur = maxScroll end
        self:SetVerticalScroll(cur)
    end)
    local content = CreateFrame("Frame", nil, scroll)
    content:SetWidth(LIST_W - 26)
    content:SetHeight(1)
    scroll:SetScrollChild(content)
    UI.content = content
    UI.rows = {}

    -- Panel de detalle
    local detail = CreateFrame("Frame", nil, f)
    UI.detail = detail
    detail:SetPoint("TOPLEFT", 386, -94)
    detail:SetWidth(DETAIL_W)
    detail:SetHeight(DETAIL_H)
    makeBackdrop(detail, 0.92)

    UI.detailIcon = detail:CreateTexture(nil, "ARTWORK")
    UI.detailIcon:SetWidth(40)
    UI.detailIcon:SetHeight(40)
    UI.detailIcon:SetPoint("TOPLEFT", 14, -14)
    UI.detailIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

    UI.detailTitle = makeLabel(detail, "GameFontNormalLarge", "")
    UI.detailTitle:SetPoint("TOPLEFT", 62, -14)
    UI.detailTitle:SetWidth(DETAIL_W - 80)
    UI.detailTitle:SetHeight(20)
    UI.detailTitle:SetJustifyH("LEFT")

    UI.detailMeta = makeLabel(detail, "GameFontHighlightSmall", "")
    UI.detailMeta:SetPoint("TOPLEFT", 62, -38)
    UI.detailMeta:SetWidth(DETAIL_W - 80)
    UI.detailMeta:SetHeight(14)
    UI.detailMeta:SetJustifyH("LEFT")
    setColor(UI.detailMeta, COLOR_SUAVE)

    UI.detailTrade = makeLabel(detail, "GameFontNormalSmall", "")
    UI.detailTrade:SetPoint("TOPLEFT", 62, -54)
    UI.detailTrade:SetWidth(DETAIL_W - 80)
    UI.detailTrade:SetHeight(14)
    UI.detailTrade:SetJustifyH("LEFT")

    UI.detailStatus = makeLabel(detail, "GameFontNormal", "")
    UI.detailStatus:SetPoint("TOPLEFT", 14, -82)
    UI.detailStatus:SetWidth(DETAIL_W - 28)
    UI.detailStatus:SetHeight(18)
    UI.detailStatus:SetJustifyH("LEFT")
    setColor(UI.detailStatus, COLOR_TITLE)

    UI.rollLines = {}
    for i = 1, 6 do
        local line = makeLabel(detail, "GameFontHighlightSmall", "")
        line:SetPoint("TOPLEFT", 14, -106 - (i - 1) * 18)
        line:SetWidth(DETAIL_W - 28)
        line:SetHeight(14)
        line:SetJustifyH("LEFT")
        UI.rollLines[i] = line
    end

    local bw = 108
    local gap = 8
    local x1 = 14
    local x2 = x1 + bw + gap
    local x3 = x2 + bw + gap

    UI.btnMS = makeButton(detail, "Roll MS", bw, 24)
    UI.btnMS:SetPoint("BOTTOMLEFT", x1, 78)
    UI.btnMS:SetScript("OnClick", function()
        if UI.selected then WL.StartRoll(UI.selected, "MS") end
    end)
    UI.btnOS = makeButton(detail, "Roll OS", bw, 24)
    UI.btnOS:SetPoint("BOTTOMLEFT", x2, 78)
    UI.btnOS:SetScript("OnClick", function()
        if UI.selected then WL.StartRoll(UI.selected, "OS") end
    end)
    UI.btnFree = makeButton(detail, "Roll Free", bw, 24)
    UI.btnFree:SetPoint("BOTTOMLEFT", x3, 78)
    UI.btnFree:SetScript("OnClick", function()
        if UI.selected then WL.StartRoll(UI.selected, "LIBRE") end
    end)

    UI.btnCancel = makeButton(detail, "Cancel", bw, 24)
    UI.btnCancel:SetPoint("BOTTOMLEFT", x1, 48)
    UI.btnCancel:SetScript("OnClick", function()
        if UI.selected then WL.CancelRoll(UI.selected) end
    end)
    UI.btnResolve = makeButton(detail, "Resolve", bw, 24)
    UI.btnResolve:SetPoint("BOTTOMLEFT", x2, 48)
    UI.btnResolve:SetScript("OnClick", function()
        if UI.selected then WL.ResolveRoll(UI.selected) end
    end)
    UI.btnAssign = makeButton(detail, "Assign...", bw, 24)
    UI.btnAssign:SetPoint("BOTTOMLEFT", x3, 48)
    UI.btnAssign:SetScript("OnClick", function() UI.ShowAssignMenu() end)

    UI.btnDeliver = makeButton(detail, "Mark delivered", 164, 24)
    UI.btnDeliver:SetPoint("BOTTOMLEFT", x1, 18)
    UI.btnDeliver:SetScript("OnClick", function()
        if UI.selected then WL.Deliver(UI.selected, UI.selected.winner) end
    end)
    UI.btnReopen = makeButton(detail, "Reopen", 164, 24)
    UI.btnReopen:SetPoint("BOTTOMLEFT", DETAIL_W - 14 - 164, 18)
    UI.btnReopen:SetScript("OnClick", function()
        if UI.selected then WL.Reopen(UI.selected) end
    end)

    -- Panel de historial (sustituye al detalle cuando se ve el historial)
    local hist = CreateFrame("Frame", nil, f)
    UI.histPanel = hist
    hist:SetPoint("TOPLEFT", 386, -94)
    hist:SetWidth(DETAIL_W)
    hist:SetHeight(DETAIL_H)
    makeBackdrop(hist, 0.92)
    local histTitle = makeLabel(hist, "GameFontNormalLarge", "Delivery history")
    histTitle:SetPoint("TOPLEFT", 16, -16)
    setColor(histTitle, COLOR_TITLE)
    UI.histInfo = makeLabel(hist, "GameFontHighlight", "")
    UI.histInfo:SetPoint("TOPLEFT", 16, -48)
    UI.histInfo:SetWidth(DETAIL_W - 32)
    UI.histInfo:SetHeight(200)
    UI.histInfo:SetJustifyH("LEFT")
    UI.histInfo:SetJustifyV("TOP")
    UI.btnClearHist = makeButton(hist, "Clear history", 150, 24)
    UI.btnClearHist:SetPoint("BOTTOMLEFT", 16, 20)
    UI.btnClearHist:SetScript("OnClick", function() UI.ConfirmClearHistory() end)
    hist:Hide()

    -- Panel de MS de la banda
    local msPanel = CreateFrame("Frame", nil, f)
    UI.msPanel = msPanel
    msPanel:SetPoint("TOPLEFT", 386, -94)
    msPanel:SetWidth(DETAIL_W)
    msPanel:SetHeight(DETAIL_H)
    makeBackdrop(msPanel, 0.92)
    local msTitle = makeLabel(msPanel, "GameFontNormalLarge", "Group MS")
    msTitle:SetPoint("TOPLEFT", 16, -16)
    setColor(msTitle, COLOR_TITLE)
    UI.msInfo = makeLabel(msPanel, "GameFontHighlight", "")
    UI.msInfo:SetPoint("TOPLEFT", 16, -48)
    UI.msInfo:SetWidth(DETAIL_W - 32)
    UI.msInfo:SetHeight(220)
    UI.msInfo:SetJustifyH("LEFT")
    UI.msInfo:SetJustifyV("TOP")
    local btnAsk = makeButton(msPanel, "Ask group for MS", 200, 26)
    UI.btnAskGroupMS = btnAsk
    btnAsk:SetPoint("BOTTOMLEFT", 16, 48)
    btnAsk:SetScript("OnClick", function() WL.AskMS() end)
    local btnMy = makeButton(msPanel, "Set my MS", 130, 26)
    btnMy:SetPoint("BOTTOMLEFT", 224, 48)
    btnMy:SetScript("OnClick", function()
        if WL.ShowSpecPopup then WL.ShowSpecPopup(true) end
    end)
    local msNote = makeLabel(msPanel, "GameFontDisableSmall", "Players without the addon can whisper you: ms <spec>")
    msNote:SetPoint("BOTTOMLEFT", 16, 20)
    msNote:SetWidth(DETAIL_W - 32)
    msNote:SetJustifyH("LEFT")
    msPanel:Hide()

    -- Barra inferior
    UI.summary = makeLabel(f, "GameFontHighlightSmall", "")
    UI.summary:SetPoint("BOTTOMLEFT", 24, 22)
    UI.summary:SetWidth(340)
    UI.summary:SetHeight(14)
    UI.summary:SetJustifyH("LEFT")
    setColor(UI.summary, COLOR_SUAVE)

    UI.btnAskMS = makeButton(f, "Ask MS", 130, 24)
    UI.btnAskMS:SetPoint("BOTTOMRIGHT", -276, 16)
    UI.btnAskMS:SetScript("OnClick", function() WL.AskMS() end)

    UI.btnAdd = makeButton(f, "Add item", 130, 24)
    UI.btnAdd:SetPoint("BOTTOMRIGHT", -140, 16)
    UI.btnAdd:SetScript("OnClick", function() UI.ShowAddDialog() end)
    UI.btnAdd:SetScript("OnReceiveDrag", function()
        local link = UI.CursorItemLink()
        if link then WL.AddItem(link) end
    end)

    UI.btnOptions = makeButton(f, "Options", 100, 24)
    UI.btnOptions:SetPoint("BOTTOMRIGHT", -24, 16)
    UI.btnOptions:SetScript("OnClick", function()
        UI.ToggleOptions()
    end)

    -- Menu desplegable para asignar jugador
    local dd = CreateFrame("Frame", "WarmaneLootAssignMenu", UIParent, "UIDropDownMenuTemplate")
    UI.assignMenu = dd
    local sd = CreateFrame("Frame", "WarmaneLootSpecMenu", UIParent, "UIDropDownMenuTemplate")
    UI.specMenu = sd

    -- Panel de opciones (superpuesto)
    UI.CreateOptions()
    UI.CreateAddDialog()
    f:Hide()
end

-- ---------------------------------------------------------------------------
-- Filas de la lista
-- ---------------------------------------------------------------------------
function UI.EnsureRows(n)
    local rows = UI.rows
    while #rows < n and #rows < MAX_LIST do
        local row = CreateFrame("Button", nil, UI.content)
        row:SetWidth(LIST_W - 28)
        row:SetHeight(ROW_H - 2)
        row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")

        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetWidth(28)
        row.icon:SetHeight(28)
        row.icon:SetPoint("LEFT", 4, 0)
        row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

        row.title = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        row.title:SetPoint("TOPLEFT", 38, -3)
        row.title:SetWidth(176)
        row.title:SetHeight(14)
        row.title:SetJustifyH("LEFT")

        row.sub = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        row.sub:SetPoint("BOTTOMLEFT", 38, 4)
        row.sub:SetWidth(176)
        row.sub:SetHeight(12)
        row.sub:SetJustifyH("LEFT")

        row.state = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.state:SetPoint("TOPRIGHT", -6, -4)
        row.state:SetWidth(96)
        row.state:SetHeight(12)
        row.state:SetJustifyH("RIGHT")

        row:SetScript("OnClick", function(self)
            if UI.tab == "pending" and self.entry then
                UI.selected = self.entry
                UI.Refresh()
            elseif UI.tab == "ms" and self.entry then
                if WL.IsViewer() and WL.PlayerKey(self.entry.name) ~= WL.PlayerKey(WL.Me()) then
                    WL.Print("Only the master looter can change other players' MS")
                    return
                end
                UI.ShowSpecMenuFor(self.entry.name, self.entry.class, self)
            end
        end)
        row:SetScript("OnEnter", function(self)
            local e = self.entry
            if not e then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:ClearLines()
            if UI.tab == "ms" then
                GameTooltip:AddLine(WL.PlayerColored(e.name), 1, 1, 1)
                local ms = WL.GetPlayerMS(e.name)
                if ms then
                    GameTooltip:AddLine("MS: " .. ms.nombre .. " (" .. ms.rol .. ")", 0.6, 0.85, 1)
                else
                    GameTooltip:AddLine("No MS declared", 1, 0.5, 0.4)
                end
                GameTooltip:AddLine("Click to change MS", 0.7, 0.7, 0.7)
                GameTooltip:Show()
                return
            end
            if e.link then
                GameTooltip:SetHyperlink(e.link)
            else
                GameTooltip:AddLine(e.name or "?", 1, 1, 1)
            end
            GameTooltip:AddLine(" ")
            if e.player then
                GameTooltip:AddLine("Delivered to: " .. tostring(e.player), 0.5, 0.9, 0.6)
            end
            if e.winner and not e.player then
                GameTooltip:AddLine("Winner: " .. tostring(e.winner), 1.0, 0.82, 0.0)
            end
            if e.ms then
                GameTooltip:AddLine("MS: " .. e.ms, 0.6, 0.85, 1)
            end
            if e.roll then
                GameTooltip:AddLine("Won with roll: " .. tostring(e.roll), 0.6, 0.9, 0.6)
            end
            GameTooltip:AddLine("Boss: " .. tostring(e.boss or "?"), 0.8, 0.8, 0.8)
            if e.zone and e.zone ~= "" then
                GameTooltip:AddLine("Zone: " .. e.zone, 0.8, 0.8, 0.8)
            end
            if e.t then
                GameTooltip:AddLine("Captured: " .. date("%d/%m/%Y %H:%M", e.t), 0.8, 0.8, 0.8)
            end
            if e.deliveredAt then
                GameTooltip:AddLine("Delivered: " .. date("%d/%m/%Y %H:%M", e.deliveredAt), 0.8, 0.8, 0.8)
            end
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)

        rows[#rows + 1] = row
    end
end

function UI.InList(entry, list)
    if not entry or not list then return false end
    for i = 1, #list do
        if list[i] == entry then return true end
    end
    return false
end

function UI.Refresh()
    local db = WL.db
    if not db or not UI.frame then return end
    local viewer = WL.IsViewer()
    local ml = WL.LootMasterName()
    local pending = WL.GetVisiblePending()
    local history = WL.GetVisibleHistory()
    local roster = WL.GetRoster()

    -- Indicador de modo y estado de la sincronizacion
    if UI.modeBadge then
        if viewer then
            if WL.remote and WL.remote.ml then
                UI.modeBadge:SetText("VIEWER · synced with " .. WL.CleanName(WL.remote.ml))
                UI.modeBadge:SetTextColor(COLOR_INFO[1], COLOR_INFO[2], COLOR_INFO[3])
            elseif ml then
                UI.modeBadge:SetText("VIEWER · waiting for " .. WL.CleanName(ml) .. "...")
                UI.modeBadge:SetTextColor(COLOR_WARN[1], COLOR_WARN[2], COLOR_WARN[3])
            else
                UI.modeBadge:SetText("VIEWER · no master looter")
                UI.modeBadge:SetTextColor(COLOR_BAD[1], COLOR_BAD[2], COLOR_BAD[3])
            end
        else
            UI.modeBadge:SetText("MASTER LOOTER")
            UI.modeBadge:SetTextColor(COLOR_OK[1], COLOR_OK[2], COLOR_OK[3])
        end
    end

    -- Los observadores no pueden gestionar el botin: solo ver y consultar su MS
    if UI.btnAdd then if viewer then UI.btnAdd:Disable() else UI.btnAdd:Enable() end end
    if UI.btnAskMS then if viewer then UI.btnAskMS:Disable() else UI.btnAskMS:Enable() end end
    if UI.btnAskGroupMS then if viewer then UI.btnAskGroupMS:Disable() else UI.btnAskGroupMS:Enable() end end
    if UI.btnClearHist then if viewer then UI.btnClearHist:Disable() else UI.btnClearHist:Enable() end end

    local conMS = 0
    for _, p in ipairs(roster) do
        if WL.GetPlayerMS(p.name) then conMS = conMS + 1 end
    end
    UI.tabPend:SetText(string.format("Pending (%d)", #pending))
    UI.tabHist:SetText(string.format("History (%d)", #history))
    UI.tabMS:SetText(string.format("MS (%d/%d)", conMS, #roster))

    local list
    if UI.tab == "history" then
        list = history
    elseif UI.tab == "ms" then
        list = roster
    else
        list = pending
    end
    local count = math.min(#list, MAX_LIST)
    UI.EnsureRows(count)

    for i = 1, #UI.rows do
        local row = UI.rows[i]
        if i <= count then
            local e = list[i]
            row.entry = e
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", UI.content, "TOPLEFT", 0, -(i - 1) * ROW_H)
            if UI.tab == "ms" then
                local cr, cg, cb = WL.ClassColor(e.class)
                row.icon:SetTexture("Interface\\Icons\\INV_Misc_Note_01")
                row.title:SetText(WL.Colorize(e.name or "?", cr, cg, cb))
                local ms = WL.GetPlayerMS(e.name)
                if ms then
                    row.sub:SetText("MS: " .. ms.nombre .. " (" .. ms.rol .. ")")
                    row.state:SetText("MS")
                    row.state:SetTextColor(COLOR_OK[1], COLOR_OK[2], COLOR_OK[3])
                else
                    row.sub:SetText("No MS declared")
                    row.state:SetText("Missing")
                    row.state:SetTextColor(COLOR_BAD[1], COLOR_BAD[2], COLOR_BAD[3])
                end
            else
                row.icon:SetTexture(e.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
                local r, g, b = WL.QualityColor(e.quality)
                row.title:SetText(WL.Colorize(e.name or "?", r, g, b))
                if UI.tab == "history" then
                    row.sub:SetText(string.format("%s · %s · %s",
                        WL.PlayerColored(e.player or "?"), e.boss or "?",
                        date("%d/%m %H:%M", e.deliveredAt or e.t or 0)))
                    local modo = "Delivered"
                    if e.mode == "MS" then modo = "MS" elseif e.mode == "OS" then modo = "OS" elseif e.mode == "LIBRE" then modo = "Free" end
                    row.state:SetText(modo)
                    row.state:SetTextColor(COLOR_OK[1], COLOR_OK[2], COLOR_OK[3])
                else
                    local zona = (e.zone and e.zone ~= "") and e.zone or "?"
                    row.sub:SetText(string.format("%s · %s", e.boss or "?", zona))
                    if e.state == "won" then
                        row.state:SetText("Winner: " .. tostring(e.winner or "?"))
                        row.state:SetTextColor(COLOR_TITLE[1], COLOR_TITLE[2], COLOR_TITLE[3])
                    elseif e.state == "rolling" then
                        row.state:SetText("Rolling")
                        row.state:SetTextColor(COLOR_INFO[1], COLOR_INFO[2], COLOR_INFO[3])
                    else
                        row.state:SetText("Pending")
                        row.state:SetTextColor(0.9, 0.9, 0.9)
                    end
                end
            end
            row:Show()
        else
            row.entry = nil
            row:Hide()
        end
    end

    UI.content:SetWidth(LIST_W - 28)
    UI.content:SetHeight(math.max(1, count * ROW_H))

    if UI.tab == "pending" then
        if UI.selected and not UI.InList(UI.selected, pending) then
            -- Tras un snapshot remoto las entradas son tablas nuevas: conserva
            -- la seleccion por id + jefe si el objeto sigue pendiente.
            local match
            for i = 1, #pending do
                local cand = pending[i]
                if cand.id == UI.selected.id and (cand.boss or "") == (UI.selected.boss or "") then
                    match = cand
                    break
                end
            end
            UI.selected = match
        end
        if not UI.selected then UI.selected = pending[1] end
        UI.detail:Show()
        UI.histPanel:Hide()
        UI.msPanel:Hide()
        UI.RefreshDetail()
    elseif UI.tab == "history" then
        UI.selected = nil
        UI.detail:Hide()
        UI.histPanel:Show()
        UI.msPanel:Hide()
        if viewer then
            UI.histInfo:SetText(string.format("Synced deliveries: %d\n\nHover an item in the list to see who received it, the boss and the date.\n\nHistory is sent by the master looter (%s).", #history, WL.CleanName(WL.remote and WL.remote.ml or "?")))
        else
            UI.histInfo:SetText(string.format("Saved deliveries: %d\n\nHover an item in the list to see who received it, the boss and the date.\n\nUse the Clear history button below to wipe the history.", #history))
        end
    else
        UI.selected = nil
        UI.detail:Hide()
        UI.histPanel:Hide()
        UI.msPanel:Show()
        local faltan = {}
        for _, p in ipairs(roster) do
            if not WL.GetPlayerMS(p.name) then faltan[#faltan + 1] = p.name end
        end
        local texto = string.format("With MS: %d of %d\n\n", conMS, #roster)
        if #faltan == 0 then
            texto = texto .. "Everyone in the group has declared their MS.\n\n"
        else
            texto = texto .. "Missing: " .. table.concat(faltan, ", ") .. "\n\n"
        end
        if viewer then
            texto = texto .. "The master looter asks the group for MS. You can set your own MS with \"Set my MS\" (or click your name); it is sent to the master looter automatically."
        else
            texto = texto .. "Press \"Ask MS\" so the group answers in chat: they can whisper you \"ms <spec>\" or type it in raid/party chat (e.g. ms fury).\n\nYou can also click a player in the list to set their MS manually."
        end
        UI.msInfo:SetText(texto)
    end

    if viewer then
        UI.summary:SetText(string.format("Viewer · Pending: %d  ·  Delivered: %d", #pending, #history))
    else
        UI.summary:SetText(string.format("Pending: %d  ·  Delivered: %d", #pending, #history))
    end
    if UI.optionsPanel and UI.optionsPanel:IsShown() then UI.RefreshOptions() end
end

function UI.RefreshDetail()
    local e = UI.selected
    local viewer = WL.IsViewer()
    if not e then
        UI.detailIcon:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark")
        UI.detailTitle:SetText("No pending items")
        local meta
        if viewer then
            local ml = WL.LootMasterName()
            if not ml then
                meta = "Loot method is not Master Looter: there is no master looter to sync from."
            elseif not WL.remote then
                meta = "Waiting for " .. WL.CleanName(ml) .. " (master looter) to share loot data..."
            else
                meta = "The master looter (" .. WL.CleanName(WL.remote.ml or ml) .. ") has no pending items."
            end
        else
            meta = "Open each boss as master looter to capture the loot, or add one with /wl add"
        end
        UI.detailMeta:SetText(meta)
        UI.detailTrade:SetText("")
        UI.detailStatus:SetText("")
        for i = 1, #UI.rollLines do UI.rollLines[i]:SetText("") end
        UI.btnMS:Disable()
        UI.btnOS:Disable()
        UI.btnFree:Disable()
        UI.btnCancel:Disable()
        UI.btnResolve:Disable()
        UI.btnAssign:Disable()
        UI.btnDeliver:Disable()
        UI.btnReopen:Disable()
        return
    end

    local r, g, b = WL.QualityColor(e.quality)
    UI.detailIcon:SetTexture(e.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
    UI.detailTitle:SetText(WL.Colorize(e.name or "?", r, g, b))
    local zona = (e.zone and e.zone ~= "") and e.zone or "?"
    UI.detailMeta:SetText(string.format("%s · %s · %s", e.boss or "?", zona, date("%d/%m %H:%M", e.t or 0)))
    UI.RefreshDetailDynamic()

    local rolling = e.state == "rolling"
    local won = e.state == "won"

    local function enable(btn, on)
        if on then btn:Enable() else btn:Disable() end
    end
    if viewer then
        enable(UI.btnMS, false)
        enable(UI.btnOS, false)
        enable(UI.btnFree, false)
        enable(UI.btnCancel, false)
        enable(UI.btnResolve, false)
        enable(UI.btnAssign, false)
        enable(UI.btnDeliver, false)
        enable(UI.btnReopen, false)
    else
        enable(UI.btnMS, not rolling and not won)
        enable(UI.btnOS, not rolling and not won)
        enable(UI.btnFree, not rolling and not won)
        enable(UI.btnCancel, rolling)
        enable(UI.btnResolve, rolling)
        enable(UI.btnAssign, true)
        enable(UI.btnDeliver, won and e.winner ~= nil)
        enable(UI.btnReopen, rolling or won)
    end

    for i = 1, #UI.rollLines do UI.rollLines[i]:SetText("") end

    if rolling then
        local restante = (e.rollDeadline or 0) - time()
        if restante < 0 then restante = 0 end
        UI.detailStatus:SetText(string.format("Roll %s · %d s", WL.ModeLabel(e.mode), restante))
        setColor(UI.detailStatus, COLOR_INFO)
        local list = WL.SortedRolls(e)
        if #list == 0 then
            UI.rollLines[1]:SetText((e.allowed or e.rollTie) and "Tie: waiting for new rolls..." or "Waiting for group /roll...")
            UI.rollLines[1]:SetTextColor(COLOR_SUAVE[1], COLOR_SUAVE[2], COLOR_SUAVE[3])
        else
            for i = 1, math.min(#list, #UI.rollLines) do
                local item = list[i]
                local line = UI.rollLines[i]
                line:SetText(string.format("%d. %s %s - %d", i, WL.PlayerColored(item.name), WL.MSTag(item.name), item.value))
                line:SetTextColor(1, 1, 1)
            end
        end
    elseif won then
        local textoGanador = "Winner: " .. WL.PlayerColored(e.winner or "?")
        if e.winRoll then
            textoGanador = textoGanador .. "  ·  roll " .. tostring(e.winRoll)
        end
        UI.detailStatus:SetText(textoGanador)
        setColor(UI.detailStatus, COLOR_OK)
        local list = WL.SortedRolls(e)
        for i = 1, math.min(#list, #UI.rollLines) do
            local item = list[i]
            local line = UI.rollLines[i]
            line:SetText(string.format("%d. %s %s - %d", i, WL.PlayerColored(item.name), WL.MSTag(item.name), item.value))
            if i == 1 then
                line:SetTextColor(1.0, 0.82, 0.0)
            else
                line:SetTextColor(0.8, 0.8, 0.8)
            end
        end
    else
        UI.detailStatus:SetText("Pending distribution")
        setColor(UI.detailStatus, COLOR_TITLE)
        if viewer then
            UI.rollLines[1]:SetText("Waiting for the master looter to start a roll.")
            UI.rollLines[2]:SetText("Rolls and the winner will appear here automatically.")
            for i = 1, 2 do
                UI.rollLines[i]:SetTextColor(COLOR_SUAVE[1], COLOR_SUAVE[2], COLOR_SUAVE[3])
            end
        else
            local ayuda = {
                "1) Start an MS, OS or free roll whenever you want.",
                "2) Group /roll messages are collected automatically.",
                "3) When the timer ends it resolves (ties get their own round).",
                "4) Hand over the item and mark it delivered for the history.",
            }
            for i, texto in ipairs(ayuda) do
                UI.rollLines[i]:SetText(texto)
                UI.rollLines[i]:SetTextColor(COLOR_SUAVE[1], COLOR_SUAVE[2], COLOR_SUAVE[3])
            end
        end
    end
end

function UI.RefreshDetailDynamic()
    local e = UI.selected
    if not e then return end
    local rem = (e.tradeEnd or 0) - time()
    UI.detailTrade:SetText(WL.FormatRemaining(e))
    if rem <= 0 then
        setColor(UI.detailTrade, COLOR_BAD)
    elseif rem <= 600 then
        setColor(UI.detailTrade, COLOR_BAD)
    elseif rem <= 1800 then
        setColor(UI.detailTrade, COLOR_WARN)
    else
        setColor(UI.detailTrade, COLOR_OK)
    end
    if e.state == "rolling" then
        local restante = (e.rollDeadline or 0) - time()
        if restante < 0 then restante = 0 end
        UI.detailStatus:SetText(string.format("Roll %s · %d s", WL.ModeLabel(e.mode), restante))
    end
end

function UI.OnTick()
    if not UI.frame or not UI.frame:IsShown() then return end
    if UI.tab == "pending" and UI.selected then
        UI.RefreshDetailDynamic()
    end
end

function UI.OnEntryDelivered(entry)
    if UI.selected == entry then UI.selected = nil end
end

-- ---------------------------------------------------------------------------
-- Menu de asignacion manual
-- ---------------------------------------------------------------------------
function UI.ShowAssignMenu()
    local e = UI.selected
    if not e then return end
    local roster = WL.GetRoster()
    local menu = {}
    for _, p in ipairs(roster) do
        local cr, cg, cb = WL.ClassColor(p.class)
        local ms = WL.GetPlayerMS(p.name)
        local sufijo = ms and ("  ·  " .. ms.nombre .. " (" .. ms.rol .. ")") or "  ·  no MS"
        menu[#menu + 1] = {
            text = WL.Colorize(p.name, cr, cg, cb) .. "|cff9fb3c8" .. sufijo .. "|r",
            func = function() WL.SetWinner(e, p.name) end,
        }
    end
    if #menu == 0 then
        menu[1] = { text = "No players in the group", disabled = true }
    end
    menu[#menu + 1] = { text = " ", disabled = true }
    menu[#menu + 1] = {
        text = "Cancel roll",
        func = function()
            if e.state == "rolling" then WL.CancelRoll(e) end
        end,
        disabled = (e.state ~= "rolling"),
    }
    local ok = pcall(EasyMenu, menu, UI.assignMenu, UI.btnAssign, 0, 0, "MENU", 1)
    if not ok then
        WL.Print("Could not open the assign menu")
    end
end

function UI.ShowSpecMenuFor(name, classToken, anchor)
    if not name then return end
    classToken = classToken or WL.PlayerClass(name)
    local specs = WL.GetSpecs(classToken)
    if #specs == 0 then return end
    local actual = WL.GetPlayerMS(name)
    local menu = {}
    for _, spec in ipairs(specs) do
        local texto = spec.nombre .. " · " .. spec.rol
        if actual and actual.specId == spec.id then texto = texto .. "  (*)" end
        menu[#menu + 1] = {
            text = texto,
            func = function()
                if WL.PlayerKey(name) == WL.PlayerKey(WL.Me()) then
                    WL.SetMyMS(spec)
                else
                    WL.SetPlayerMS(name, classToken, spec)
                end
            end,
        }
    end
    menu[#menu + 1] = { text = " ", disabled = true }
    menu[#menu + 1] = {
        text = "Remove MS",
        func = function() WL.ClearPlayerMS(name) end,
        disabled = (actual == nil),
    }
    local ok = pcall(EasyMenu, menu, UI.specMenu, anchor, 0, 0, "MENU", 1)
    if not ok then WL.Print("Could not open the MS menu") end
end

-- ---------------------------------------------------------------------------
-- Selector de MS propia (popup)
-- ---------------------------------------------------------------------------
function UI.CreateSpecPopup()
    if UI.specPopup then return UI.specPopup end
    local p = CreateFrame("Frame", "WarmaneLootSpecFrame", UIParent)
    UI.specPopup = p
    p:SetWidth(340)
    p:SetHeight(240)
    p:SetPoint("CENTER")
    p:SetFrameStrata("DIALOG")
    p:SetBackdrop({
        bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
        edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
        tile = true,
        tileSize = 32,
        edgeSize = 32,
        insets = { left = 11, right = 12, top = 12, bottom = 11 },
    })
    p:EnableMouse(true)
    p:SetMovable(true)
    p:SetClampedToScreen(true)
    p:RegisterForDrag("LeftButton")
    p:SetScript("OnDragStart", function(self) self:StartMoving() end)
    p:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
    tinsert(UISpecialFrames, "WarmaneLootSpecFrame")

    local title = makeLabel(p, "GameFontNormalLarge", "Your MS (Main Spec)")
    title:SetPoint("TOPLEFT", 20, -16)
    setColor(title, COLOR_TITLE)
    UI.specSubtitle = makeLabel(p, "GameFontHighlightSmall", "")
    UI.specSubtitle:SetPoint("TOPLEFT", 20, -38)
    UI.specSubtitle:SetWidth(300)
    UI.specSubtitle:SetHeight(14)
    setColor(UI.specSubtitle, COLOR_SUAVE)

    UI.specButtons = {}
    for i = 1, 5 do
        local b = makeButton(p, "", 300, 26)
        b:SetPoint("TOPLEFT", 20, -68 - (i - 1) * 32)
        b:Hide()
        UI.specButtons[i] = b
    end
    local cancel = makeButton(p, "Not now", 120, 24)
    cancel:SetPoint("BOTTOM", 0, 18)
    cancel:SetScript("OnClick", function() p:Hide() end)
    p:Hide()
    return p
end

function WL.ShowSpecPopup(force)
    local className, classToken = UnitClass("player")
    local specs = WL.GetSpecs(classToken)
    if #specs == 0 then return end
    local p = UI.CreateSpecPopup()
    local actual = WL.GetPlayerMS(WL.Me())
    UI.specSubtitle:SetText(string.format("Class: %s · pick your main spec", tostring(className or classToken)))
    for i = 1, 5 do
        local b = UI.specButtons[i]
        local spec = specs[i]
        if spec then
            local texto = spec.nombre .. "  ·  " .. spec.rol
            if actual and actual.specId == spec.id then texto = texto .. "  (current)" end
            b:SetText(texto)
            b:SetScript("OnClick", function()
                WL.SetMyMS(spec)
                p:Hide()
            end)
            b:Show()
        else
            b:Hide()
            b:SetScript("OnClick", nil)
        end
    end
    p:SetHeight(68 + #specs * 32 + 52)
    p:Show()
end

function UI.ConfirmClearHistory()
    if type(StaticPopupDialogs) == "table" and type(StaticPopup_Show) == "function" then
        StaticPopupDialogs["WARMANELOOT_CLEAR_HISTORY"] = {
            text = "Clear the delivery history?",
            button1 = YES or "Yes",
            button2 = NO or "No",
            OnAccept = function() WL.ClearHistory() end,
            timeout = 0,
            whileDead = 1,
            hideOnEscape = true,
            preferredIndex = 3,
        }
        StaticPopup_Show("WARMANELOOT_CLEAR_HISTORY")
    else
        WL.ClearHistory()
    end
end

-- ---------------------------------------------------------------------------
-- Panel de opciones
-- ---------------------------------------------------------------------------
function UI.ToggleOptions()
    if not UI.optionsPanel then return end
    if UI.optionsPanel:IsShown() then
        UI.optionsPanel:Hide()
    else
        UI.RefreshOptions()
        UI.optionsPanel:Show()
    end
end

function UI.CreateOptions()
    local p = CreateFrame("Frame", nil, UI.frame)
    UI.optionsPanel = p
    p:SetPoint("TOPLEFT", 22, -94)
    p:SetWidth(FRAME_W - 44)
    p:SetHeight(LIST_H)
    makeBackdrop(p, 0.98)
    p:SetFrameLevel(UI.frame:GetFrameLevel() + 10)

    local t = makeLabel(p, "GameFontNormalLarge", "Options")
    t:SetPoint("TOPLEFT", 20, -18)
    setColor(t, COLOR_TITLE)

    local function makeCheck(name, y, label, getter, setter)
        local cb = CreateFrame("CheckButton", name, p, "UICheckButtonTemplate")
        cb:SetPoint("TOPLEFT", 20, y)
        cb:SetWidth(24)
        cb:SetHeight(24)
        local text = _G[name .. "Text"]
        if text then
            text:SetText(label)
            text:SetFontObject(GameFontHighlight)
            text:SetWidth(FRAME_W - 110)
            text:SetJustifyH("LEFT")
        end
        cb:SetScript("OnClick", function(self)
            setter(self:GetChecked() and true or false)
            UI.RefreshOptions()
            UI.Refresh()
        end)
        return cb
    end

    UI.optCapture = makeCheck("WarmaneLootOptCapture", -58, "Automatically capture boss loot when opening a corpse as master looter",
        nil,
        function(v) WL.db.capture = v end)
    UI.optSound = makeCheck("WarmaneLootOptSound", -92, "Roll notification sound",
        nil,
        function(v) WL.db.sound = v end)
    UI.optMinimap = makeCheck("WarmaneLootOptMinimap", -126, "Show minimap button",
        nil,
        function(v)
            WL.db.showMinimap = v
            if WL.UpdateMinimapButton then WL.UpdateMinimapButton() end
        end)

    UI.optRequireMS = makeCheck("WarmaneLootOptRequireMS", -160, "On MS rolls, ignore /roll from players with no MS declared",
        nil,
        function(v) WL.db.requireMS = v end)

    UI.optQuality = makeButton(p, "Minimum quality", 280, 24)
    UI.optQuality:SetPoint("TOPLEFT", 50, -198)
    UI.optQuality:SetScript("OnClick", function()
        WL.db.minQuality = cycleValue(QUALITY_VALUES, WL.db.minQuality)
        UI.RefreshOptions()
    end)

    UI.optTime = makeButton(p, "Roll duration", 280, 24)
    UI.optTime:SetPoint("TOPLEFT", 50, -232)
    UI.optTime:SetScript("OnClick", function()
        WL.db.rollSeconds = cycleValue(TIME_VALUES, WL.db.rollSeconds)
        UI.RefreshOptions()
    end)

    local note = makeLabel(p, "GameFontDisableSmall", "Capture only works while you are master looter (or alone). Items below the minimum quality are ignored.")
    note:SetPoint("TOPLEFT", 20, -270)
    note:SetWidth(FRAME_W - 100)
    note:SetHeight(30)
    note:SetJustifyH("LEFT")

    local clear = makeButton(p, "Clear history", 150, 24)
    clear:SetPoint("BOTTOMLEFT", 20, 20)
    clear:SetScript("OnClick", function() UI.ConfirmClearHistory() end)

    local close = makeButton(p, "Close", 100, 24)
    close:SetPoint("BOTTOMRIGHT", -20, 20)
    close:SetScript("OnClick", function() p:Hide() end)

    p:Hide()
end

function UI.RefreshOptions()
    if not UI.optionsPanel then return end
    local db = WL.db
    if UI.optCapture then UI.optCapture:SetChecked(db.capture and true or false) end
    if UI.optSound then UI.optSound:SetChecked(db.sound and true or false) end
    if UI.optMinimap then UI.optMinimap:SetChecked(db.showMinimap and true or false) end
    if UI.optRequireMS then UI.optRequireMS:SetChecked(db.requireMS and true or false) end
    if UI.optQuality then
        UI.optQuality:SetText(string.format("Minimum quality: %s (%d)", WL.QualityText(db.minQuality), db.minQuality))
    end
    if UI.optTime then
        UI.optTime:SetText(string.format("Roll duration: %d s", db.rollSeconds))
    end
end

-- ---------------------------------------------------------------------------
-- Dialogo para anadir objetos
-- ---------------------------------------------------------------------------
function UI.CursorItemLink()
    if type(GetCursorInfo) ~= "function" then return nil end
    local ok, tipo, id, enlace = pcall(GetCursorInfo)
    if not ok or tipo ~= "item" then return nil end
    if type(enlace) == "string" and enlace ~= "" then return enlace end
    if type(id) == "number" then
        local ok2, _, link = pcall(GetItemInfo, id)
        if ok2 and type(link) == "string" then return link end
    end
    return nil
end

function UI.CreateAddDialog()
    if UI.addDialog then return UI.addDialog end
    local p = CreateFrame("Frame", "WarmaneLootAddFrame", UIParent)
    UI.addDialog = p
    p:SetWidth(430)
    p:SetHeight(190)
    p:SetPoint("CENTER")
    p:SetFrameStrata("DIALOG")
    p:SetBackdrop({
        bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
        edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
        tile = true,
        tileSize = 32,
        edgeSize = 32,
        insets = { left = 11, right = 12, top = 12, bottom = 11 },
    })
    p:EnableMouse(true)
    p:SetMovable(true)
    p:SetClampedToScreen(true)
    p:RegisterForDrag("LeftButton")
    p:SetScript("OnDragStart", function(self) self:StartMoving() end)
    p:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
    tinsert(UISpecialFrames, "WarmaneLootAddFrame")

    local title = makeLabel(p, "GameFontNormalLarge", "Add item")
    title:SetPoint("TOPLEFT", 20, -16)
    setColor(title, COLOR_TITLE)
    local hint = makeLabel(p, "GameFontHighlightSmall", "Paste the item link, its ID or its name")
    hint:SetPoint("TOPLEFT", 20, -38)
    setColor(hint, COLOR_SUAVE)

    local edit = CreateFrame("EditBox", "WarmaneLootAddEdit", p, "InputBoxTemplate")
    UI.addEdit = edit
    edit:SetWidth(380)
    edit:SetHeight(24)
    edit:SetPoint("TOPLEFT", 26, -66)
    edit:SetAutoFocus(false)
    edit:SetMaxLetters(200)
    edit:SetScript("OnEscapePressed", function() p:Hide() end)
    edit:SetScript("OnEnterPressed", function()
        local texto = string.match(edit:GetText() or "", "^%s*(.-)%s*$")
        if texto == "" then
            WL.Print("Type or paste an item link, an ID or a name")
            return
        end
        if WL.AddItem(texto) then
            p:Hide()
        end
    end)

    local drop = CreateFrame("Button", nil, p)
    UI.addDrop = drop
    drop:SetWidth(380)
    drop:SetHeight(30)
    drop:SetPoint("TOPLEFT", 26, -100)
    local dropBg = drop:CreateTexture(nil, "BACKGROUND")
    dropBg:SetAllPoints(drop)
    dropBg:SetTexture("Interface\\Buttons\\WHITE8X8")
    dropBg:SetVertexColor(0.12, 0.16, 0.22, 0.9)
    local dropText = makeLabel(drop, "GameFontDisableSmall", "Drag an item from your bag here")
    dropText:SetPoint("CENTER")
    drop:SetScript("OnReceiveDrag", function()
        local link = UI.CursorItemLink()
        if link then
            pcall(ClearCursor)
            if WL.AddItem(link) then p:Hide() end
        end
    end)

    local add = makeButton(p, "Add", 110, 24)
    add:SetPoint("BOTTOMLEFT", 20, 18)
    add:SetScript("OnClick", function()
        local texto = string.match(edit:GetText() or "", "^%s*(.-)%s*$")
        if texto == "" then
            WL.Print("Type or paste an item link, an ID or a name")
            return
        end
        if WL.AddItem(texto) then p:Hide() end
    end)
    local cancel = makeButton(p, "Cancel", 110, 24)
    cancel:SetPoint("BOTTOMRIGHT", -20, 18)
    cancel:SetScript("OnClick", function() p:Hide() end)
    p:Hide()
    return p
end

function UI.ShowAddDialog()
    local p = UI.CreateAddDialog()
    UI.addEdit:SetText("")
    p:Show()
    UI.addEdit:SetFocus()
end

-- ---------------------------------------------------------------------------
-- Boton del minimapa
-- ---------------------------------------------------------------------------
local function atan2(y, x)
    if math.atan2 then return math.atan2(y, x) end
    return math.atan(y, x)
end

function WL.PlaceMinimapButton()
    local b = WL.minimapButton
    if not b or not WL.db then return end
    local ang = math.rad(WL.db.minimapAngle or 220)
    b:ClearAllPoints()
    b:SetPoint("CENTER", Minimap, "CENTER", math.cos(ang) * 80, math.sin(ang) * 80)
end

function WL.UpdateMinimapButton()
    local b = WL.minimapButton
    if not b or not WL.db then return end
    if WL.db.showMinimap then b:Show() else b:Hide() end
end

function WL.CreateMinimapButton()
    if WL.minimapButton then
        WL.PlaceMinimapButton()
        WL.UpdateMinimapButton()
        return
    end
    local b = CreateFrame("Button", "WarmaneLootMinimapButton", Minimap)
    WL.minimapButton = b
    b:SetWidth(32)
    b:SetHeight(32)
    b:SetFrameStrata("MEDIUM")
    b:SetFrameLevel(Minimap:GetFrameLevel() + 5)

    local icon = b:CreateTexture(nil, "ARTWORK")
    icon:SetTexture("Interface\\Icons\\INV_Misc_Bag_10")
    icon:SetWidth(20)
    icon:SetHeight(20)
    icon:SetPoint("CENTER", 0, 1)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

    local border = b:CreateTexture(nil, "OVERLAY")
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    border:SetWidth(54)
    border:SetHeight(54)
    border:SetPoint("TOPLEFT")

    b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

    local drag = nil
    b:SetScript("OnMouseDown", function(self, button)
        if button == "LeftButton" then
            local cx, cy = GetCursorPosition()
            drag = { cx = cx, cy = cy, moved = false }
        end
    end)
    b:SetScript("OnUpdate", function(self, elapsed)
        if not drag then return end
        local cx, cy = GetCursorPosition()
        local dx, dy = cx - drag.cx, cy - drag.cy
        if dx * dx + dy * dy > 25 then drag.moved = true end
        if drag.moved then
            local mx, my = Minimap:GetCenter()
            local scale = Minimap:GetEffectiveScale()
            if mx and my and scale and scale > 0 then
                cx, cy = cx / scale, cy / scale
                WL.db.minimapAngle = math.deg(atan2(cy - my, cx - mx))
                WL.PlaceMinimapButton()
            end
        end
    end)
    b:SetScript("OnMouseUp", function(self, button)
        if button == "LeftButton" then
            local moved = drag and drag.moved
            drag = nil
            if not moved then WL.Toggle() end
        end
    end)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:ClearLines()
        GameTooltip:AddLine("WarmaneLoot", 1.0, 0.82, 0.0)
        GameTooltip:AddLine("Click: open or close the panel", 1, 1, 1)
        GameTooltip:AddLine("Drag to move the button", 0.7, 0.7, 0.7)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)

    WL.PlaceMinimapButton()
    WL.UpdateMinimapButton()
end

-- ---------------------------------------------------------------------------
-- Refresco desde el nucleo y abrir / cerrar
-- ---------------------------------------------------------------------------
function WL.RefreshUI()
    if UI.frame and UI.frame:IsShown() then
        UI.Refresh()
    end
end

function WL.Toggle()
    if not WL.db then return end
    if not UI.frame then UI.Create() end
    if UI.frame:IsShown() then
        UI.frame:Hide()
    else
        if WL.IsViewer() and WL.RequestRemoteSync then WL.RequestRemoteSync(0.1) end
        UI.Refresh()
        UI.frame:Show()
    end
end
