-- Thesito Addon: ventana de bolsas propia, con secciones.
-- Sustituye a la ventana de bolsas del juego: se abre y se cierra cuando el
-- juego abre o cierra sus bolsas (tecla B, vendedor, banco, buzón...), y las
-- del juego se quedan escondidas. Las casillas usan la plantilla de casilla
-- de bolsa del propio juego, así que el clic derecho (usar, equipar, vender),
-- arrastrar, partir montones o enlazar en el chat funcionan como siempre.
-- Las secciones y la explicación de cada objeto son las de la pestaña Bolsas.

local _, ns = ...
local W = {}
ns.BagWindow = W

local call = ns.call

local BUTTON, GAP, COLUMNS, PAD = 37, 4, 10, 12
local HEADER_H, TOP, FOOTER = 20, 58, 34
local LAST_BAG = NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4
local EMPTY_TEXTURE = "Interface\\PaperDoll\\UI-Backpack-EmptySlot"

-- Addons de bolsas que ya cambian la ventana: si hay alguno, por defecto no
-- usamos la nuestra (se puede forzar con la casilla de la pestaña Bolsas).
local OTHER_BAG_ADDONS = { "Bagnon", "Baganator", "AdiBags", "BetterBags", "ArkInventory", "Combuctor", "ForeverBags", "PrimeBags" }

local function OtherBagAddon()
    for _, name in ipairs(OTHER_BAG_ADDONS) do
        local loaded
        if C_AddOns and C_AddOns.IsAddOnLoaded then
            loaded = call(C_AddOns.IsAddOnLoaded, name)
        elseif IsAddOnLoaded then
            loaded = call(IsAddOnLoaded, name)
        end
        if loaded then return name end
    end
end

function W.Enabled()
    if not ns.db then return false end
    if ns.db.ownBags == nil then return not OtherBagAddon() end
    return ns.db.ownBags and true or false
end

---------------------------------------------------------------------------
-- Ventana
---------------------------------------------------------------------------

local frame, content, search, slotsText, moneyText
local bagParents, slotButtons, headers = {}, {}, {}
local pending, afterCombat = false, false
local protectedButtons = false -- si las casillas del juego son protegidas, no se mueven en combate
local Layout

function W.RequestLayout()
    if pending or not (frame and frame:IsShown()) then return end
    pending = true
    C_Timer.After(0.05, function() Layout() end)
end

local function SavePosition()
    local point, _, relPoint, x, y = frame:GetPoint(1)
    ns.db.bagWindowPos = { point, relPoint, x, y }
end

local function ApplyPosition()
    frame:ClearAllPoints()
    local p = ns.db.bagWindowPos
    if p then
        frame:SetPoint(p[1], UIParent, p[2], p[3], p[4])
    else
        frame:SetPoint("BOTTOMRIGHT", UIParent, "BOTTOMRIGHT", -90, 110)
    end
end

-- Las casillas cuelgan de un marco por bolsa cuyo ID es el de la bolsa: así
-- la plantilla del juego sabe de qué bolsa es cada casilla.
local function BagParent(bag)
    local p = bagParents[bag]
    if not p then
        p = CreateFrame("Frame", nil, content)
        p:SetID(bag)
        p:SetAllPoints(content)
        bagParents[bag] = p
    end
    return p
end

local function ItemName(info)
    return type(info.hyperlink) == "string" and info.hyperlink:match("%[(.-)%]") or nil
end

-- Nombre de una bolsa puesta para la vista por bolsas ("Mochila", "Bolsa de
-- lana (bolsa de encantamiento)"...).
local function BagTitle(bag, family)
    local name
    if bag == 0 then
        name = BACKPACK_TOOLTIP or "Mochila"
    else
        name = (C_Container.GetBagName and call(C_Container.GetBagName, bag)) or (GetBagName and call(GetBagName, bag))
    end
    name = name or ("Bolsa " .. bag)
    if family ~= 0 then name = name .. " |cff8cc8ff(" .. ns.Bags.FamilyName(family) .. ")|r" end
    return name
end

-- Añade a la ayuda del juego lo que dice Thesito de ese objeto. El juego
-- rehace la ayuda cada poco mientras tienes el ratón encima, así que la
-- línea se añade cada vez que se construye la ayuda de un objeto.
local function AddThesitoLine(tooltip)
    local owner = tooltip and tooltip.GetOwner and tooltip:GetOwner()
    local e = type(owner) == "table" and owner.thesitoEntry
    if e and e.note and e.note ~= "" then
        tooltip:AddLine(" ")
        tooltip:AddLine("|cff9482c9Thesito:|r " .. e.note, 1, 1, 1, true)
    end
end

local postCall = false
if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
    postCall = pcall(TooltipDataProcessor.AddTooltipPostCall, Enum.TooltipDataType.Item, function(tooltip)
        if tooltip == GameTooltip then AddThesitoLine(tooltip) end
    end)
end

local function OnEnterSlot(b)
    if b.thesitoFree then
        GameTooltip:SetOwner(b, "ANCHOR_RIGHT")
        local kind = b.thesitoFreeKind
        if kind and kind ~= "normal" then
            GameTooltip:SetText(("Casillas vacías de tu %s: %d"):format(kind, b.thesitoFree))
            GameTooltip:AddLine("Solo caben las cosas de ese tipo. Suelta aquí una para guardarla ahí.", 1, 1, 1, true)
        else
            GameTooltip:SetText(("Casillas vacías: %d"):format(b.thesitoFree))
            GameTooltip:AddLine("Suelta aquí un objeto para guardarlo en la primera casilla libre.", 1, 1, 1, true)
        end
        GameTooltip:Show()
        return
    end
    if not postCall and GameTooltip:IsOwned(b) then
        AddThesitoLine(GameTooltip)
        GameTooltip:Show()
    end
end

local buttonCount = 0
local function SlotButton(bag, slot)
    slotButtons[bag] = slotButtons[bag] or {}
    local b = slotButtons[bag][slot]
    if b then return b end
    buttonCount = buttonCount + 1
    local name = "ThesitoBagSlot" .. buttonCount
    local ok, made = pcall(CreateFrame, "ItemButton", name, BagParent(bag), "ContainerFrameItemButtonTemplate")
    b = ok and made or CreateFrame("Button", name, BagParent(bag), "ContainerFrameItemButtonTemplate")
    b:SetID(slot)
    if b.SetBagID then call(b.SetBagID, b, bag) end
    -- La plantilla espera estar dentro de una ventana de bolsas del juego:
    -- sus eventos y su OnShow los llevamos nosotros.
    b:SetScript("OnEvent", nil)
    b:SetScript("OnShow", nil)
    b:SetSize(BUTTON, BUTTON)
    if b.NewItemTexture then b.NewItemTexture:Hide() end
    if b.BattlepayItemTexture then b.BattlepayItemTexture:Hide() end
    b:HookScript("OnEnter", OnEnterSlot)
    if b.IsProtected and b:IsProtected() then protectedButtons = true end
    slotButtons[bag][slot] = b
    return b
end

-- Crea de antemano todas las casillas (fuera de combate), por si abres las
-- bolsas en mitad de un combate.
local function PrecreateButtons()
    if InCombatLockdown() or not frame then return end
    for bag = 0, LAST_BAG do
        local n = call(C_Container.GetContainerNumSlots, bag) or 0
        for slot = 1, n do
            local b = SlotButton(bag, slot)
            if not frame:IsShown() then b:Hide() end
        end
    end
end

local function SetQuestMark(b, bag, slot)
    local mark = b.IconQuestTexture or (b:GetName() and _G[b:GetName() .. "IconQuestTexture"])
    if not mark then return end
    local q = call(C_Container.GetContainerItemQuestInfo, bag, slot)
    if q and q.questID and not q.isActive then
        mark:SetTexture(TEXTURE_ITEM_QUEST_BANG)
        mark:Show()
    elseif q and (q.questID or q.isQuestItem) then
        mark:SetTexture(TEXTURE_ITEM_QUEST_BORDER)
        mark:Show()
    else
        mark:Hide()
    end
end

local function UpdateSlot(b, bag, slot, info, e)
    b.thesitoEntry, b.thesitoFree, b.thesitoFreeKind = e, nil, nil
    if SetItemButtonTexture then SetItemButtonTexture(b, info and info.iconFileID or EMPTY_TEXTURE) end
    if SetItemButtonTextureVertexColor then SetItemButtonTextureVertexColor(b, 1, 1, 1) end
    if SetItemButtonCount then SetItemButtonCount(b, info and info.stackCount or 0) end
    if SetItemButtonQuality then call(SetItemButtonQuality, b, info and info.quality, info and info.hyperlink) end
    if SetItemButtonDesaturated then SetItemButtonDesaturated(b, info and info.isLocked or false) end
    if info then
        SetQuestMark(b, bag, slot)
    else
        local mark = b.IconQuestTexture
        if mark then mark:Hide() end
    end
    -- La moneda de "basura" marca lo que Thesito te dice que vendas o tires.
    if b.JunkIcon then b.JunkIcon:SetShown(e ~= nil and e.group == "tirar") end
    if b.Cooldown then
        if info then
            local start, duration, enable = call(C_Container.GetContainerItemCooldown, bag, slot)
            if CooldownFrame_Set then CooldownFrame_Set(b.Cooldown, start or 0, duration or 0, enable) end
        else
            b.Cooldown:Hide()
        end
    end
end

local function Header(i)
    local h = headers[i]
    if h then return h end
    h = CreateFrame("Button", nil, content)
    h:SetHeight(HEADER_H - 2)
    h.text = h:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    h.text:SetPoint("LEFT", 2, 0)
    h.line = h:CreateTexture(nil, "ARTWORK")
    h.line:SetHeight(1)
    h.line:SetPoint("BOTTOMLEFT", 0, 0)
    h.line:SetPoint("BOTTOMRIGHT", 0, 0)
    h.line:SetColorTexture(1, 0.82, 0, 0.45)
    h:SetScript("OnClick", function(self)
        if not self.key then return end
        ns.db.bagCollapsed = ns.db.bagCollapsed or {}
        ns.db.bagCollapsed[self.key] = not ns.db.bagCollapsed[self.key] or nil
        Layout()
    end)
    h:SetScript("OnEnter", function(self)
        if not self.key then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Clic para plegar o desplegar la sección.", 1, 1, 1)
        GameTooltip:Show()
    end)
    h:SetScript("OnLeave", GameTooltip_Hide)
    headers[i] = h
    return h
end

local function Less(a, b)
    local ka, kb = a.key, b.key
    if ka.rank ~= kb.rank then return ka.rank < kb.rank end
    if (ka.skill or 0) ~= (kb.skill or 0) then return (ka.skill or 0) < (kb.skill or 0) end
    if ka.class ~= kb.class then return ka.class < kb.class end
    if ka.sub ~= kb.sub then return ka.sub < kb.sub end
    if ka.quality ~= kb.quality then return ka.quality > kb.quality end
    if ka.name ~= kb.name then return ka.name < kb.name end
    if a.info.itemID ~= b.info.itemID then return a.info.itemID < b.info.itemID end
    if a.bag ~= b.bag then return a.bag < b.bag end
    return a.slot < b.slot
end

Layout = function()
    pending = false
    if not (frame and frame:IsShown()) then return end
    if protectedButtons and InCombatLockdown() then
        afterCombat = true
        return
    end

    local list = ns.Bags.Analyze()
    local keys = ns.Bags.SortKeys(list)
    local byItem = {}
    for _, e in ipairs(list) do byItem[e.itemID] = e end

    local sectionsDef = ns.Bags.SORT_SECTIONS
    local sections = {}
    for i = 1, #sectionsDef do sections[i] = {} end

    -- Casillas vacías por tipo de bolsa (normales, de componentes, de hierbas...).
    local used, total, free = 0, 0, 0
    local freeByType, freeTypes = {}, {}
    for bag = 0, LAST_BAG do
        local n = call(C_Container.GetContainerNumSlots, bag) or 0
        local family = ns.Bags.BagFamily(bag)
        for slot = 1, n do
            total = total + 1
            local info = call(C_Container.GetContainerItemInfo, bag, slot)
            if info and info.itemID then
                used = used + 1
                local key = keys[info.itemID] or keys.default
                local into = sections[key.section] or sections[#sections]
                into[#into + 1] = { bag = bag, slot = slot, info = info, key = key, e = byItem[info.itemID] }
            else
                free = free + 1
                local t = freeByType[family]
                if not t then
                    t = { family = family, count = 0, bag = bag, slot = slot }
                    freeByType[family] = t
                    freeTypes[#freeTypes + 1] = t
                end
                t.count = t.count + 1
            end
        end
    end
    table.sort(freeTypes, function(a, b)
        if (a.family == 0) ~= (b.family == 0) then return a.family == 0 end
        return a.bag < b.bag
    end)

    for _, bySlot in pairs(slotButtons) do
        for _, b in pairs(bySlot) do b:Hide() end
    end
    for _, h in pairs(headers) do h:Hide() end

    local query = strtrim(search:GetText() or ""):lower()
    local width = COLUMNS * BUTTON + (COLUMNS - 1) * GAP
    local collapsed = ns.db.bagCollapsed or {}
    local y, hi = 0, 0

    local function PlaceHeader(key, title, count)
        hi = hi + 1
        local h = Header(hi)
        h.key = key
        h:ClearAllPoints()
        h:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
        h:SetWidth(width)
        local sign = key and (collapsed[key] and "|cff9d9d9d+|r " or "|cff9d9d9d-|r ") or ""
        local countText = type(count) == "number" and ("(%d)"):format(count) or count
        h.text:SetText(("%s%s |cff9d9d9d%s|r"):format(sign, title, countText))
        h:Show()
        y = y + HEADER_H
    end

    local function PlaceButton(b, i)
        local col, row = (i - 1) % COLUMNS, math.floor((i - 1) / COLUMNS)
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", content, "TOPLEFT", col * (BUTTON + GAP), -(y + row * (BUTTON + GAP)))
        b:Show()
    end

    -- Lo que buscas en el buscador se ve normal; lo demás, apagado.
    local function Alpha(info)
        if query == "" then return 1 end
        local name = info and (ItemName(info) or ""):lower()
        return (name and name:find(query, 1, true)) and 1 or 0.25
    end

    if ns.db.bagView == "bolsas" then
        -- Vista por bolsas: cada bolsa con todas sus casillas, en su orden,
        -- como la ventana del juego con las bolsas separadas.
        for bag = 0, LAST_BAG do
            local n = call(C_Container.GetContainerNumSlots, bag) or 0
            if n > 0 then
                local family = ns.Bags.BagFamily(bag)
                local infos, usedHere = {}, 0
                for slot = 1, n do
                    local info = call(C_Container.GetContainerItemInfo, bag, slot)
                    if info and info.itemID then
                        infos[slot] = info
                        usedHere = usedHere + 1
                    end
                end
                local key = "bolsa:" .. bag
                PlaceHeader(key, BagTitle(bag, family), ("(%d/%d)"):format(usedHere, n))
                if not collapsed[key] then
                    for slot = 1, n do
                        local info = infos[slot]
                        local b = SlotButton(bag, slot)
                        UpdateSlot(b, bag, slot, info, info and byItem[info.itemID])
                        if not info and family ~= 0 and SetItemButtonTextureVertexColor then
                            SetItemButtonTextureVertexColor(b, 0.55, 0.8, 1)
                        end
                        b:SetAlpha(Alpha(info))
                        PlaceButton(b, slot)
                    end
                    y = y + math.ceil(n / COLUMNS) * (BUTTON + GAP)
                end
                y = y + 6
            end
        end
    else
        for s, items in ipairs(sections) do
            if #items > 0 then
                table.sort(items, Less)
                local def = sectionsDef[s]
                local key = def.title
                PlaceHeader(key, def.title:sub(1, 1):upper() .. def.title:sub(2), #items)
                if not collapsed[key] then
                    for i, it in ipairs(items) do
                        local b = SlotButton(it.bag, it.slot)
                        UpdateSlot(b, it.bag, it.slot, it.info, it.e)
                        b:SetAlpha(Alpha(it.info))
                        PlaceButton(b, i)
                    end
                    y = y + math.ceil(#items / COLUMNS) * (BUTTON + GAP)
                end
                y = y + 6
            end
        end

        -- Casillas vacías: una por tipo de bolsa, con cuántas hay. Al soltar
        -- ahí un objeto va a la primera casilla libre de ese tipo. Las de
        -- bolsas especiales salen en otro color.
        PlaceHeader(nil, "Casillas vacías", free)
        for i, t in ipairs(freeTypes) do
            local b = SlotButton(t.bag, t.slot)
            UpdateSlot(b, t.bag, t.slot, nil, nil)
            b.thesitoFree, b.thesitoFreeKind = t.count, ns.Bags.FamilyName(t.family)
            if SetItemButtonCount then SetItemButtonCount(b, t.count) end
            if t.family ~= 0 and SetItemButtonTextureVertexColor then SetItemButtonTextureVertexColor(b, 0.55, 0.8, 1) end
            b:SetAlpha(1)
            PlaceButton(b, i)
        end
        if #freeTypes > 0 then
            y = y + math.ceil(#freeTypes / COLUMNS) * (BUTTON + GAP)
        end
    end

    content:SetSize(width, math.max(1, y))
    frame:SetSize(width + PAD * 2, TOP + y + FOOTER)
    slotsText:SetText(("|cffffd200Casillas:|r %d/%d"):format(used, total))
    if W.freeButton then W.freeButton:SetShown(ns.IsOn("freeSlot")) end
    moneyText:SetText(ns.Money(GetMoney and GetMoney() or 0))
end

local function Create()
    if frame then return end
    frame = CreateFrame("Frame", "ThesitoBagsFrame", UIParent, "BasicFrameTemplateWithInset")
    frame:SetFrameStrata("MEDIUM")
    frame:SetToplevel(true)
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", function(self)
        -- Si las casillas del juego fueran protegidas, en combate no se mueve.
        if not (protectedButtons and InCombatLockdown()) then self:StartMoving() end
    end)
    frame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        SavePosition()
    end)
    if frame.TitleText then frame.TitleText:SetText("Bolsas de " .. (UnitName("player") or "?")) end
    tinsert(UISpecialFrames, "ThesitoBagsFrame")
    frame:Hide()

    search = CreateFrame("EditBox", nil, frame, "SearchBoxTemplate")
    search:SetHeight(20)
    search:SetPoint("TOPLEFT", PAD + 6, -30)
    search:SetPoint("TOPRIGHT", -PAD - 186, -30)
    search:SetAutoFocus(false)
    search:HookScript("OnTextChanged", function() W.RequestLayout() end)

    -- Cambiar entre la vista por secciones (todo junto y clasificado) y la
    -- vista por bolsas (cada bolsa por separado, como la del juego).
    local view = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    view:SetSize(90, 20)
    view:SetPoint("TOPRIGHT", -PAD - 88, -30)
    view:SetNormalFontObject(GameFontNormalSmall)
    view:SetHighlightFontObject(GameFontHighlightSmall)
    local function ViewText()
        view:SetText(ns.db.bagView == "bolsas" and "Por secciones" or "Por bolsas")
    end
    view:SetScript("OnShow", ViewText)
    view:SetScript("OnClick", function(self)
        ns.db.bagView = (ns.db.bagView == "bolsas") and "secciones" or "bolsas"
        ViewText()
        Layout()
        if GameTooltip:IsOwned(self) then self:GetScript("OnEnter")(self) end
    end)
    view:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        if ns.db.bagView == "bolsas" then
            GameTooltip:SetText("Ver por secciones: todo junto y clasificado (misiones, consumibles, profesiones...).", 1, 1, 1, true)
        else
            GameTooltip:SetText("Ver por bolsas: cada bolsa por separado, casilla a casilla, como la del juego.", 1, 1, 1, true)
        end
        GameTooltip:Show()
    end)
    view:SetScript("OnLeave", GameTooltip_Hide)
    ViewText()

    local analysis = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    analysis:SetSize(84, 20)
    analysis:SetPoint("TOPRIGHT", -PAD, -30)
    analysis:SetNormalFontObject(GameFontNormalSmall)
    analysis:SetHighlightFontObject(GameFontHighlightSmall)
    analysis:SetText("Análisis")
    analysis:SetScript("OnClick", function() ns.UI.Open("bolsas") end)
    analysis:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Abre la pestaña Bolsas de Thesito: qué vender, desencantar o guardar, y por qué.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    analysis:SetScript("OnLeave", GameTooltip_Hide)

    content = CreateFrame("Frame", nil, frame)
    content:SetPoint("TOPLEFT", PAD, -TOP)
    content:SetSize(1, 1)

    slotsText = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    slotsText:SetPoint("BOTTOMLEFT", PAD + 2, 12)

    -- "Liberar casilla": borra (o vende, con un vendedor abierto) el montón
    -- de "Para vender o tirar" que menos vale. Siempre pregunta antes.
    -- Clic derecho: abre DeleteCheapestItem, si lo tienes.
    local freeButton = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    freeButton:SetSize(108, 20)
    freeButton:SetPoint("BOTTOM", 0, 8)
    freeButton:SetNormalFontObject(GameFontNormalSmall)
    freeButton:SetHighlightFontObject(GameFontHighlightSmall)
    freeButton:SetText("Liberar casilla")
    freeButton:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    freeButton:SetScript("OnClick", function(_, mouse)
        if mouse == "RightButton" and SlashCmdList and SlashCmdList.DCI then
            SlashCmdList.DCI("")
        else
            ns.Bags.FreeSlot()
        end
    end)
    freeButton:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Liberar casilla")
        GameTooltip:AddLine("Lo que menos vale de «Para vender o tirar» (nunca cosas de misiones ni de tus profesiones). Con un vendedor abierto lo vende; si no, lo borra. Siempre te pregunta antes.", 1, 1, 1, true)
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(ns.Bags.FreeSlotText(ns.Bags.FreeSlotCandidate()), 1, 0.82, 0, true)
        if SlashCmdList and SlashCmdList.DCI then
            GameTooltip:AddLine("Clic derecho: abre DeleteCheapestItem.", 0.7, 0.7, 0.7, true)
        end
        GameTooltip:Show()
    end)
    freeButton:SetScript("OnLeave", GameTooltip_Hide)
    freeButton:SetShown(ns.IsOn("freeSlot"))
    W.freeButton = freeButton
    moneyText = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    moneyText:SetPoint("BOTTOMRIGHT", -PAD - 2, 12)

    -- Al cerrar la nuestra con la X no se tocan las del juego (si el addon las
    -- cerrara, el juego bloquearía después cosas como comprar casillas del
    -- banco). La tecla B sigue abriendo y cerrando la nuestra: ver Sync.
    frame:SetScript("OnHide", function()
        search:ClearFocus()
    end)
    frame:SetScript("OnShow", function() Layout() end)
    ApplyPosition()
end

function W.Show()
    Create()
    if not frame:IsShown() then frame:Show() end
end

function W.Hide()
    if frame and frame:IsShown() then frame:Hide() end
end

function W.IsShown()
    return frame ~= nil and frame:IsShown()
end

function W.ResetPosition()
    ns.db.bagWindowPos = nil
    if frame then ApplyPosition() end
end

---------------------------------------------------------------------------
-- Sustituir a las bolsas del juego
-- Las ventanas de bolsas del juego se siguen abriendo y cerrando como siempre,
-- pero dentro de un marco diminuto y transparente (visible para el juego: si
-- fuera un marco escondido, el juego dejaría de avisar cuando se abren). La
-- nuestra se abre y se cierra cuando se abren o se cierran ellas.
--
-- Importante: Thesito nunca llama a las funciones del juego que abren o
-- cierran bolsas (CloseAllBags, OpenAllBags, ToggleAllBags...). Si un addon
-- las llama, el juego las marca como "tocadas por un addon" y, más tarde, al
-- abrir el banco, bloquea comprar casillas con el aviso "ThesitoAddon se ha
-- bloqueado de una acción disponible solo para la interfaz de Blizzard".
-- Solo miramos (hooksecurefunc y HookScript, que no ensucian nada).
---------------------------------------------------------------------------

local tinyParent
local originalParent = {}

local function InventoryBag(bag)
    return type(bag) == "number" and bag >= 0 and bag <= LAST_BAG
end

local function BlizzardFrames()
    local list = {}
    if _G.ContainerFrameCombinedBags then list[#list + 1] = _G.ContainerFrameCombinedBags end
    for i = 1, (NUM_CONTAINER_FRAMES or 13) do
        local f = _G["ContainerFrame" .. i]
        if f then list[#list + 1] = f end
    end
    return list
end

local function IsInventoryFrame(f)
    return f == _G.ContainerFrameCombinedBags or InventoryBag(f:GetID())
end

function W.BlizzardBagsOpen()
    for _, f in ipairs(BlizzardFrames()) do
        if f:IsShown() and IsInventoryFrame(f) then return true end
    end
    return false
end

-- Qué hacer con la nuestra:
-- - Cuando las del juego se abren o se cierran (vendedor, banco, buzón...),
--   la nuestra hace lo mismo.
-- - Cuando pulsas la tecla B (o un icono de bolsa), la nuestra cambia: si
--   estaba cerrada se abre y si estaba abierta se cierra. Así sigue yendo
--   bien aunque la cerraras con la X y las del juego se quedaran abiertas
--   por detrás.
-- - Esc cierra las del juego y la nuestra.
local intent   -- true (abrir) / false (cerrar) / nil (seguir a las del juego)
local lastOpen = false

local function Sync()
    local open = W.BlizzardBagsOpen()
    if not W.Enabled() then
        intent, lastOpen = nil, open
        return
    end
    local want
    if intent ~= nil then
        want = intent
    elseif open ~= lastOpen then
        want = open
    end
    intent, lastOpen = nil, open
    if want == true then W.Show() elseif want == false then W.Hide() end
end

-- Al abrir todas las bolsas el juego abre una tras otra: esperamos a que
-- termine (un instante) antes de mirar.
local syncPending = false
local function SyncSoon()
    if syncPending then return end
    syncPending = true
    C_Timer.After(0, function()
        syncPending = false
        Sync()
    end)
end

-- Tecla B o icono de bolsa: la nuestra cambia. La ventana todavía no ha
-- cambiado (eso pasa en Sync, un instante después), así que aquí se ve cómo
-- estaba antes de pulsar.
local function OnToggle()
    intent = not (frame and frame:IsShown())
    SyncSoon()
end

-- El juego abre todas las bolsas (vendedor, banco, buzón...): la nuestra se
-- abre aunque las del juego ya estuvieran abiertas por detrás.
local function OnOpenAll()
    intent = true
    SyncSoon()
end

-- CloseAllBags() sin ventana es "cerrar todo" (Esc, una cinemática...). Con
-- ventana (al irte del vendedor) solo se cierran si las abrió esa ventana: lo
-- vemos en Sync, porque se cierran las del juego.
local function OnCloseAll(owner)
    if owner == nil then intent = false end
    SyncSoon()
end

local function Adopt(f)
    if not tinyParent then return end
    if W.Enabled() and IsInventoryFrame(f) then
        if f:GetParent() ~= tinyParent then f:SetParent(tinyParent) end
    elseif f:GetParent() == tinyParent then
        f:SetParent(originalParent[f] or UIParent)
    end
end

function W.SetEnabled(on)
    ns.db.ownBags = on and true or false
    for _, f in ipairs(BlizzardFrames()) do Adopt(f) end
    if on then
        lastOpen = W.BlizzardBagsOpen()
        if lastOpen then W.Show() end
        local other = OtherBagAddon()
        if other then
            ns.Print(("tienes %s activado y la ventana de bolsas de Thesito a la vez: desactiva %s en AddOns para que no se pisen."):format(other, other))
        end
    else
        W.Hide()
    end
    ns.RequestRefresh()
end

-- /thesito mochila: abre o cierra la nuestra, sin tocar las del juego.
function W.Toggle()
    if not W.Enabled() then
        ns.Print("la ventana de bolsas de Thesito está apagada: abre las bolsas con la tecla B.")
        return
    end
    if frame and frame:IsShown() then W.Hide() else W.Show() end
end

ns.On("PLAYER_LOGIN", function()
    -- Visible para el juego, pero tan pequeño y transparente que no se ve ni
    -- se puede pulsar.
    tinyParent = CreateFrame("Frame", nil, UIParent)
    tinyParent:SetSize(1, 1)
    tinyParent:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", 0, 0)
    tinyParent:SetScale(0.001)
    tinyParent:SetAlpha(0)
    for _, f in ipairs(BlizzardFrames()) do
        originalParent[f] = f:GetParent()
        Adopt(f) -- ahora, con todo cerrado, para no provocar avisos al abrir
        f:HookScript("OnShow", function(self)
            Adopt(self) -- la del banco vuelve a su sitio; las de tus bolsas, al marco diminuto
            SyncSoon()
        end)
        f:HookScript("OnHide", SyncSoon)
    end
    lastOpen = W.BlizzardBagsOpen()
    -- Solo miramos cuándo usa el juego sus funciones de bolsas (tecla B,
    -- iconos de la barra de bolsas, vendedor...); nunca las llamamos.
    local function Watch(fn, handler)
        if type(_G[fn]) == "function" then hooksecurefunc(fn, handler) end
    end
    for _, fn in ipairs({ "ToggleAllBags", "ToggleBackpack", "ToggleBag" }) do Watch(fn, OnToggle) end
    Watch("OpenAllBags", OnOpenAll)
    Watch("CloseAllBags", OnCloseAll)
    for _, fn in ipairs({ "OpenBackpack", "CloseBackpack", "OpenBag", "CloseBag" }) do Watch(fn, SyncSoon) end
    if ns.db.ownBags == nil then
        local other = OtherBagAddon()
        if other then
            ns.Print(("uso tu %s para las bolsas. Si lo desactivas, se activa sola la ventana de bolsas de Thesito, con secciones."):format(other))
        end
    end
end)

local function Prepare()
    if not W.Enabled() or InCombatLockdown() then return end
    Create()
    PrecreateButtons()
end
ns.On("PLAYER_ENTERING_WORLD", Prepare)
ns.On("BAG_CONTAINER_UPDATE", Prepare) -- cambias una bolsa por otra

ns.On("PLAYER_REGEN_ENABLED", function()
    if afterCombat then
        afterCombat = false
        Prepare()
        W.RequestLayout()
    end
end)

for _, event in ipairs({
    "BAG_UPDATE_DELAYED", "ITEM_LOCK_CHANGED", "BAG_UPDATE_COOLDOWN", "PLAYER_MONEY",
    "QUEST_ACCEPTED", "QUEST_REMOVED", "QUEST_TURNED_IN", "SKILL_LINES_CHANGED",
    "GET_ITEM_INFO_RECEIVED",
}) do
    ns.On(event, function() W.RequestLayout() end)
end
