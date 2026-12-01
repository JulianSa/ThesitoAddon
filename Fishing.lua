-- Thesito Addon: modo pesca.
-- Todo responde a tus teclas: Thesito no pesca solo.
--  · Una tecla (Atajos > Thesito Addon > «Pescar: lanzar y recoger»): lanza
--    la caña y, mientras el corcho está en el agua, la misma tecla hace de
--    «Interactuar con el objetivo» y lo recoge.
--  · Al ponerte la caña: sube el sonido de los efectos (el chapoteo del
--    corcho), baja la música y el ambiente, deja oír el juego en segundo plano
--    y activa el despojo automático. Al quitártela, todo vuelve a como estaba
--    (lo que hayas cambiado tú mientras tanto no se toca).
--  · Panel: tu habilidad, si en esta zona se te escapan los peces, el cebo
--    que llevas (con botón para poner el mejor que tengas) y lo que pescas.
--  · Guía de dónde pescar según tu habilidad (/thesito pesca).
-- Datos de zonas y rangos: guía de pesca de Forever de Warcraft Tavern
-- (noviembre de 2026).

local _, ns = ...
local F = {}
ns.Fishing = F

local call = ns.call

local FISHING_SPELL = 7620
local FISHING = 356             -- profesión Pesca
local POLE_SUBCLASS = 20        -- arma "caña de pescar"
local FISH_BINDING = "CLICK ThesitoFishButton:LeftButton"
local LURE_BINDING = "CLICK ThesitoLureButton:LeftButton"

_G["BINDING_NAME_" .. FISH_BINDING] = "Pescar: lanzar y recoger"
_G["BINDING_NAME_" .. LURE_BINDING] = "Pescar: poner el mejor cebo"

-- Cebos: lo que suman a tu habilidad y lo que piden para usarlos.
local LURES = {
    { id = 6533, bonus = 100, need = 100 },   -- Atrayente acuadinámico
    { id = 34861, bonus = 100, need = 100 },  -- Anzuelo afilado
    { id = 6532, bonus = 75, need = 100 },    -- Adornos brillantes
    { id = 7307, bonus = 75, need = 100 },    -- Gusano carnívoro
    { id = 6530, bonus = 50, need = 50 },     -- Gusanos nocturnos
    { id = 6811, bonus = 50, need = 50 },     -- Lente acuadinámica
    { id = 6529, bonus = 25, need = 1 },      -- Adorno lustroso
}

-- Zonas según lo que piden: cast = desde qué habilidad pescas algo; full =
-- desde cuál ya no se escapa nada. horde = las más a mano para la Horda.
-- Los números son zonas del juego (su nombre sale en tu idioma).
local TIERS = {
    { cast = 1, full = 25,
      horde = { 14, 85, 17, 130, 215, 1637, 1638, 1497 },
      others = { 1, 12, 141, 148, 38, 40, 1519, 1537, 1657 },
      tip = { "Lo mejor: los bancos de restos flotantes de la costa de %s (este), %s (norte), %s y %s (oeste).", 14, 85, 17, 130 } },
    { cast = 51, full = 150,
      horde = { 331, 406, 267 },
      others = { 10, 44, 11 },
      tip = { "Para la Horda: %s, el lago de %s y la costa de %s.", 331, 406, 267 } },
    { cast = 126, full = 225,
      horde = { 400, 405, 15, 33, 45, 8, 36 },
      others = {},
      tip = { "Los bancos de %s (junto a %s), la Cala de Faldir en %s y las costas de %s y %s. En la Isla Jaguaro de %s piden más.", 33, 35, 45, 405, 15, 33 } },
    { cast = 201, full = 300,
      horde = { 440, 357, 16, 361, 47, 490, 28, 493 },
      others = {},
      tip = { "Salvo el Lago Jademir de %s y la bahía del norte de %s, que piden más.", 357, 16 } },
    { cast = 326, full = 425,
      horde = { 46, 41, 139, 1377, 618 },
      others = {},
      tip = { "Para pasar de 300 (con cebo) y los peces más raros." } },
}

-- Qué hacer al llegar al tope de cada rango.
local NEXT_RANK = {
    [75] = "aprende Oficial con cualquier instructor de pesca.",
    [150] = "aprende Experto con el libro de Old Man Heming, en Bahía del Botín (27,4; 77,0).",
    [225] = "aprende Artesano con la misión de Nat Pagle (Marjal Revolcafango, 58,6; 60,0), desde el nivel 35.",
}

---------------------------------------------------------------------------
-- Ayudas
---------------------------------------------------------------------------

local function AreaName(id)
    return (C_Map and C_Map.GetAreaInfo and call(C_Map.GetAreaInfo, id)) or ("zona " .. id)
end

local function FishingName()
    return ns.SpellName(FISHING_SPELL)
end

local function IsFishingSpell(spellID)
    local name = FishingName()
    return spellID ~= nil and name ~= nil and ns.SpellName(spellID) == name
end

local function PoleEquipped()
    local id = GetInventoryItemID("player", 16)
    if not id then return false end
    local _, _, _, _, _, classID, subclassID = call(C_Item.GetItemInfoInstant, id)
    return classID == 2 and subclassID == POLE_SUBCLASS
end

-- Tu habilidad: nivel, tope y lo que suma el cebo.
function F.Skill()
    if not (ns.Bags and ns.Bags.ProfessionRank) then return nil end
    return ns.Bags.ProfessionRank(FISHING)
end

-- Lo que pide la zona en la que estás (o nil si no la conozco).
local tierByName
local function ZoneTier(zoneName)
    if not tierByName then
        tierByName = {}
        for _, tier in ipairs(TIERS) do
            for _, list in ipairs({ tier.horde, tier.others }) do
                for _, id in ipairs(list) do
                    local name = C_Map and C_Map.GetAreaInfo and call(C_Map.GetAreaInfo, id)
                    if name then tierByName[name] = tier end
                end
            end
        end
    end
    return zoneName and tierByName[zoneName]
end

-- El cebo que llevas puesto: minutos que le quedan (o nil).
local function LureLeft()
    if not GetWeaponEnchantInfo then return nil end
    local has, expiration = GetWeaponEnchantInfo()
    if has and type(expiration) == "number" then return math.ceil(expiration / 60000) end
end

-- El mejor cebo de tus bolsas que puedes usar.
local function BestLure(rank)
    local have = {}
    local last = ns.Bags.LAST_BAG or NUM_BAG_SLOTS or 4
    for bag = 0, last do
        for slot = 1, call(C_Container.GetContainerNumSlots, bag) or 0 do
            local info = call(C_Container.GetContainerItemInfo, bag, slot)
            if info and info.itemID then have[info.itemID] = (have[info.itemID] or 0) + (info.stackCount or 1) end
        end
    end
    for _, lure in ipairs(LURES) do
        if have[lure.id] and (rank or 0) >= lure.need then
            return lure, have[lure.id], (C_Item.GetItemNameByID and call(C_Item.GetItemNameByID, lure.id)) or ("cebo " .. lure.id)
        end
    end
end

local function KeyText(binding)
    local key = GetBindingKey and GetBindingKey(binding)
    if not key then return nil end
    return (GetBindingText and GetBindingText(key)) or key
end

---------------------------------------------------------------------------
-- Ajustes del juego mientras pescas
-- Se guarda lo que tenías y lo que puso Thesito; al terminar solo se
-- devuelve lo que sigue como lo dejó Thesito.
---------------------------------------------------------------------------

local GetCV = (C_CVar and C_CVar.GetCVar) or GetCVar
local SetCV = (C_CVar and C_CVar.SetCVar) or SetCVar

local WANT = {
    SoftTargetInteract = "3",          -- el corcho se puede recoger con «Interactuar»
    autoLootDefault = "1",             -- despojo automático
}
local WANT_SOUND = {
    Sound_EnableAllSound = "1",
    Sound_EnableSFX = "1",
    Sound_SFXVolume = "1",
    Sound_EnableSoundWhenGameIsInBG = "1",
    Sound_MusicVolume = "0.1",
    Sound_AmbienceVolume = "0.1",
}

local function Same(a, b)
    local na, nb = tonumber(a), tonumber(b)
    if na and nb then return math.abs(na - nb) < 0.001 end
    return tostring(a) == tostring(b)
end

local function SetCVars(list)
    ns.db.fishCVars = ns.db.fishCVars or {}
    for cvar, value in pairs(list) do
        local current = call(GetCV, cvar)
        if current ~= nil and not Same(current, value) then
            if ns.db.fishCVars[cvar] == nil then ns.db.fishCVars[cvar] = { old = current, ours = value } end
            call(SetCV, cvar, value)
        end
    end
end

-- only: devolver solo esos ajustes (por ejemplo, el sonido); sin él, todos.
local function RestoreCVars(only)
    local saved = ns.db and ns.db.fishCVars
    if not saved then return end
    for cvar, s in pairs(saved) do
        if not only or only[cvar] then
            local current = call(GetCV, cvar)
            if current ~= nil and Same(current, s.ours) then call(SetCV, cvar, s.old) end
            saved[cvar] = nil
        end
    end
    if not next(saved) then ns.db.fishCVars = nil end
end

---------------------------------------------------------------------------
-- La tecla: lanzar y, con el corcho en el agua, recoger
---------------------------------------------------------------------------

local fishButton = CreateFrame("Button", "ThesitoFishButton", UIParent, "SecureActionButtonTemplate")
fishButton:SetSize(1, 1)
fishButton:SetPoint("TOPLEFT", UIParent, "TOPLEFT", -10, 10)
-- Los botones nuevos del juego eligen ellos si actúan al pulsar o al soltar.
fishButton:RegisterForClicks(SecureActionButtonMixin and "AnyDown" or "AnyUp", SecureActionButtonMixin and "AnyUp" or nil)
fishButton:SetAttribute("type", "spell")

local binder = CreateFrame("Frame")
local fishingNow = false
local pendingCombat = false

local function SetupButton()
    if InCombatLockdown() then
        pendingCombat = true
        return
    end
    local name = FishingName()
    if name then fishButton:SetAttribute("spell", name) end
end

-- Mientras el corcho está en el agua, tu tecla de pescar recoge.
local function UseInteract(on)
    if InCombatLockdown() then
        pendingCombat = true -- se arregla al salir de combate (F.Update)
        return
    end
    ClearOverrideBindings(binder)
    if not on then return end
    for _, key in ipairs({ GetBindingKey(FISH_BINDING) }) do
        SetOverrideBinding(binder, true, key, "INTERACTTARGET")
    end
end

---------------------------------------------------------------------------
-- El panel
---------------------------------------------------------------------------

local panel, lureButton
local session = { catches = 0, items = {}, startRank = nil, zone = nil }

local function SavePanel()
    local point, _, relPoint, x, y = panel:GetPoint(1)
    ns.db.fishPanelPos = { point, relPoint, x, y }
end

local function Panel()
    if panel then return panel end
    panel = CreateFrame("Frame", "ThesitoFishPanel", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    panel:SetSize(290, 150)
    panel:SetFrameStrata("MEDIUM")
    panel:SetClampedToScreen(true)
    panel:SetMovable(true)
    panel:EnableMouse(true)
    panel:RegisterForDrag("LeftButton")
    -- Lleva un botón protegido (el del cebo): en combate el juego no deja
    -- moverlo y daría el aviso de acción bloqueada.
    panel:SetScript("OnDragStart", function(self)
        if not InCombatLockdown() then self:StartMoving() end
    end)
    panel:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        if not InCombatLockdown() then SavePanel() end
    end)
    if panel.SetBackdrop then
        panel:SetBackdrop({
            bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            tile = true, tileSize = 16, edgeSize = 16,
            insets = { left = 4, right = 4, top = 4, bottom = 4 },
        })
        panel:SetBackdropColor(0, 0, 0, 0.8)
        panel:SetBackdropBorderColor(0.3, 0.6, 0.9)
    end
    panel.text = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    panel.text:SetPoint("TOPLEFT", 10, -10)
    panel.text:SetWidth(270)
    panel.text:SetJustifyH("LEFT")
    panel.text:SetJustifyV("TOP")
    panel.text:SetSpacing(2)

    lureButton = CreateFrame("Button", "ThesitoLureButton", panel, "SecureActionButtonTemplate,UIPanelButtonTemplate")
    lureButton:SetSize(132, 20)
    lureButton:SetPoint("BOTTOMLEFT", 10, 8)
    lureButton:RegisterForClicks(SecureActionButtonMixin and "AnyDown" or "AnyUp", SecureActionButtonMixin and "AnyUp" or nil)
    lureButton:SetAttribute("type", "macro")
    lureButton:SetText("Poner cebo")
    if lureButton.SetMotionScriptsWhileDisabled then lureButton:SetMotionScriptsWhileDisabled(true) end
    lureButton:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Cebo")
        GameTooltip:AddLine(self.tip or "", 1, 1, 1, true)
        local key = KeyText(LURE_BINDING)
        if key then GameTooltip:AddLine("Tecla: " .. key, 0.7, 0.7, 0.7) end
        GameTooltip:Show()
    end)
    lureButton:HookScript("OnLeave", GameTooltip_Hide)

    local guide = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    guide:SetSize(132, 20)
    guide:SetPoint("BOTTOMRIGHT", -10, 8)
    guide:SetText("Guía de pesca")
    guide:SetScript("OnClick", function() ns.UI.Open("pesca") end)

    panel:ClearAllPoints()
    local p = ns.db.fishPanelPos
    if p then
        panel:SetPoint(p[1], UIParent, p[2], p[3], p[4])
    else
        panel:SetPoint("CENTER", UIParent, "CENTER", 320, -140)
    end
    panel:Hide()
    local elapsed = 0
    panel:SetScript("OnUpdate", function(_, dt)
        elapsed = elapsed + dt
        if elapsed >= 1 then
            elapsed = 0
            F.RefreshPanel()
        end
    end)
    return panel
end

-- El cebo que pondría el botón (solo fuera de combate: es un botón protegido).
local function SetupLure(rank)
    if not lureButton or InCombatLockdown() then return end
    local lure, count, name = BestLure(rank)
    if lure then
        lureButton:SetAttribute("macrotext", ("/use item:%d\n/use 16"):format(lure.id))
        lureButton:SetText(("Cebo +%d (%d)"):format(lure.bonus, count))
        lureButton:Enable()
        lureButton.tip = ("Pone %s en la caña: +%d a tu habilidad durante unos minutos."):format(name, lure.bonus)
    else
        lureButton:SetAttribute("macrotext", nil)
        lureButton:SetText("Sin cebos")
        lureButton:Disable()
        lureButton.tip = "No tienes cebos que puedas usar. Los venden los proveedores de pesca."
    end
end

function F.RefreshPanel()
    if not (panel and panel:IsShown()) then return end
    local rank, maxRank, modifier = F.Skill()
    local lines = {}
    if rank then
        local extra = (modifier and modifier > 0) and (" |cff40ff40(+%d de cebo)|r"):format(modifier) or ""
        lines[1] = ("|cff80c0ffThesito · Pesca|r %d/%d%s"):format(rank, maxRank or 0, extra)
        if maxRank and rank >= maxRank and NEXT_RANK[maxRank] then
            lines[#lines + 1] = "|cffff9933¡Tope! Ya no subes:|r " .. NEXT_RANK[maxRank]
        end
    else
        lines[1] = "|cff80c0ffThesito · Pesca|r |cff9d9d9d(no sé tu habilidad)|r"
    end
    local zone = GetRealZoneText and GetRealZoneText()
    local tier = ZoneTier(zone)
    if tier and rank then
        local total = rank + (modifier or 0)
        if total >= tier.full then
            lines[#lines + 1] = ("Aquí (%s): |cff40ff40no se te escapa nada|r (pide %d)."):format(zone, tier.full)
        elseif total >= tier.cast then
            lines[#lines + 1] = ("Aquí (%s): |cffff9933se te escaparán algunos|r: pide %d y tienes %d."):format(zone, tier.full, total)
        else
            lines[#lines + 1] = ("Aquí (%s): |cffff5050no pescarás nada|r: pide %d."):format(zone, tier.cast)
        end
    elseif zone then
        lines[#lines + 1] = ("|cff9d9d9dNo sé cuánto pide %s.|r"):format(zone)
    end
    local left = LureLeft()
    lines[#lines + 1] = left and ("Cebo puesto: %d min."):format(left) or "|cffff9933Sin cebo.|r"
    local key = KeyText(FISH_BINDING)
    lines[#lines + 1] = key and ("Tecla |cffffffff%s|r: lanzar y, cuando pique, recoger."):format(key)
        or "|cffff9933Ponle una tecla:|r Opciones > Atajos > Thesito Addon > «Pescar: lanzar y recoger»."
    if session.catches > 0 then
        local gained = (rank and session.startRank) and (rank - session.startRank) or 0
        lines[#lines + 1] = ("Hoy: %d capturas%s."):format(session.catches, gained > 0 and (" y +" .. gained .. " de habilidad") or "")
    end
    panel.text:SetText(table.concat(lines, "\n"))
    -- El panel lleva un botón protegido: en combate no se le cambia el tamaño.
    if not InCombatLockdown() then
        panel:SetHeight(panel.text:GetStringHeight() + 50)
        SetupLure(rank)
    end
end

---------------------------------------------------------------------------
-- Entrar y salir del modo pesca (al ponerte o quitarte la caña)
---------------------------------------------------------------------------

local active = false

function F.Update()
    if not ns.db then return end
    if InCombatLockdown() then
        pendingCombat = true
        return
    end
    SetupButton()
    local want = ns.IsOn("fishing") and PoleEquipped()
    if want then
        SetCVars(WANT)
        if ns.IsOn("fishingSound") then SetCVars(WANT_SOUND) else RestoreCVars(WANT_SOUND) end
        if not active then
            active = true
            session.startRank = session.startRank or F.Skill()
        end
        UseInteract(fishingNow)
        Panel():Show()
        F.RefreshPanel()
    else
        active = false
        fishingNow = false
        RestoreCVars()
        UseInteract(false)
        if panel then panel:Hide() end
    end
end

---------------------------------------------------------------------------
-- La guía (pestaña de la ventana: /thesito pesca)
---------------------------------------------------------------------------

local function ZoneList(ids)
    local names = {}
    for _, id in ipairs(ids) do names[#names + 1] = AreaName(id) end
    return table.concat(names, ", ")
end

local function Tip(tip)
    local args = {}
    for i = 2, #tip do args[#args + 1] = AreaName(tip[i]) end
    return tip[1]:format(unpack(args))
end

function F.GuideLines()
    local rank, maxRank, modifier = F.Skill()
    local total = rank and (rank + (modifier or 0))
    local L = {}
    local function add(s) L[#L + 1] = s or "" end

    add("|cff80c0ffGuía de pesca|r")
    if rank then
        add(("Tienes |cffffffff%d|r de %d%s."):format(rank, maxRank or 0,
            (modifier and modifier > 0) and (" (+%d del cebo)"):format(modifier) or ""))
        if maxRank and rank >= maxRank and NEXT_RANK[maxRank] then
            add("|cffff9933Has llegado al tope y ya no subes:|r " .. NEXT_RANK[maxRank])
        end
    else
        add("|cffff9933No sé tu habilidad de pesca: ¿la has aprendido? Cualquier instructor de pesca te la enseña.|r")
    end
    add("")

    add("|cffffd200Cómo subir más rápido|r")
    add("• Pesca donde no se te escape nada: cada pez que se escapa es tiempo perdido y no sube.")
    add("• El cebo suma habilidad unos minutos y cuenta para que no se escapen. El botón del panel pone el mejor que tengas.")
    add("• En los bancos de peces (las manchas que se mueven en el agua) sale más y mejor.")
    add("• Lo que pesques sube Cocina: no lo vendas sin mirar.")
    add("• Ponle una tecla a «Pescar: lanzar y recoger» (Opciones > Atajos > Thesito Addon) y equípate la caña: sale el panel de pesca.")
    add("")

    add("|cffffd200Dónde pescar según tu habilidad|r")
    for _, tier in ipairs(TIERS) do
        local mark = ""
        if total then
            if total >= tier.full then
                mark = " |cff40ff40(ya no se te escapa nada)|r"
            elseif total >= tier.cast then
                mark = " |cffff9933(se te escapan algunos)|r"
            else
                mark = " |cff9d9d9d(aún no puedes)|r"
            end
        end
        add(("|cffffffffDesde %d, sin que se escape nada desde %d|r%s"):format(tier.cast, tier.full, mark))
        add("    " .. ZoneList(tier.horde) .. (#tier.others > 0 and ("  |cff9d9d9d(y de la Alianza: " .. ZoneList(tier.others) .. ")|r") or ""))
        add("    |cff9d9d9d" .. Tip(tier.tip) .. "|r")
    end
    if total then
        local best
        for _, tier in ipairs(TIERS) do
            if total >= tier.full then best = tier end
        end
        add("")
        if best then
            add(("|cff40ff40Para ti ahora:|r cualquiera de las zonas «sin que se escape nada desde %d» o de antes; elige la que te pille más cerca."):format(best.full))
        else
            add("|cff40ff40Para ti ahora:|r las ciudades y las zonas de inicio, hasta 25.")
        end
    end
    add("")

    add("|cffffd200Rangos (hasta dónde puedes subir)|r")
    add(("• Aprendiz (hasta 75) y Oficial (hasta 150): con cualquier instructor de pesca. Para la Horda los hay en %s, %s, %s, Poblado Sen'jin (%s), junto al lago de %s y en Poblado Pezuña de Sangre (%s)."):format(
        AreaName(1637), AreaName(1638), AreaName(1497), AreaName(14), AreaName(85), AreaName(215)))
    local book = (C_Item.GetItemNameByID and call(C_Item.GetItemNameByID, 16083)) or "Expert Fishing - The Bass and You"
    add(("• Experto (hasta 225): desde 125, con el libro «%s» que vende Old Man Heming en %s (27,4; 77,0). También sale en la casa de subastas."):format(book, AreaName(35)))
    add(("• Artesano (hasta 300): desde el nivel 35 y 225 de habilidad, con la misión de Nat Pagle, en una isla al suroeste de Theramore (%s, 58,6; 60,0). Te pide cuatro peces especiales de %s, el norte de %s, la costa de %s y un río de %s (para este, la guía aconseja mucha habilidad y cebo)."):format(
        AreaName(15), AreaName(8), AreaName(33), AreaName(405), AreaName(357)))
    add("")
    add("|cff9d9d9dZonas y rangos: guía de pesca de Forever de Warcraft Tavern (noviembre de 2026). Algunas zonas propias de Forever (como Riverglades o la Isla de Zephras) no salen en la lista.|r")
    return L
end

---------------------------------------------------------------------------
-- Eventos
---------------------------------------------------------------------------

ns.On("UNIT_SPELLCAST_CHANNEL_START", function(unit, _, spellID)
    if unit ~= "player" or not active or not IsFishingSpell(spellID) then return end
    fishingNow = true
    UseInteract(true)
end)

ns.On("UNIT_SPELLCAST_CHANNEL_STOP", function(unit)
    if unit ~= "player" or not fishingNow then return end
    fishingNow = false
    UseInteract(false)
end)

-- Lo que pescas.
ns.On("LOOT_OPENED", function()
    if not (active and IsFishingLoot and IsFishingLoot()) then return end
    session.catches = session.catches + 1
    local zone = (GetRealZoneText and GetRealZoneText()) or "?"
    ns.db.fishLog = ns.db.fishLog or {}
    ns.db.fishLog[zone] = ns.db.fishLog[zone] or {}
    local log = ns.db.fishLog[zone]
    for i = 1, (GetNumLootItems and GetNumLootItems()) or 0 do
        local link = GetLootSlotLink and GetLootSlotLink(i)
        local id = link and tonumber(link:match("item:(%d+)"))
        if id then
            local _, _, quantity = GetLootSlotInfo(i)
            quantity = tonumber(quantity) or 1
            session.items[id] = (session.items[id] or 0) + quantity
            log[id] = (log[id] or 0) + quantity
        end
    end
    F.RefreshPanel()
end)

ns.On("PLAYER_EQUIPMENT_CHANGED", function(slot)
    if slot == nil or slot == 16 then F.Update() end
end)

ns.On("PLAYER_REGEN_ENABLED", function()
    if pendingCombat then
        pendingCombat = false
        F.Update()
    end
end)

ns.On("BAG_UPDATE_DELAYED", function()
    if panel and panel:IsShown() then F.RefreshPanel() end
end)

ns.On("UPDATE_BINDINGS", function()
    if panel and panel:IsShown() then F.RefreshPanel() end
end)

-- Al entrar: si el juego se cerró pescando, se devuelven los ajustes.
local started = false
ns.On("PLAYER_ENTERING_WORLD", function()
    if started then return end
    started = true
    C_Timer.After(3, function() F.Update() end)
end)

-- Para /thesito debug.
function F.DebugLine()
    local rank, maxRank, modifier = F.Skill()
    local zone = GetRealZoneText and GetRealZoneText()
    local tier = ZoneTier(zone)
    local saved = 0
    for _ in pairs(ns.db and ns.db.fishCVars or {}) do saved = saved + 1 end
    return ("habilidad %s/%s (+%s); caña %s; modo %s; zona %s pide %s; tecla %s; ajustes guardados %d; interactuar %s."):format(
        tostring(rank), tostring(maxRank), tostring(modifier), PoleEquipped() and "sí" or "no", active and "sí" or "no",
        tostring(zone), tier and (tier.cast .. "/" .. tier.full) or "?", tostring(KeyText(FISH_BINDING)),
        saved, tostring(call(GetCV, "SoftTargetInteract")))
end
