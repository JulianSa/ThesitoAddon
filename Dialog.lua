-- Thesito Addon: ventana propia para preguntar antes de hacer algo (borrar,
-- vender, abandonar una misión).
-- No usa las ventanas de aviso del juego (StaticPopup): si un addon abre una,
-- el juego puede dejar marcadas como "tocadas por un addon" cosas que usan
-- también sus propios avisos, y después bloquear acciones suyas (comprar
-- casillas del banco, por ejemplo) diciendo que ha sido culpa del addon.

local _, ns = ...

local dialog

local function Create()
    if dialog then return dialog end
    local f = CreateFrame("Frame", "ThesitoConfirm", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    f:SetWidth(420)
    f:SetFrameStrata("DIALOG")
    f:SetToplevel(true)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:SetPoint("TOP", UIParent, "TOP", 0, -135)
    if f.SetBackdrop then
        f:SetBackdrop({
            bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
            edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
            tile = true, tileSize = 32, edgeSize = 32,
            insets = { left = 11, right = 12, top = 12, bottom = 11 },
        })
    end

    f.icon = f:CreateTexture(nil, "ARTWORK")
    f.icon:SetTexture("Interface\\DialogFrame\\UI-Dialog-Icon-AlertNew")
    f.icon:SetSize(36, 36)
    f.icon:SetPoint("TOPLEFT", 22, -22)

    f.text = f:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    f.text:SetPoint("TOPLEFT", 68, -22)
    f.text:SetWidth(326)
    f.text:SetJustifyH("LEFT")
    f.text:SetJustifyV("TOP")
    f.text:SetSpacing(2)

    f.accept = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    f.accept:SetSize(130, 22)
    f.accept:SetPoint("BOTTOMRIGHT", f, "BOTTOM", -6, 18)
    f.cancel = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    f.cancel:SetSize(130, 22)
    f.cancel:SetPoint("BOTTOMLEFT", f, "BOTTOM", 6, 18)

    -- Aceptar: se cierra y luego hace lo pedido, dentro del mismo clic (así el
    -- juego deja borrar objetos).
    f.accept:SetScript("OnClick", function()
        local fn, data = f.onAccept, f.data
        f.onAccept, f.data = nil, nil
        f:Hide()
        if fn then fn(data) end
    end)
    f.cancel:SetScript("OnClick", function() f:Hide() end)
    f:SetScript("OnHide", function(self) self.onAccept, self.data = nil, nil end)

    tinsert(UISpecialFrames, "ThesitoConfirm") -- Esc la cierra sin hacer nada
    f:Hide()
    dialog = f
    return f
end

-- Pregunta y, si dices que sí, llama a onAccept(data). Si ya había otra
-- pregunta abierta, la sustituye (la anterior no hace nada).
function ns.Confirm(text, acceptLabel, cancelLabel, onAccept, data)
    local f = Create()
    f:Hide()
    f.text:SetText(text or "")
    f.accept:SetText(acceptLabel or YES or "Sí")
    f.cancel:SetText(cancelLabel or NO or "No")
    f:Show()
    f.onAccept, f.data = onAccept, data -- después de Show: al esconder la anterior se borran
    -- El alto según el texto (con la ventana ya visible, el juego lo mide bien).
    local h = math.max(36, f.text:GetStringHeight() or 0)
    f:SetHeight(22 + h + 18 + 22 + 18)
    f:Raise()
    if PlaySound and SOUNDKIT and SOUNDKIT.IG_MAINMENU_OPEN then PlaySound(SOUNDKIT.IG_MAINMENU_OPEN) end
end
