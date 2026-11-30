-- Thesito Addon: núcleo (eventos, guardado, comandos, botón del minimapa).

local ADDON, ns = ...

local PREFIX = "|cff9482c9Thesito Addon|r: "

function ns.Print(msg)
    print(PREFIX .. msg)
end

-- Llama a una función del juego sin romper nada si no existe o falla.
-- Devuelve todos sus resultados (o nada si falla).
local function results(ok, ...)
    if ok then return ... end
end

function ns.call(fn, ...)
    if type(fn) ~= "function" then return nil end
    return results(pcall(fn, ...))
end

function ns.SpellName(id)
    if not id then return nil end
    if C_Spell and C_Spell.GetSpellName then return (ns.call(C_Spell.GetSpellName, id)) end
    return (ns.call(GetSpellInfo, id))
end

function ns.SpellIcon(id)
    if not id then return nil end
    if C_Spell and C_Spell.GetSpellTexture then return (ns.call(C_Spell.GetSpellTexture, id)) end
    return (ns.call(GetSpellTexture, id))
end

-- Opciones: lo que se puede apagar en la pestaña Opciones (todo encendido
-- mientras no se diga lo contrario).
function ns.IsOn(key)
    return not (ns.db and ns.db.off and ns.db.off[key])
end

function ns.SetOn(key, on)
    if not ns.db then return end
    ns.db.off = ns.db.off or {}
    ns.db.off[key] = (not on) or nil
end

-- Dinero con los iconos de oro, plata y cobre.
local COIN = "|TInterface\\MoneyFrame\\UI-%sIcon:12:12:2:0|t"
function ns.Money(copper)
    copper = math.floor(tonumber(copper) or 0)
    local fn = (C_CurrencyInfo and C_CurrencyInfo.GetCoinTextureString) or GetCoinTextureString
    if fn then
        local ok, text = pcall(fn, copper)
        if ok and type(text) == "string" and text ~= "" then return text end
    end
    local gold, silver, bronze = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
    local parts = {}
    if gold > 0 then parts[#parts + 1] = gold .. COIN:format("Gold") end
    if silver > 0 or gold > 0 then parts[#parts + 1] = silver .. COIN:format("Silver") end
    parts[#parts + 1] = bronze .. COIN:format("Copper")
    return table.concat(parts, " ")
end

---------------------------------------------------------------------------
-- Eventos
---------------------------------------------------------------------------

local events = CreateFrame("Frame")
local handlers = {}

-- Registra una función para un evento. Si el evento no existe en este
-- cliente, se ignora en silencio.
function ns.On(event, fn)
    if not handlers[event] then
        if not pcall(events.RegisterEvent, events, event) then return false end
        handlers[event] = {}
    end
    table.insert(handlers[event], fn)
    return true
end

events:SetScript("OnEvent", function(_, event, ...)
    for _, fn in ipairs(handlers[event] or {}) do
        if securecallfunction then
            securecallfunction(fn, ...)
        else
            fn(...)
        end
    end
end)

-- Refresco agrupado: muchos eventos seguidos = un solo repintado.
local refreshPending = false
function ns.RequestRefresh()
    if refreshPending then return end
    refreshPending = true
    C_Timer.After(0.15, function()
        refreshPending = false
        if ns.UI then ns.UI.Refresh() end
        if ns.Talents then ns.Talents.UpdateGlow() end
    end)
end

ns.On("ADDON_LOADED", function(name)
    if name ~= ADDON then return end
    ThesitoAddonDB = ThesitoAddonDB or {}
    ns.db = ThesitoAddonDB
    ns.db.trainer = ns.db.trainer or {}
    if ns.db.minimapAngle == nil then ns.db.minimapAngle = 200 end
end)

-- Tu clase: ns.class es el nombre en inglés (PRIEST, WARRIOR, PALADIN...),
-- ns.className el que ves en el juego.
ns.On("PLAYER_LOGIN", function()
    local className, class = UnitClass("player")
    ns.class, ns.className = class, className
    ns.ready = true
    ns.CreateMinimapButton()
    local extra = ""
    if not (ns.Routes[class] and ns.ClassAdvice[class]) then
        extra = (" (para %s aún no tengo ruta de talentos ni consejos de instructor; lo demás funciona)"):format(className or "tu clase")
    end
    ns.Print("listo. Botón del minimapa o /thesito para abrir la ventana." .. extra)
end)

for _, event in ipairs({
    "PLAYER_ENTERING_WORLD", "SPELLS_CHANGED", "LEARNED_SPELL_IN_TAB",
    "TRAIT_NODE_CHANGED", "TRAIT_CONFIG_UPDATED", "TRAIT_TREE_CURRENCY_INFO_UPDATED",
    "PLAYER_TALENT_UPDATE",
}) do
    ns.On(event, function()
        if ns.ready then ns.RequestRefresh() end
    end)
end

-- Al subir de nivel: qué talento poner y qué hay nuevo en el instructor.
ns.On("PLAYER_LEVEL_UP", function(level)
    if not (ns.ready and ns.IsOn("levelUp")) then return end
    C_Timer.After(2, function()
        ns.Print(("|cffffd200¡Nivel %d!|r"):format(level))
        if ns.IsOn("tab:talentos") then
            local talent = ns.Talents.NextLine()
            if talent then ns.Print("Talento: " .. talent) end
        end
        if ns.IsOn("tab:entrenador") then ns.Print(ns.Trainer.LevelUpLine(level)) end
        ns.RequestRefresh()
    end)
end)

---------------------------------------------------------------------------
-- Comandos y atajo de teclado
---------------------------------------------------------------------------

SLASH_THESITOADDON1 = "/thesito"
SLASH_THESITOADDON2 = "/thesitoaddon"
SlashCmdList.THESITOADDON = function(msg)
    msg = strtrim(msg or ""):lower()
    if msg == "debug" then
        ns.Debug()
    elseif msg == "centrar" then
        ns.UI.ResetPosition()
    elseif msg == "talentos" then
        ns.UI.Open("talentos")
    elseif msg == "instructor" or msg == "entrenador" then
        ns.UI.Open("entrenador")
    elseif msg == "bolsas" then
        ns.UI.Open("bolsas")
    elseif msg == "misiones" then
        ns.UI.Open("misiones")
    elseif msg == "importante" then
        ns.UI.Open("importante")
    elseif msg == "creditos" or msg == "créditos" then
        ns.UI.Open("creditos")
    elseif msg == "opciones" or msg == "config" then
        ns.UI.Open("opciones")
    elseif msg == "quien" or msg == "quién" then
        if ns.IsOn("comm") then
            ns.Print(("tienes la versión %s. También lo tienen (de tu hermandad, grupo o amigos): %s."):format(ns.Version(), ns.PeersText()))
        else
            ns.Print("tienes apagado «Ver quién más usa Thesito»; actívalo en Opciones.")
        end
    elseif msg == "rumbo" or msg == "quitar" then
        ns.Nav.Clear()
    elseif msg == "mapa" then
        ns.Print("ruta en el mapa: " .. ns.Nav.MapReport())
    elseif msg == "pesca" or msg == "pescar" then
        ns.UI.Open("pesca")
    elseif msg == "aqui" or msg == "aquí" then
        ns.Nearby.ZoneCheck(true)
    elseif msg == "centrar aviso" then
        ns.db.toastPos = nil
        ns.Nearby.Hide()
        ns.Print("el aviso de misiones volverá a salir arriba, en el centro.")
    elseif msg == "ordenar" then
        ns.Bags.Sort()
    elseif msg == "liberar" then
        ns.Bags.FreeSlot()
    elseif msg == "mochila" then
        ns.BagWindow.Toggle()
    elseif msg == "centrar bolsas" then
        ns.BagWindow.ResetPosition()
    else
        ns.UI.Toggle()
    end
end

BINDING_HEADER_THESITOADDON = "Thesito Addon"
BINDING_NAME_THESITOADDON_TOGGLE = "Abrir o cerrar la ventana"
function ThesitoAddon_Toggle()
    if ns.UI then ns.UI.Toggle() end
end

-- /thesito debug: datos para revisar si algo no cuadra. Se escriben en el
-- chat y se guardan también en ns.db.lastDebug (en el archivo de datos de
-- Thesito, que el juego escribe al hacer /reload o al salir), con más detalle.
function ns.Debug()
    local saved = {}
    local function Out(msg)
        ns.Print(msg)
        saved[#saved + 1] = msg
    end
    local state = ns.Talents.Read()
    if state then
        local nodes = 0
        for _ in pairs(state.nodes) do nodes = nodes + 1 end
        Out(("talentos: config %s, árbol %s, %d nodos, %d gastados, %d sin gastar."):format(
            tostring(state.config), tostring(state.tree), nodes, state.spentTotal, state.unspent))
        local s = ns.Talents.Status(state)
        Out(("ruta: %d pasos, %d no encontrados en tu árbol, %d talentos fuera de la ruta."):format(
            #s.steps, s.missing, #s.offPlan))
    else
        Out("talentos: no he podido leer el árbol todavía.")
    end
    local completed = C_QuestLog.GetAllCompletedQuestIDs and ns.call(C_QuestLog.GetAllCompletedQuestIDs)
    Out(("misiones: el juego dice que has completado %s."):format(completed and #completed or "?"))
    if ns.Bags and ns.Bags.ProfessionReport then
        Out("profesiones: " .. ns.Bags.ProfessionReport())
        local users = ns.Bags.ReagentUsers(11083) -- Polvo de alma
        local list = {}
        for skill in pairs(users or {}) do list[#list + 1] = tostring(skill) end
        Out(("materiales: %s. Polvo de alma lo usa: %s."):format(ns.Bags.reagentStatus,
            #list > 0 and table.concat(list, ", ") or "nadie"))
    end
    local count = 0
    for _ in pairs(ns.db.trainer) do count = count + 1 end
    Out(("instructor: %d hechizos guardados."):format(count))
    if ns.db.trainerRaw then Out("primer hechizo leído (crudo): " .. ns.db.trainerRaw) end
    if ns.Nav and ns.Nav.MapReport then Out("ruta en el mapa: " .. ns.Nav.MapReport()) end
    if ns.Fishing and ns.Fishing.DebugLine then
        local ok, line = pcall(ns.Fishing.DebugLine)
        Out("pesca: " .. (ok and line or ("error " .. tostring(line))))
    end
    if ns.Nearby and ns.Nearby.DebugLine then
        local ok, line = pcall(ns.Nearby.DebugLine)
        Out("misiones aquí: " .. (ok and line or ("error " .. tostring(line))))
    end
    local adviceLines
    if ns.Advice and ns.Advice.DebugLines then
        local ok, lines, summary = pcall(ns.Advice.DebugLines)
        if ok then
            Out("consejo de misiones: " .. summary)
            adviceLines = lines
        else
            Out("consejo de misiones: error " .. tostring(lines))
        end
    end
    -- Detalle que no se escribe en el chat (no cabría): solo se guarda.
    for _, line in ipairs(adviceLines or {}) do saved[#saved + 1] = line end
    if ns.Bags and ns.Bags.DebugLines then
        for _, line in ipairs(ns.Bags.DebugLines()) do saved[#saved + 1] = line end
    end
    ns.db.lastDebug = { when = date and date("%Y-%m-%d %H:%M:%S") or "?", lines = saved }
    ns.Print("|cff9d9d9d(guardado con más detalle; haz /reload para que se escriba en el archivo)|r")
end

---------------------------------------------------------------------------
-- Otros jugadores con Thesito
-- Los addons pueden mandarse mensajes invisibles. Thesito dice a tu
-- hermandad y a tu grupo qué versión tiene (solo eso: el juego añade el
-- nombre del personaje) y apunta quién más lo usa, sin guardarlo. Si alguien
-- tiene una versión más nueva, te avisa una vez. Se apaga en Opciones.
---------------------------------------------------------------------------

local COMM_PREFIX = "Thesito"
local DOWNLOAD_URL = "https://github.com/JulianSa/ThesitoAddon/releases/latest"
ns.peers = {} -- [nombre] = { version, via } (solo esta sesión)
local myVersion
local warnedNewer = false
local lastHello = {}

function ns.Version()
    if not myVersion then
        local get = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
        myVersion = (get and ns.call(get, ADDON, "Version")) or "0"
    end
    return myVersion
end

-- ¿Es la versión a más nueva que la b? (compara número a número: 0.9.10 > 0.9.3)
local function Newer(a, b)
    local pa, pb = {}, {}
    for n in tostring(a):gmatch("%d+") do pa[#pa + 1] = tonumber(n) end
    for n in tostring(b):gmatch("%d+") do pb[#pb + 1] = tonumber(n) end
    for i = 1, math.max(#pa, #pb) do
        local x, y = pa[i] or 0, pb[i] or 0
        if x ~= y then return x > y end
    end
    return false
end

local function Send(kind, channel, target)
    if not (ns.IsOn("comm") and C_ChatInfo and C_ChatInfo.SendAddonMessage) then return end
    ns.call(C_ChatInfo.SendAddonMessage, COMM_PREFIX, kind .. ":" .. ns.Version(), channel, target)
end

-- Saluda a la hermandad o al grupo (como mucho una vez por minuto a cada uno).
local function Hello(channel)
    if not channel then return end
    local now = GetTime()
    if lastHello[channel] and now - lastHello[channel] < 60 then return end
    lastHello[channel] = now
    Send("HELLO", channel)
end

local function GroupChannel()
    if IsInGroup and LE_PARTY_CATEGORY_INSTANCE and IsInGroup(LE_PARTY_CATEGORY_INSTANCE) then return "INSTANCE_CHAT" end
    if IsInRaid and IsInRaid() then return "RAID" end
    if IsInGroup and IsInGroup() then return "PARTY" end
end

ns.On("PLAYER_LOGIN", function()
    if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then
        ns.call(C_ChatInfo.RegisterAddonMessagePrefix, COMM_PREFIX)
    end
end)

-- Amigos conectados: los del juego, por susurro invisible entre addons; los
-- de Battle.net que juegan a esta misma versión del juego, por el canal de
-- Battle.net. Solo a conectados (a uno desconectado el juego daría un aviso
-- de "jugador no encontrado"). Como mucho una vez cada 5 minutos a cada uno.
local lastFriendHello = {}
local function DueFriend(key)
    local now = GetTime()
    if lastFriendHello[key] and now - lastFriendHello[key] < 300 then return false end
    lastFriendHello[key] = now
    return true
end

local function BNSend(kind, gameAccountID)
    if not (ns.IsOn("comm") and BNSendGameData and gameAccountID) then return end
    ns.call(BNSendGameData, gameAccountID, COMM_PREFIX, kind .. ":" .. ns.Version())
end

local function HelloFriends()
    if not ns.IsOn("comm") then return end
    if C_FriendList and C_FriendList.GetNumFriends then
        for i = 1, (ns.call(C_FriendList.GetNumFriends) or 0) do
            local f = ns.call(C_FriendList.GetFriendInfoByIndex, i)
            if type(f) == "table" and f.connected and f.name and DueFriend(f.name) then
                Send("HELLO", "WHISPER", f.name)
            end
        end
    end
    if C_BattleNet and C_BattleNet.GetFriendAccountInfo and BNGetNumFriends then
        for i = 1, (ns.call(BNGetNumFriends) or 0) do
            local account = ns.call(C_BattleNet.GetFriendAccountInfo, i)
            local game = type(account) == "table" and account.gameAccountInfo
            if type(game) == "table" and game.isOnline and game.gameAccountID
                and (not BNET_CLIENT_WOW or game.clientProgram == BNET_CLIENT_WOW)
                and (not game.wowProjectID or game.wowProjectID == WOW_PROJECT_ID)
                and DueFriend("bn:" .. game.gameAccountID) then
                BNSend("HELLO", game.gameAccountID)
            end
        end
    end
end

-- Los avisos de amigos llegan a rachas: se espera un poco y se saluda una vez.
local friendsPending = false
local function HelloFriendsSoon()
    if friendsPending then return end
    friendsPending = true
    C_Timer.After(5, function()
        friendsPending = false
        HelloFriends()
    end)
end

local greeted = false
ns.On("PLAYER_ENTERING_WORLD", function()
    if greeted then return end
    greeted = true
    C_Timer.After(15, function()
        if IsInGuild and IsInGuild() then Hello("GUILD") end
        Hello(GroupChannel())
        HelloFriends()
    end)
end)

ns.On("GROUP_ROSTER_UPDATE", function()
    C_Timer.After(3, function() Hello(GroupChannel()) end)
end)

-- Un amigo se conecta: se le saluda.
for _, event in ipairs({ "FRIENDLIST_UPDATE", "BN_FRIEND_ACCOUNT_ONLINE", "BN_FRIEND_INFO_CHANGED" }) do
    ns.On(event, function()
        if greeted then HelloFriendsSoon() end
    end)
end

-- Lo que llega de otro Thesito: apuntarlo, contestar si nos saluda y avisar
-- si su versión es más nueva.
local function Received(message, name, via, Reply)
    if issecretvalue and (issecretvalue(message) or issecretvalue(name)) then return end
    local kind, version = tostring(message):match("^(%u+):(.+)$")
    if not kind or type(name) ~= "string" or name == "" or name == UnitName("player") then return end
    ns.peers[name] = { version = version, via = via }
    if kind == "HELLO" then Reply("HI") end
    if not warnedNewer and Newer(version, ns.Version()) then
        warnedNewer = true
        ns.Print(("hay una versión nueva de Thesito (%s; la tiene %s). Descárgala de %s"):format(version, name, DOWNLOAD_URL))
    end
    ns.RequestRefresh() -- por si tienes abiertas las Opciones
end

ns.On("CHAT_MSG_ADDON", function(prefix, message, channel, sender)
    if prefix ~= COMM_PREFIX or not ns.IsOn("comm") then return end
    if issecretvalue and issecretvalue(sender) then return end
    if type(sender) ~= "string" then return end
    local name = Ambiguate and Ambiguate(sender, "short") or sender
    Received(message, name, channel, function(kind) Send(kind, "WHISPER", sender) end)
end)

ns.On("BN_CHAT_MSG_ADDON", function(prefix, message, _, senderID)
    if prefix ~= COMM_PREFIX or not ns.IsOn("comm") then return end
    if issecretvalue and issecretvalue(senderID) then return end
    local game = C_BattleNet and ns.call(C_BattleNet.GetGameAccountInfoByID, senderID)
    local name = type(game) == "table" and game.characterName
    Received(message, name, "AMIGO", function(kind) BNSend(kind, senderID) end)
end)

-- Para la lista de Opciones: { { name, version, newer, where } ... } por nombre.
-- "where" es "grupo", "hermandad" o "amigo".
function ns.PeerList()
    local list = {}
    for name, p in pairs(ns.peers) do
        local where
        if ns.call(UnitInRaid, name) or ns.call(UnitInParty, name) then
            where = "grupo"
        elseif p.via == "GUILD" or (C_GuildInfo and ns.call(C_GuildInfo.MemberExistsByName, name)) then
            where = "hermandad"
        elseif p.via == "AMIGO" or (C_FriendList and ns.call(C_FriendList.GetFriendInfo, name)) then
            where = "amigo"
        end
        list[#list + 1] = { name = name, version = p.version, newer = Newer(p.version, ns.Version()), where = where }
    end
    table.sort(list, function(a, b) return a.name < b.name end)
    return list
end

-- "Nombre (0.9.3), Otro (0.9.1)" o "nadie todavía".
function ns.PeersText()
    local list = {}
    for name, p in pairs(ns.peers) do list[#list + 1] = ("%s (%s)"):format(name, tostring(p.version)) end
    table.sort(list)
    return #list > 0 and table.concat(list, ", ") or "nadie todavía"
end

---------------------------------------------------------------------------
-- Botón del minimapa (arrástralo para moverlo alrededor del mapa)
---------------------------------------------------------------------------

local function PlaceMinimapButton(button)
    local angle = math.rad(ns.db.minimapAngle or 200)
    local radius = (Minimap:GetWidth() / 2) + 6
    button:ClearAllPoints()
    button:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * radius, math.sin(angle) * radius)
end

function ns.CreateMinimapButton()
    if ns.minimapButton or not Minimap then return end
    local b = CreateFrame("Button", "ThesitoAddonMinimapButton", Minimap)
    b:SetSize(31, 31)
    b:SetFrameStrata("MEDIUM")
    b:SetFrameLevel(8)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:RegisterForDrag("LeftButton")
    b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

    local bg = b:CreateTexture(nil, "BACKGROUND")
    bg:SetSize(20, 20)
    bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    bg:SetPoint("TOPLEFT", 7, -5)

    local icon = b:CreateTexture(nil, "ARTWORK")
    icon:SetSize(18, 18)
    icon:SetTexture("Interface\\Icons\\ClassIcon_" .. (ns.class or "Priest"):sub(1, 1) .. (ns.class or "Priest"):sub(2):lower())
    icon:SetPoint("TOPLEFT", 7, -6)

    local border = b:CreateTexture(nil, "OVERLAY")
    border:SetSize(53, 53)
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    border:SetPoint("TOPLEFT")

    b:SetScript("OnClick", function(_, mouse)
        if mouse == "RightButton" then
            ns.UI.Open("entrenador")
        else
            ns.UI.Toggle()
        end
    end)
    b:SetScript("OnDragStart", function(self)
        self:SetScript("OnUpdate", function()
            local mx, my = Minimap:GetCenter()
            local px, py = GetCursorPosition()
            local scale = Minimap:GetEffectiveScale()
            ns.db.minimapAngle = math.deg(math.atan2(py / scale - my, px / scale - mx))
            PlaceMinimapButton(self)
        end)
    end)
    b:SetScript("OnDragStop", function(self)
        self:SetScript("OnUpdate", nil)
    end)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText("Thesito Addon")
        GameTooltip:AddLine("Clic: abrir o cerrar", 1, 1, 1)
        GameTooltip:AddLine("Clic derecho: instructor", 1, 1, 1)
        GameTooltip:AddLine("Arrastra para moverlo", 0.6, 0.6, 0.6)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", GameTooltip_Hide)

    PlaceMinimapButton(b)
    if ns.db.hideMinimap then b:Hide() end
    ns.minimapButton = b
end
