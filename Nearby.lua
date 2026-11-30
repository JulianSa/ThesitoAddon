-- Thesito Addon: misiones que tienes aquí.
-- Para no olvidarte de las misiones que llevas:
--  · Al entrar en una zona, un aviso con lo que tienes en ella: misiones
--    listas para entregar a alguien de esa zona y misiones con objetivos ahí.
--  · Al acercarte a quien recibe una misión ya completada, o a un objetivo
--    de una que te falta, otro aviso.
--  · /thesito aqui: el aviso de la zona en la que estás, cuando quieras.
-- Clic en una línea del aviso: rumbo hasta ahí. Clic derecho: su ficha.
-- Datos: QuestieDB (dónde están los PNJ, objetos y objetivos) y tu registro.

local _, ns = ...
local H = {}
ns.Nearby = H

local call = ns.call

local MAX_POINTS = 40        -- apariciones por PNJ u objeto y zona que se miran
local MAX_SOURCES = 6        -- de cuántos sitios sale cada objeto que piden
local NEAR_TURNIN = 200      -- yardas: estás cerca de quien recibe una misión
local NEAR_OBJECTIVE = 150   -- yardas: estás cerca de un objetivo
local REARM = 600            -- yardas: al alejarte tanto, puede volver a avisar
local ZONE_AGAIN = 600       -- segundos: la misma zona no se repite antes (si no cambia nada)
local AFTER_ZONE = 60        -- segundos: lo que salió al entrar en la zona no se repite por cerca
local CHECK_EVERY = 3        -- segundos entre dos miradas de lo que tienes cerca
local SHOW_FOR = 25          -- segundos que se ve el aviso
local MAX_ROWS = 8

local function HBD()
    return LibStub and LibStub("HereBeDragons-2.0", true)
end

local function Get(entity, id, key)
    return entity and call(entity.Get, id, key)
end

---------------------------------------------------------------------------
-- Dónde está cada cosa de tus misiones (se rehace al cambiar tu registro)
-- spot = { q, kind ("entrega" | "objetivo"), what, zone, map, x, y, wx, wy, inst }
---------------------------------------------------------------------------

local spots, zoneOnly = {}, {}   -- zoneOnly[q] = zona de la misión si no hay sitios
local signature, dirty = nil, true

local function LogSignature()
    local parts = {}
    local n = call(C_QuestLog.GetNumQuestLogEntries) or 0
    for i = 1, n do
        local info = call(C_QuestLog.GetInfo, i)
        local q = info and not info.isHeader and info.questID
        if q then parts[#parts + 1] = q .. (call(C_QuestLog.IsComplete, q) and "c" or "") end
    end
    return table.concat(parts, ",")
end

local function AddSpawns(q, kind, what, spawns)
    if type(spawns) ~= "table" then return 0 end
    local hbd, added = HBD(), 0
    for zone, points in pairs(spawns) do
        local map = type(points) == "table" and ns.Quests.UiMapID(zone)
        if map then
            -- Si hay muchas apariciones, una de cada pocas.
            local valid = {}
            for _, p in ipairs(points) do
                if type(p) == "table" and type(p[1]) == "number" and p[1] >= 0 and type(p[2]) == "number" then valid[#valid + 1] = p end
            end
            local step = math.max(1, math.ceil(#valid / MAX_POINTS))
            for i = 1, #valid, step do
                local p = valid[i]
                local wx, wy, inst
                if hbd then wx, wy, inst = call(hbd.GetWorldCoordinatesFromZone, hbd, p[1] / 100, p[2] / 100, map) end
                spots[#spots + 1] = { q = q, kind = kind, what = what, zone = zone, map = map, x = p[1], y = p[2], wx = wx, wy = wy, inst = inst }
                added = added + 1
            end
        end
    end
    return added
end

local function ItemSpots(db, q, itemID)
    local n = 0
    for _, npc in ipairs(Get(db.Item, itemID, "npcDrops") or {}) do
        if n >= MAX_SOURCES then return end
        n = n + 1
        AddSpawns(q, "objetivo", Get(db.Npc, npc, "name"), Get(db.Npc, npc, "spawns"))
    end
    for _, obj in ipairs(Get(db.Item, itemID, "objectDrops") or {}) do
        if n >= MAX_SOURCES then return end
        n = n + 1
        AddSpawns(q, "objetivo", Get(db.Object, obj, "name"), Get(db.Object, obj, "spawns"))
    end
end

local function Rebuild()
    spots, zoneOnly = {}, {}
    dirty = false
    signature = LogSignature()
    local db = ns.Quests.DB()
    if not db then
        -- Questie aún no está: se vuelve a intentar la próxima vez.
        signature, dirty = nil, true
        return
    end
    local n = call(C_QuestLog.GetNumQuestLogEntries) or 0
    for i = 1, n do
        local info = call(C_QuestLog.GetInfo, i)
        local q = info and not info.isHeader and not info.isHidden and info.questID
        if q then
            local before = #spots
            if call(C_QuestLog.IsComplete, q) then
                -- Quien la recibe (el de tu facción).
                for _, p in ipairs(ns.Important.Places(q, "finishedBy")) do
                    local store = p.npc and db.Npc or db.Object
                    AddSpawns(q, "entrega", Get(store, p.id, "name"), Get(store, p.id, "spawns"))
                end
            else
                local data = Get(db.Quest, q, "objectives") or {}
                for _, c in ipairs(type(data[1]) == "table" and data[1] or {}) do
                    AddSpawns(q, "objetivo", Get(db.Npc, c[1], "name"), Get(db.Npc, c[1], "spawns"))
                end
                for _, o in ipairs(type(data[2]) == "table" and data[2] or {}) do
                    AddSpawns(q, "objetivo", Get(db.Object, o[1], "name"), Get(db.Object, o[1], "spawns"))
                end
                for _, it in ipairs(type(data[3]) == "table" and data[3] or {}) do
                    if type(it) == "table" and it[1] then ItemSpots(db, q, it[1]) end
                end
                for _, k in ipairs(type(data[5]) == "table" and data[5] or {}) do
                    local npc = type(k) == "table" and (k[2] or (type(k[1]) == "table" and k[1][1]))
                    if npc then AddSpawns(q, "objetivo", Get(db.Npc, npc, "name"), Get(db.Npc, npc, "spawns")) end
                end
                local trigger = Get(db.Quest, q, "triggerEnd")
                if type(trigger) == "table" then AddSpawns(q, "objetivo", trigger[1], trigger[2]) end
                -- Sin sitios conocidos: al menos la zona de la misión.
                if #spots == before then
                    local zone = Get(db.Quest, q, "zoneOrSort")
                    if type(zone) == "number" and zone > 0 then zoneOnly[q] = zone end
                end
            end
        end
    end
end

local function Spots()
    if dirty then
        if LogSignature() ~= signature then
            Rebuild()
        else
            dirty = false
        end
    end
    return spots
end

---------------------------------------------------------------------------
-- Dónde estás
---------------------------------------------------------------------------

local ZONE_TYPE = (Enum and Enum.UIMapType and Enum.UIMapType.Zone) or 3
local DUNGEON_TYPE = (Enum and Enum.UIMapType and Enum.UIMapType.Dungeon) or 4

-- El mapa de la zona en la que estás (nada en mazmorras ni fuera de una zona).
local function CurrentZone()
    local map = C_Map and call(C_Map.GetBestMapForUnit, "player")
    for _ = 1, 6 do
        local info = map and call(C_Map.GetMapInfo, map)
        if not info then return nil end
        if info.mapType == ZONE_TYPE then return map, info.name end
        if info.mapType == DUNGEON_TYPE or info.mapType < ZONE_TYPE then return nil end
        map = info.parentMapID
    end
end

local function PlayerWorld()
    local hbd = HBD()
    if not hbd then return nil end
    local x, y, inst = call(hbd.GetPlayerWorldPosition, hbd)
    if not x or (issecretvalue and (issecretvalue(x) or issecretvalue(y))) then return nil end
    return x, y, inst
end

local function Distance(s, px, py, pinst)
    if not (px and s.wx and s.inst == pinst) then return math.huge end
    return math.sqrt((s.wx - px) ^ 2 + (s.wy - py) ^ 2)
end

---------------------------------------------------------------------------
-- Qué decir de cada misión
---------------------------------------------------------------------------

local function Title(q)
    local db = ns.Quests.DB()
    return call(C_QuestLog.GetTitleForQuestID, q) or (db and Get(db.Quest, q, "name")) or ("misión " .. q)
end

-- Lo primero que te falta de la misión, con el texto del juego.
local function NextObjective(q)
    for _, o in ipairs(call(C_QuestLog.GetQuestObjectives, q) or {}) do
        if not o.finished and type(o.text) == "string" and o.text ~= "" then return o.text end
    end
end

local function Yards(d)
    if d == math.huge then return nil end
    if d < 1000 then return ("a %d m"):format(math.floor(d / 10 + 0.5) * 10) end
    local km = ("%.1f"):format(d / 1000):gsub("%.", ",")
    return "a " .. km .. " km"
end

-- Una fila del aviso para la misión q: el sitio más cercano de ese tipo.
local function Entry(q, kind, best, d)
    local text
    local title = "«" .. Title(q) .. "»"
    if kind == "entrega" then
        text = "|cff40ff40Entregar|r " .. title .. (best and best.what and (" a " .. best.what) or "")
    else
        local pending = NextObjective(q)
        text = "|cffffd200Por hacer|r " .. title .. (pending and (": " .. pending) or "")
    end
    local far = d and Yards(d)
    if far then text = text .. " |cff9d9d9d(" .. far .. ")|r" end
    local dest
    if best then
        dest = { zone = best.zone, x = best.x, y = best.y, questID = q, forQuest = q,
            kind = kind == "entrega" and "entrega" or "objetivo",
            title = (kind == "entrega" and "Entregar: " or "") .. Title(q) .. (best.what and (" (" .. best.what .. ")") or "") }
    end
    return { q = q, kind = kind, text = text, dest = dest, d = d or math.huge }
end

local function SortEntries(list)
    table.sort(list, function(a, b)
        if a.kind ~= b.kind then return a.kind == "entrega" end
        return a.d < b.d
    end)
end

-- Lo que tienes en el mapa de zona map: { entradas }, ordenadas.
function H.InZone(map)
    local px, py, pinst = PlayerWorld()
    local best = {}   -- [q .. kind] = { q, kind, spot, d }
    for _, s in ipairs(Spots()) do
        if s.map == map then
            local key = s.q .. s.kind
            local d = Distance(s, px, py, pinst)
            local b = best[key]
            if not b or d < b.d then best[key] = { q = s.q, kind = s.kind, spot = s, d = d } end
        end
    end
    local list = {}
    for _, b in pairs(best) do list[#list + 1] = Entry(b.q, b.kind, b.spot, b.d) end
    -- Misiones sin sitios conocidos cuya zona es esta.
    for q, zone in pairs(zoneOnly) do
        if ns.Quests.UiMapID(zone) == map then list[#list + 1] = Entry(q, "objetivo", nil, nil) end
    end
    SortEntries(list)
    return list
end

-- Para la pestaña Misiones: { [q] = true } de lo que tienes en tu zona,
-- cuántas para entregar, cuántas por hacer y el nombre de la zona.
function H.Here()
    local map, name = CurrentZone()
    if not map then return {}, 0, 0, nil end
    local set, turnIn, todo = {}, 0, 0
    for _, e in ipairs(H.InZone(map)) do
        if not set[e.q] then
            set[e.q] = true
            if e.kind == "entrega" then turnIn = turnIn + 1 else todo = todo + 1 end
        end
    end
    return set, turnIn, todo, name
end

---------------------------------------------------------------------------
-- El aviso
---------------------------------------------------------------------------

local toast, hideTimer

local function SavePosition()
    local point, _, relPoint, x, y = toast:GetPoint(1)
    ns.db.toastPos = { point, relPoint, x, y }
end

local function Place()
    toast:ClearAllPoints()
    local p = ns.db and ns.db.toastPos
    if p then
        toast:SetPoint(p[1], UIParent, p[2], p[3], p[4])
    else
        toast:SetPoint("TOP", UIParent, "TOP", 0, -190)
    end
end

local function ScheduleHide()
    if hideTimer then hideTimer:Cancel() end
    hideTimer = C_Timer.NewTimer(SHOW_FOR, function()
        hideTimer = nil
        if toast:IsMouseOver() then
            ScheduleHide()
        else
            toast:Hide()
        end
    end)
end

local function Toast()
    if toast then return toast end
    toast = CreateFrame("Frame", "ThesitoQuestToast", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    toast:SetWidth(380)
    toast:SetFrameStrata("HIGH")
    toast:SetClampedToScreen(true)
    toast:SetMovable(true)
    toast:EnableMouse(true)
    toast:RegisterForDrag("LeftButton")
    toast:SetScript("OnDragStart", toast.StartMoving)
    toast:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        SavePosition()
    end)
    if toast.SetBackdrop then
        toast:SetBackdrop({
            bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            tile = true, tileSize = 16, edgeSize = 16,
            insets = { left = 4, right = 4, top = 4, bottom = 4 },
        })
        toast:SetBackdropColor(0, 0, 0, 0.88)
        toast:SetBackdropBorderColor(0.58, 0.51, 0.79)
    end
    toast.title = toast:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    toast.title:SetPoint("TOPLEFT", 12, -10)
    toast.title:SetPoint("RIGHT", -28, 0)
    toast.title:SetJustifyH("LEFT")
    toast.title:SetWordWrap(false)
    local close = CreateFrame("Button", nil, toast, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", 0, 0)
    close:SetScript("OnClick", function() toast:Hide() end)
    toast.rows = {}
    for i = 1, MAX_ROWS + 1 do
        local row = CreateFrame("Button", nil, toast)
        row:SetHeight(18)
        row:SetPoint("TOPLEFT", 10, -10 - 20 * i)
        row:SetPoint("RIGHT", -10, 0)
        row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
        row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.text:SetAllPoints()
        row.text:SetJustifyH("LEFT")
        row.text:SetWordWrap(false)
        row:SetScript("OnClick", function(self, button)
            local e = self.entry
            if not e then
                ns.UI.Open("misiones")
            elseif button == "RightButton" then
                ns.UI.ShowQuest(e.q)
            elseif e.dest then
                ns.Nav.Go(e.dest)
            else
                ns.UI.ShowQuest(e.q)
            end
        end)
        row:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(self.entry and Title(self.entry.q) or "Thesito")
            GameTooltip:AddLine(self.entry and (self.entry.dest and "Clic: rumbo hasta ahí.\nClic derecho: ver la misión." or "Clic: ver la misión.")
                or "Clic: abrir la pestaña Misiones.", 1, 1, 1, true)
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave", GameTooltip_Hide)
        toast.rows[i] = row
    end
    toast.hint = toast:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    toast.hint:SetPoint("BOTTOMLEFT", 12, 8)
    toast.hint:SetPoint("RIGHT", -12, 0)
    toast.hint:SetJustifyH("LEFT")
    toast.hint:SetText("Clic: rumbo · clic derecho: ver la misión · arrástralo para moverlo")
    toast:Hide()
    return toast
end

local function Show(title, entries)
    local f = Toast()
    f.title:SetText("|cff9482c9Thesito|r · " .. title)
    local shown = math.min(#entries, MAX_ROWS)
    for i, row in ipairs(f.rows) do
        local e = entries[i]
        if i <= shown then
            row.entry = e
            row.text:SetText(e.text)
            row:Show()
        elseif i == shown + 1 and #entries > MAX_ROWS then
            row.entry = nil
            row.text:SetText(("|cff9d9d9dy %d más: clic para verlas en la pestaña Misiones.|r"):format(#entries - MAX_ROWS))
            row:Show()
        else
            row.entry = nil
            row:Hide()
        end
    end
    local lines = shown + (#entries > MAX_ROWS and 1 or 0)
    f:SetHeight(40 + 20 * lines + 18)
    Place()
    f:Show()
    ScheduleHide()
    if ns.IsOn("questNearbySound") and PlaySound and SOUNDKIT and SOUNDKIT.IG_QUEST_LIST_OPEN then
        call(PlaySound, SOUNDKIT.IG_QUEST_LIST_OPEN)
    end
end

function H.Hide()
    if toast then toast:Hide() end
end

---------------------------------------------------------------------------
-- Al entrar en una zona
---------------------------------------------------------------------------

local zoneShown = {}      -- [map] = { when, sig }
local announced = {}      -- [q .. kind] = cuándo salió en un aviso
local lastZone

local function EntriesSignature(entries)
    local parts = {}
    for _, e in ipairs(entries) do parts[#parts + 1] = e.q .. e.kind end
    table.sort(parts)
    return table.concat(parts, ",")
end

-- force: también si ya se avisó hace poco o no hay nada (para /thesito aqui).
function H.ZoneCheck(force)
    if not force and not ns.IsOn("questNearby") then return end
    if not force and (UnitOnTaxi("player") or not ns.ready) then return end
    local map, name = CurrentZone()
    if not map then
        if force then ns.Print("aquí no puedo saber en qué zona estás.") end
        return
    end
    lastZone = map
    local entries = H.InZone(map)
    if #entries == 0 then
        if force then ns.Print(("no tienes nada que hacer ni que entregar en %s."):format(name or "esta zona")) end
        return
    end
    local sig, now = EntriesSignature(entries), GetTime()
    local seen = zoneShown[map]
    if not force and seen and seen.sig == sig and now - seen.when < ZONE_AGAIN then return end
    zoneShown[map] = { when = now, sig = sig }
    for _, e in ipairs(entries) do announced[e.q .. e.kind] = now end
    local turnIn = 0
    for _, e in ipairs(entries) do
        if e.kind == "entrega" then turnIn = turnIn + 1 end
    end
    local what = turnIn > 0 and ("%d para entregar"):format(turnIn) or nil
    local todo = #entries - turnIn
    if todo > 0 then what = (what and (what .. " y ") or "") .. ("%d por hacer"):format(todo) end
    Show(("%s: %s"):format(name or "Aquí", what), entries)
end

---------------------------------------------------------------------------
-- Al acercarte
---------------------------------------------------------------------------

local armed = {}   -- [q .. kind] = false mientras sigues cerca (ya avisado)

local function NearCheck()
    if not ns.IsOn("questNearby") or not ns.ready then return end
    if InCombatLockdown() or UnitOnTaxi("player") then return end
    local px, py, pinst = PlayerWorld()
    if not px then return end
    -- La zona también cambia sin evento al cruzar algunas fronteras.
    local map = CurrentZone()
    if map and map ~= lastZone then
        H.ZoneCheck()
        return
    end
    local closest = {}
    for _, s in ipairs(Spots()) do
        if s.inst == pinst then
            local key = s.q .. s.kind
            local d = Distance(s, px, py, pinst)
            local c = closest[key]
            if not c or d < c.d then closest[key] = { q = s.q, kind = s.kind, spot = s, d = d } end
        end
    end
    local target = ns.Nav.Target()
    local now, entries = GetTime(), {}
    for key, c in pairs(closest) do
        local radius = c.kind == "entrega" and NEAR_TURNIN or NEAR_OBJECTIVE
        if c.d > REARM then
            armed[key] = nil
        elseif c.d <= radius and armed[key] == nil then
            armed[key] = false
            local recent = announced[key] and now - announced[key] < AFTER_ZONE
            local heading = target and target.questID == c.q
            if not recent and not heading then entries[#entries + 1] = Entry(c.q, c.kind, c.spot, c.d) end
        end
    end
    if #entries > 0 then
        SortEntries(entries)
        for _, e in ipairs(entries) do announced[e.q .. e.kind] = now end
        local turnIn = entries[1].kind == "entrega"
        Show(turnIn and "Cerca de ti puedes entregar:" or "Cerca de ti tienes:", entries)
    end
end

---------------------------------------------------------------------------
-- Eventos
---------------------------------------------------------------------------

ns.On("QUEST_LOG_UPDATE", function() dirty = true end)
ns.On("QUEST_ACCEPTED", function() dirty = true end)
ns.On("QUEST_REMOVED", function() dirty = true end)

local function ZoneSoon()
    C_Timer.After(2, function()
        pcall(H.ZoneCheck)
        if ns.UI and ns.UI.IsShowing("misiones") then ns.RequestRefresh() end
    end)
end
ns.On("ZONE_CHANGED_NEW_AREA", ZoneSoon)
ns.On("PLAYER_CONTROL_GAINED", ZoneSoon) -- al bajar de un vuelo
ns.On("PLAYER_ENTERING_WORLD", function()
    -- Al entrar, con más calma: el juego y Questie aún están cargando.
    C_Timer.After(8, function() pcall(H.ZoneCheck) end)
end)

C_Timer.NewTicker(CHECK_EVERY, function() pcall(NearCheck) end)

-- Para /thesito debug.
function H.DebugLine()
    local map, name = CurrentZone()
    local entries = map and H.InZone(map) or {}
    local nearest, nearestText = math.huge, "nada"
    local px, py, pinst = PlayerWorld()
    for _, s in ipairs(Spots()) do
        local d = Distance(s, px, py, pinst)
        if d < nearest then nearest, nearestText = d, ("«%s» (%s, %s)"):format(Title(s.q), s.kind, Yards(d) or "?") end
    end
    local zoneCount = 0
    for _ in pairs(zoneOnly) do zoneCount = zoneCount + 1 end
    return ("zona %s (%s): %d cosas; %d sitios de %d misiones conocidos, %d solo con zona; lo más cerca: %s."):format(
        tostring(name), tostring(map), #entries, #spots, select(2, LogSignature():gsub("[^,]+", "")), zoneCount, nearestText)
end
