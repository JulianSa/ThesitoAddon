-- Thesito Addon: ¿merece la pena una misión?
-- Mira lo que te da (experiencia para tu nivel, objetos que te sirven,
-- premios especiales, si es de tu clase) y lo que viene después en su cadena.
--  · Pestaña Misiones: cuáles mantener y cuáles abandonar, y por qué.
--  · Al ver una misión nueva: si merece la pena cogerla y, si tu registro
--    está casi lleno, cuáles puedes abandonar.
--  · Abandonar: siempre pregunta antes; después borra de tus bolsas los
--    objetos que solo son de esa misión y comprueba que no queda ninguno.
-- Datos: QuestieDB (experiencia base, recompensas, objetos y cadenas) y el
-- juego (tu nivel, tu registro y tus bolsas).

local _, ns = ...
local A = {}
ns.Advice = A

local call = ns.call

local XP_GOOD = 2.5        -- % de lo que pide tu nivel: da buena experiencia
local XP_SOME = 1.5        -- por debajo de esto, una verde ya da poca
local CHAIN_DEPTH = 12     -- misiones siguientes que se miran en una cadena
local CHAIN_LIMIT = 60     -- y como mucho tantas en total
local CACHE_SECONDS = 20   -- cada cuánto se vuelve a mirar una misión
local FULL_MARGIN = 2      -- registro casi lleno: 2 huecos o menos

---------------------------------------------------------------------------
-- Experiencia
---------------------------------------------------------------------------

-- Experiencia base de cada misión, de QuestieDB: { [misión] = { nivel, exp } }.
local function XPTable()
    local support = _G.LibQuestieDB and _G.LibQuestieDB.Support
    local data = support and call(support.Get, "QuestXP")
    return type(data) == "table" and type(data.db) == "table" and data.db or nil
end

-- Lo que da a tu nivel: completa hasta 5 niveles por debajo de ti; después,
-- un 20 % menos por cada nivel, hasta quedarse en el 10 %.
local function Scaled(base, questLevel, me)
    local m = math.min(math.max(2 * (questLevel - me) + 20, 1), 10)
    return math.floor(base * m / 10)
end

-- Experiencia que te da ahora (o nil si no se sabe).
function A.XP(q, inLog)
    local t = XPTable()
    local e = t and t[q]
    if type(e) == "table" and type(e[1]) == "number" and e[1] > 0 and type(e[2]) == "number" and e[2] > 0 then
        return Scaled(e[2], e[1], UnitLevel("player") or 1)
    end
    if inLog and GetQuestLogRewardXP then
        local xp = call(GetQuestLogRewardXP, q)
        if type(xp) == "number" and xp > 0 then return xp end
    end
end

local function Percent(xp)
    local need = UnitXPMax and UnitXPMax("player") or 0
    if not (xp and need and need > 0) then return nil end
    return xp / need * 100
end

local function Maxed()
    local top = GetMaxPlayerLevel and call(GetMaxPlayerLevel) or 60
    return (UnitLevel("player") or 1) >= top
end

local function Num(n)
    local s = tostring(math.floor(n + 0.5))
    local out = s:reverse():gsub("(%d%d%d)", "%1."):reverse()
    if out:sub(1, 1) == "." then out = out:sub(2) end
    return out
end

local function Pct(p)
    if p >= 10 then return tostring(math.floor(p + 0.5)) end
    return (("%.1f"):format(p):gsub("%.", ","))
end

local function XPText(xp, pct)
    if not xp then return nil end
    if not pct then return Num(xp) .. " de exp." end
    return ("%s de exp., el %s %% de tu nivel"):format(Num(xp), Pct(pct))
end

---------------------------------------------------------------------------
-- Color de la misión para ti (como en el juego)
---------------------------------------------------------------------------

local function GreenRange(me)
    local g = GetQuestGreenRange and call(GetQuestGreenRange)
    if type(g) == "number" and g > 0 then return g end
    if me <= 5 then return 5 end
    if me <= 39 then return 5 + math.floor(me / 10) end
    if me <= 59 then return 1 + math.floor(me / 5) end
    return 9
end

function A.Band(level, me)
    me = me or UnitLevel("player") or 1
    local diff = level - me
    if diff >= 5 then return "rojo" end
    if diff >= 3 then return "naranja" end
    if diff >= -2 then return "amarillo" end
    if -diff <= GreenRange(me) then return "verde" end
    return "gris"
end

---------------------------------------------------------------------------
-- Lo que te aporta
---------------------------------------------------------------------------

local function QuestName(db, q)
    return call(C_QuestLog.GetTitleForQuestID, q) or (db and call(db.Quest.Get, q, "name")) or ("misión " .. q)
end

-- Qué te aporta un objeto de recompensa (o nil). El segundo valor es true si
-- el juego aún no ha cargado el objeto (se espera como mucho LOAD_WAIT
-- segundos: algunos objetos de la base de datos no existen en Forever).
local LOAD_WAIT = 10
local loadAsked = {}
local function ItemWorth(itemID, profs)
    local name = C_Item.GetItemNameByID and call(C_Item.GetItemNameByID, itemID)
    local notable = ns.NotableRewards and ns.NotableRewards[itemID]
    if notable then
        return ("un premio especial: %s (%s)"):format(name or notable[1], notable[2])
    end
    local _, link = call(C_Item.GetItemInfo, itemID)
    if not link then
        local first = loadAsked[itemID]
        if not first then
            loadAsked[itemID] = GetTime()
        elseif GetTime() - first > LOAD_WAIT then
            return nil
        end
        call(C_Item.RequestLoadItemDataByID, itemID)
        return nil, true
    end
    local _, _, _, _, _, classID = call(C_Item.GetItemInfoInstant, itemID)
    if classID == 1 or classID == 11 then -- bolsas y carcajes
        local slots = ns.Bags.SlotsForItemID(itemID)
        local smallest = ns.Bags.SmallestNormalBag and ns.Bags.SmallestNormalBag() or 0
        if smallest == math.huge then smallest = 0 end
        if slots and slots > smallest and ns.Important.UsefulBag(itemID, profs) then
            return ("una bolsa de %d casillas (%s)"):format(slots, link)
        end
        return nil
    end
    local gain, slot = ns.Important.Upgrade(itemID)
    if gain then
        return ("una mejora para tu %s (%s)"):format(ns.Important.SLOT_NAMES[slot] or "equipo", link)
    end
end

-- Solo de tu clase (o de dos): suelen dar hechizos u objetos únicos.
local function ForMyClass(db, q)
    local classes = db and call(db.Quest.Get, q, "requiredClasses")
    if type(classes) ~= "number" or classes <= 0 then return false end
    local _, _, classID = UnitClass("player")
    if not classID or bit.band(classes, 2 ^ (classID - 1)) == 0 then return false end
    local count, n = 0, classes
    while n > 0 do
        count = count + n % 2
        n = math.floor(n / 2)
    end
    return count <= 2
end

-- Lo que te da una misión de más adelante en la cadena (o nil).
local function LaterWorth(f, profs)
    local prize = ns.NotableQuests and ns.NotableQuests[f]
    if prize then return ("un premio especial: %s (%s)"):format(prize[1], prize[2]) end
    for _, itemID in ipairs(ns.Important.RewardsOf(f) or {}) do
        local what = ItemWorth(itemID, profs)
        if what then return what end
    end
    local xp = A.XP(f)
    local pct = Percent(xp)
    if pct and pct >= XP_GOOD and not Maxed() then
        return ("buena experiencia (%s)"):format(XPText(xp, pct))
    end
end

-- Lo primero que vale la pena de lo que viene después: qué, en qué misión y
-- a cuántas misiones de distancia.
local function ChainWorth(q, me, profs)
    local queue, seen, head, visited = { { q, 0 } }, { [q] = true }, 1, 0
    while queue[head] and visited < CHAIN_LIMIT do
        local current, depth = queue[head][1], queue[head][2]
        head = head + 1
        if depth < CHAIN_DEPTH then
            for _, f in ipairs(ns.Important.FollowersOf(current) or {}) do
                if not seen[f] then
                    seen[f] = true
                    visited = visited + 1
                    if ns.Important.CanDo(f, me, profs) then
                        local what = LaterWorth(f, profs)
                        if what then return what, f, depth + 1 end
                        queue[#queue + 1] = { f, depth + 1 }
                    end
                end
            end
        end
    end
end

---------------------------------------------------------------------------
-- El veredicto
-- kind: entregar | mantener | depaso | abandonar | espera (aún mirando) | nose
---------------------------------------------------------------------------

local cache = {}
local waitingItems = false

-- opts: inLog, level, complete; y al ver una misión nueva: offer = true,
-- xp, money, items (sus recompensas).
function A.Judge(q, opts)
    opts = opts or {}
    local db = ns.Quests.DB()
    local me = UnitLevel("player") or 1
    local v = { questID = q, reasons = {}, notes = {} }

    local level = opts.level
    if not (type(level) == "number" and level > 0) then level = db and call(db.Quest.Get, q, "questLevel") end
    if not (type(level) == "number" and level > 0) then
        local t = XPTable()
        local e = t and t[q]
        level = type(e) == "table" and e[1] or nil
    end
    if type(level) == "number" and level > 0 then v.level, v.band = level, A.Band(level, me) end

    if opts.complete then
        v.kind = "entregar"
        v.reasons[1] = "Ya está completada: entrégala, la experiencia y la recompensa son gratis."
        return v
    end

    local key = not opts.offer and q or nil
    local cached = key and cache[key]
    if cached and cached.level == me and GetTime() - cached.when < CACHE_SECONDS then return cached.v end

    local imp = ns.Important
    if imp.Status() == "idle" then imp.Start() end
    -- Sin QuestieDB no se sabe qué da ni a qué lleva: mejor no aconsejar.
    if not db or imp.Status() == "nodb" then
        v.kind = "nose"
        v.reasons[1] = "Sin Questie (QuestieDB) no sé qué te da ni a qué lleva."
        return v
    end
    local ready = imp.Status() == "ready"
    local profs = ns.Bags.Professions and ns.Bags.Professions() or {}
    local maxed = Maxed()

    local xp = opts.xp
    if not (type(xp) == "number" and xp > 0) then xp = A.XP(q, opts.inLog) end
    v.xp, v.pct = xp, Percent(xp)

    local keep, waiting = {}, false
    local prize = ns.NotableQuests and ns.NotableQuests[q]
    if prize then keep[#keep + 1] = ("Te da un premio especial: %s (%s)."):format(prize[1], prize[2]) end
    local seenItem = {}
    for _, itemID in ipairs(opts.items or imp.RewardsOf(q) or {}) do
        if not seenItem[itemID] then
            seenItem[itemID] = true
            local what, loading = ItemWorth(itemID, profs)
            if what then
                keep[#keep + 1] = "Te da " .. what .. "."
            elseif loading then
                waiting = true
            end
        end
    end
    if ForMyClass(db, q) then
        keep[#keep + 1] = "Es una misión de tu clase: suelen dar hechizos u objetos que no salen en otro sitio."
    end
    if v.pct and v.pct >= XP_GOOD and not maxed then
        keep[#keep + 1] = ("Da buena experiencia: %s."):format(XPText(v.xp, v.pct))
    end
    if #keep == 0 then
        if ready then
            local what, f, steps = ChainWorth(q, imp.Me(), profs)
            if what then
                keep[#keep + 1] = ("Su cadena lleva a «%s»%s, que te da %s."):format(QuestName(db, f),
                    steps > 1 and (" (dentro de %d misiones)"):format(steps) or "", what)
            end
        else
            waiting = true
        end
    end

    local xpText = XPText(v.xp, v.pct)
    local nothing = "No te da objetos que te sirvan, no es de tu clase y lo que viene después en su cadena tampoco te aporta."
    if #keep > 0 then
        v.kind, v.reasons = "mantener", keep
    elseif waiting then
        v.kind = "espera"
        v.reasons[1] = "Todavía estoy mirando sus recompensas y su cadena; en unos segundos lo sé."
    elseif maxed then
        v.kind = "depaso"
        v.reasons = { "Ya estás al nivel máximo: solo te daría dinero.", nothing }
    elseif v.band == "gris" then
        v.kind = "abandonar"
        v.reasons = { "Es gris: ya casi no da experiencia" .. (xpText and (" (" .. xpText .. ")") or "") .. ".", nothing }
    elseif v.band == "verde" and v.pct and v.pct < XP_SOME then
        v.kind = "abandonar"
        v.reasons = { ("Es verde y da poca experiencia (%s)."):format(xpText), nothing }
    elseif v.band == "verde" and not v.pct then
        v.kind = "depaso"
        v.reasons = { "Es verde: da algo de experiencia, pero cada vez menos.", nothing }
    elseif v.pct then
        v.kind = "depaso"
        v.reasons = { ("Da algo de experiencia (%s), pero poca para tu nivel."):format(xpText), nothing }
    elseif v.band then
        v.kind = "mantener"
        v.reasons = { "Es de tu nivel: da la experiencia completa." }
    else
        v.kind = "nose"
        v.reasons = { "No sé su nivel ni cuánta experiencia da." }
    end

    -- Notas que no cambian el veredicto.
    local money = opts.money
    if money == nil and opts.inLog and GetQuestLogRewardMoney then money = call(GetQuestLogRewardMoney, q) end
    if type(money) == "number" and money > 0 then v.notes[#v.notes + 1] = "También da " .. ns.Money(money) .. "." end
    local starters = db and call(db.Quest.Get, q, "startedBy")
    v.fromItem = type(starters) == "table" and type(starters[3]) == "table" and #starters[3] > 0 or false

    if v.kind == "espera" then
        waitingItems = true
    elseif key then
        cache[key] = { v = v, when = GetTime(), level = me }
    end
    return v
end

function A.Forget()
    wipe(cache)
end

local LABELS = {
    entregar = { "|cff40ff40", "entrégala", "entrégala" },
    mantener = { "|cff40ff40", "merece la pena", "cógela: merece la pena" },
    depaso = { "|cffffd200", "solo si te pilla de camino", "solo si te pilla de camino" },
    abandonar = { "|cffff5050", "abandónala: no te aporta nada", "no merece la pena" },
    espera = { "|cff9d9d9d", "mirando…", "mirando…" },
    nose = { "|cff9d9d9d", "no lo sé", "no lo sé" },
}

-- El veredicto en color. notTaken: para una misión que aún no tienes.
function A.Label(v, notTaken)
    local l = LABELS[v.kind] or LABELS.nose
    return l[1] .. (notTaken and l[3] or l[2]) .. "|r"
end

-- Para la columna derecha de la lista.
function A.Tag(v)
    if v.kind == "abandonar" then return "|cffff5050abandonar|r" end
    if v.kind == "depaso" then return "|cffffd200de paso|r" end
    return ""
end

-- Para la ayuda al pasar el ratón.
function A.Tip(v)
    local t = { "¿Merece la pena? " .. A.Label(v) }
    for _, r in ipairs(v.reasons) do t[#t + 1] = "• " .. r end
    for _, n in ipairs(v.notes) do t[#t + 1] = "|cff9d9d9d" .. n .. "|r" end
    return table.concat(t, "\n")
end

-- Líneas para el detalle de una misión (nada si ya está completada).
function A.DetailLines(q, level)
    local inLog = ns.Quests.InLog(q)
    if inLog and call(C_QuestLog.IsComplete, q) then return {} end
    local v = A.Judge(q, { inLog = inLog, level = level })
    local lines = { "|cffffd200¿Merece la pena?|r " .. A.Label(v, not inLog) }
    for _, r in ipairs(v.reasons) do lines[#lines + 1] = "• " .. r end
    for _, n in ipairs(v.notes) do lines[#lines + 1] = "|cff9d9d9d" .. n .. "|r" end
    if inLog and v.kind == "abandonar" then
        lines[#lines + 1] = "|cffff9933Pulsa «Abandonar» (abajo a la izquierda): te pregunto antes y borro de tus bolsas sus objetos de misión.|r"
    end
    lines[#lines + 1] = ""
    return lines
end

-- Cuántas misiones caben en el registro.
function A.MaxQuests()
    local max = C_QuestLog.GetMaxNumQuestsCanAccept and call(C_QuestLog.GetMaxNumQuestsCanAccept)
    if type(max) ~= "number" or max <= 0 then max = MAX_QUESTS or 20 end
    return max
end

-- Las de tu registro que puedes abandonar, de la que menos da a la que más.
function A.Candidates()
    local list = {}
    local n = call(C_QuestLog.GetNumQuestLogEntries) or 0
    for i = 1, n do
        local info = call(C_QuestLog.GetInfo, i)
        local q = info and not info.isHeader and not info.isHidden and info.questID
        if q then
            local v = A.Judge(q, { inLog = true, level = info.level, complete = call(C_QuestLog.IsComplete, q) })
            if v.kind == "abandonar" then list[#list + 1] = { questID = q, title = info.title, v = v } end
        end
    end
    table.sort(list, function(a, b) return (a.v.pct or 0) < (b.v.pct or 0) end)
    return list
end

local function ShortWhy(v)
    local parts = { v.band or "?" }
    if v.pct then parts[#parts + 1] = Pct(v.pct) .. " % de tu nivel" end
    return table.concat(parts, ", ")
end

---------------------------------------------------------------------------
-- Objetos de una misión en tus bolsas
---------------------------------------------------------------------------

-- Según QuestieDB: los de sus objetivos (any) y los que da o pide la propia
-- misión, o con los que empieza (provided).
local function QuestItemIDs(db, q)
    local any, provided = {}, {}
    if not db then return any, provided end
    local function Add(id, isProvided)
        if type(id) == "number" and id > 0 then
            any[id] = true
            if isProvided then provided[id] = true end
        end
    end
    local objectives = call(db.Quest.Get, q, "objectives")
    if type(objectives) == "table" and type(objectives[3]) == "table" then
        for _, o in ipairs(objectives[3]) do Add(type(o) == "table" and o[1]) end
    end
    Add(call(db.Quest.Get, q, "sourceItemId"), true)
    local required = call(db.Quest.Get, q, "requiredSourceItems")
    for _, id in ipairs(type(required) == "table" and required or {}) do Add(id, true) end
    local starters = call(db.Quest.Get, q, "startedBy")
    local items = type(starters) == "table" and starters[3]
    for _, id in ipairs(type(items) == "table" and items or {}) do Add(id, true) end
    return any, provided
end

-- Objetos que piden las demás misiones de tu registro.
local function OtherQuestsItems(db, q)
    local keep = {}
    local n = call(C_QuestLog.GetNumQuestLogEntries) or 0
    for i = 1, n do
        local info = call(C_QuestLog.GetInfo, i)
        local p = info and not info.isHeader and info.questID
        if p and p ~= q then
            for id in pairs((QuestItemIDs(db, p))) do keep[id] = true end
        end
    end
    return keep
end

local function RelatedTo(db, itemID, q)
    local related = db and call(db.Item.Get, itemID, "relatedQuests")
    for _, r in ipairs(type(related) == "table" and related or {}) do
        if r == q then return true end
    end
    return false
end

local function EachSlot(fn)
    local last = ns.Bags.LAST_BAG or NUM_BAG_SLOTS or 4
    for bag = 0, last do
        for slot = 1, call(C_Container.GetContainerNumSlots, bag) or 0 do
            local info = call(C_Container.GetContainerItemInfo, bag, slot)
            if info and info.itemID then fn(bag, slot, info) end
        end
    end
end

-- Lo que hay en tus bolsas de la misión q:
--   slots   lo que se borraría (solo sirve para esa misión)
--   ids     sus objetos ([itemID] = true)
--   skipped de sus objetivos pero sirven para otras cosas (lino, carne...)
--   shared  los pide también otra misión de tu registro
function A.QuestItemsInBags(q)
    local db = ns.Quests.DB()
    local ids, provided = QuestItemIDs(db, q)
    local others = OtherQuestsItems(db, q)
    local out = { slots = {}, ids = {}, skipped = {}, shared = {} }
    EachSlot(function(bag, slot, info)
        local id = info.itemID
        local qi = call(C_Container.GetContainerItemQuestInfo, bag, slot)
        local _, _, _, _, _, classID = call(C_Item.GetItemInfoInstant, id)
        local isQuestItem = classID == 12 or (type(qi) == "table" and qi.isQuestItem == true)
        local mine = ids[id] or (type(qi) == "table" and qi.questID == q) or (classID == 12 and RelatedTo(db, id, q))
        if not mine then return end
        local entry = { bag = bag, slot = slot, itemID = id, count = info.stackCount or 1, link = info.hyperlink }
        if others[id] then
            out.shared[#out.shared + 1] = entry
        elseif isQuestItem or provided[id] then
            out.slots[#out.slots + 1] = entry
            out.ids[id] = true
        else
            out.skipped[#out.skipped + 1] = entry
        end
    end)
    return out
end

-- "Colmillo x3, Carta" (juntando montones del mismo objeto).
local function ItemsText(entries)
    local counts, order = {}, {}
    for _, e in ipairs(entries) do
        if not counts[e.itemID] then
            counts[e.itemID] = 0
            order[#order + 1] = e
        end
        counts[e.itemID] = counts[e.itemID] + (e.count or 1)
    end
    local parts = {}
    for _, e in ipairs(order) do
        local n = counts[e.itemID]
        parts[#parts + 1] = (e.link or ("objeto " .. e.itemID)) .. (n > 1 and (" x" .. n) or "")
    end
    return table.concat(parts, ", ")
end

local function SlotsWith(ids)
    local found = {}
    EachSlot(function(bag, slot, info)
        if ids[info.itemID] then
            found[#found + 1] = { bag = bag, slot = slot, itemID = info.itemID, count = info.stackCount or 1,
                link = info.hyperlink, locked = info.isLocked }
        end
    end)
    return found
end

-- Borra de tus bolsas todo lo que tenga esos objetos. Se llama desde un clic
-- (el botón de la ventana de confirmar).
local function DeleteItems(ids, deleted)
    if GetCursorInfo() then ClearCursor() end
    for _, e in ipairs(SlotsWith(ids)) do
        if not e.locked then
            C_Container.PickupContainerItem(e.bag, e.slot)
            local kind, id = GetCursorInfo()
            if kind == "item" and id == e.itemID then
                DeleteCursorItem()
                if GetCursorInfo() then
                    ClearCursor()
                else
                    deleted[#deleted + 1] = e
                end
            elseif kind then
                ClearCursor()
            end
        end
    end
end

---------------------------------------------------------------------------
-- Abandonar
---------------------------------------------------------------------------

-- Abandona q como lo hace el juego: la selecciona, la marca y la abandona.
-- Comprueba que el juego ha marcado esa y no otra.
local function AbandonNow(q)
    if C_QuestLog.SetSelectedQuest and C_QuestLog.SetAbandonQuest and C_QuestLog.AbandonQuest then
        local previous = call(C_QuestLog.GetSelectedQuest)
        C_QuestLog.SetSelectedQuest(q)
        C_QuestLog.SetAbandonQuest()
        local picked = C_QuestLog.GetAbandonQuest and call(C_QuestLog.GetAbandonQuest)
        if picked ~= nil and picked ~= q then
            if previous then call(C_QuestLog.SetSelectedQuest, previous) end
            return false
        end
        C_QuestLog.AbandonQuest()
        if previous and previous ~= q then call(C_QuestLog.SetSelectedQuest, previous) end
        return true
    end
    local index = call(C_QuestLog.GetLogIndexForQuestID, q) or (GetQuestLogIndexByID and call(GetQuestLogIndexByID, q))
    if index and SelectQuestLogEntry and SetAbandonQuest and AbandonQuest then
        SelectQuestLogEntry(index)
        SetAbandonQuest()
        AbandonQuest()
        return true
    end
    return false
end

local Verify

local function DeleteAndCheck(data)
    if InCombatLockdown() then
        ns.Print("en combate no; espera a terminar.")
        return
    end
    DeleteItems(data.ids, data.deleted)
    data.round = data.round + 1
    C_Timer.After(1.5, function() Verify(data) end)
end

-- Comprueba que la misión ya no está y que no queda ninguno de sus objetos.
Verify = function(data)
    if ns.Quests.InLog(data.questID) then
        -- El servidor a veces tarda: se mira otra vez antes de avisar.
        if not data.waited then
            data.waited = true
            C_Timer.After(2, function() Verify(data) end)
            return
        end
        ns.Print(("«%s» sigue en tu registro: el juego no la ha abandonado."):format(data.title))
        return
    end
    local left = SlotsWith(data.ids)
    if #left > 0 then
        if data.round >= 3 then
            ns.Print(("no he podido borrar %s. Bórralo a mano: arrástralo fuera de la bolsa."):format(ItemsText(left)))
            return
        end
        StaticPopup_Show("THESITO_DELETE_LEFT",
            ("Aún quedan en tus bolsas objetos de «%s»:\n%s\n\n¿Los borro? No se puede deshacer."):format(data.title, ItemsText(left)),
            nil, data)
        return
    end
    if #data.deleted > 0 then
        ns.Print(("«%s» abandonada. Borrado de tus bolsas: %s. Comprobado: no queda ninguno."):format(data.title, ItemsText(data.deleted)))
    else
        ns.Print(("«%s» abandonada. No tenías objetos de esa misión en las bolsas."):format(data.title))
    end
    A.Forget()
    ns.RequestRefresh()
end

local function DoAbandon(data)
    if InCombatLockdown() then
        ns.Print("en combate no; espera a terminar.")
        return
    end
    if not ns.Quests.InLog(data.questID) then
        ns.Print(("«%s» ya no está en tu registro."):format(data.title))
        return
    end
    if not AbandonNow(data.questID) then
        ns.Print(("no he podido abandonar «%s»; no he borrado nada."):format(data.title))
        return
    end
    DeleteAndCheck(data)
end

StaticPopupDialogs.THESITO_ABANDON = {
    text = "%s",
    button1 = "Abandonar",
    button2 = CANCEL or "Cancelar",
    OnAccept = function(_, data) if data then DoAbandon(data) end end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    showAlert = true,
    preferredIndex = 3,
}

StaticPopupDialogs.THESITO_DELETE_LEFT = {
    text = "%s",
    button1 = "Borrar",
    button2 = NO or "No",
    OnAccept = function(_, data) if data then DeleteAndCheck(data) end end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    showAlert = true,
    preferredIndex = 3,
}

-- Pregunta antes de abandonar q, diciendo qué objetos se borrarán.
function A.AskAbandon(q)
    if InCombatLockdown() then
        ns.Print("en combate no; espera a terminar.")
        return
    end
    if not ns.Quests.InLog(q) then
        ns.Print("esa misión ya no está en tu registro.")
        return
    end
    if C_QuestLog.CanAbandonQuest and call(C_QuestLog.CanAbandonQuest, q) == false then
        ns.Print("el juego no deja abandonar esa misión.")
        return
    end
    local db = ns.Quests.DB()
    local title = QuestName(db, q)
    local index = call(C_QuestLog.GetLogIndexForQuestID, q)
    local info = index and call(C_QuestLog.GetInfo, index)
    local v = A.Judge(q, { inLog = true, level = info and info.level, complete = call(C_QuestLog.IsComplete, q) })
    local found = A.QuestItemsInBags(q)

    local t = { ("¿Abandonar «%s»?"):format(title), "", "Thesito: " .. A.Label(v) }
    if v.kind == "mantener" or v.kind == "entregar" then
        t[#t + 1] = "|cffff9933Ojo: creo que te conviene mantenerla.|r"
    end
    t[#t + 1] = ""
    if #found.slots > 0 then
        t[#t + 1] = "Borraré de tus bolsas sus objetos de misión: " .. ItemsText(found.slots) .. "."
    else
        t[#t + 1] = "No tienes objetos de esta misión en las bolsas."
    end
    if #found.skipped > 0 then
        t[#t + 1] = "No borro " .. ItemsText(found.skipped) .. ": sirven para otras cosas."
    end
    if #found.shared > 0 then
        t[#t + 1] = "No borro " .. ItemsText(found.shared) .. ": los pide otra misión de tu registro."
    end
    if v.fromItem then
        t[#t + 1] = "|cffff9933La empezaste con un objeto: puede que no puedas volver a cogerla.|r"
    end
    t[#t + 1] = ""
    t[#t + 1] = "No se puede deshacer."
    StaticPopup_Show("THESITO_ABANDON", table.concat(t, "\n"), nil,
        { questID = q, title = title, ids = found.ids, deleted = {}, round = 0 })
end

---------------------------------------------------------------------------
-- Al ver una misión nueva
---------------------------------------------------------------------------

local offer

local function OfferFrame()
    if offer then return offer end
    offer = CreateFrame("Frame", "ThesitoQuestAdvice", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    offer:SetWidth(270)
    offer:SetFrameStrata("HIGH")
    offer:SetClampedToScreen(true)
    if offer.SetBackdrop then
        offer:SetBackdrop({
            bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            tile = true, tileSize = 16, edgeSize = 16,
            insets = { left = 4, right = 4, top = 4, bottom = 4 },
        })
        offer:SetBackdropColor(0, 0, 0, 0.88)
        offer:SetBackdropBorderColor(0.58, 0.51, 0.79)
    end
    offer.text = offer:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    offer.text:SetPoint("TOPLEFT", 12, -12)
    offer.text:SetWidth(246)
    offer.text:SetJustifyH("LEFT")
    offer.text:SetJustifyV("TOP")
    offer.text:SetSpacing(2)
    offer.button = CreateFrame("Button", nil, offer, "UIPanelButtonTemplate")
    offer.button:SetSize(140, 20)
    offer.button:SetPoint("BOTTOM", 0, 10)
    offer.button:SetText("Ver mis misiones")
    offer.button:SetScript("OnClick", function() ns.UI.Open("misiones") end)
    offer:Hide()
    return offer
end

function A.HideOffer()
    if offer then offer:Hide() end
end

-- Recompensas de la misión que estás viendo (las que se eligen y las fijas).
local function OfferItems()
    local items = {}
    local function Add(kind, n)
        for i = 1, n or 0 do
            local link = call(GetQuestItemLink, kind, i)
            local id = link and tonumber(link:match("item:(%d+)"))
            if id then items[#items + 1] = id end
        end
    end
    Add("choice", call(GetNumQuestChoices))
    Add("reward", call(GetNumQuestRewards))
    return items
end

local function ShowOffer()
    if not ns.IsOn("questAdvice") or not ns.ready then return end
    local q = GetQuestID and call(GetQuestID)
    if not q or q == 0 then return end
    local items = OfferItems()
    -- Si el juego aún no da las recompensas, las de QuestieDB.
    if #items == 0 then items = nil end
    local v = A.Judge(q, { offer = true, xp = call(GetRewardXP), money = call(GetRewardMoney), items = items })

    local t = { "|cff9482c9Thesito|r: ¿merece la pena?", A.Label(v, true) }
    for _, r in ipairs(v.reasons) do t[#t + 1] = "• " .. r end
    for _, n in ipairs(v.notes) do t[#t + 1] = "|cff9d9d9d" .. n .. "|r" end

    local _, count = ns.Quests.List()
    local max = A.MaxQuests()
    local drop = A.Candidates()
    if count >= max - FULL_MARGIN or #drop > 0 then
        t[#t + 1] = ""
        if count >= max then
            t[#t + 1] = ("|cffff5050Tu registro está lleno (%d de %d):|r abandona una para coger esta."):format(count, max)
        elseif count >= max - FULL_MARGIN then
            t[#t + 1] = ("|cffff9933Tu registro está casi lleno: %d de %d.|r"):format(count, max)
        end
        if #drop > 0 then
            t[#t + 1] = "Puedes abandonar estas (no te aportan nada):"
            for i = 1, math.min(#drop, 3) do
                t[#t + 1] = ("  «%s» |cff9d9d9d(%s)|r"):format(drop[i].title or "?", ShortWhy(drop[i].v))
            end
            if #drop > 3 then t[#t + 1] = ("  y %d más."):format(#drop - 3) end
        end
    end

    local f = OfferFrame()
    f.text:SetText(table.concat(t, "\n"))
    f:SetHeight(f.text:GetStringHeight() + 52)
    f:ClearAllPoints()
    if QuestFrame and QuestFrame:IsShown() then
        f:SetPoint("TOPLEFT", QuestFrame, "TOPRIGHT", -30, -16)
    else
        f:SetPoint("TOP", UIParent, "TOP", 0, -120)
    end
    f:Show()
end

ns.On("QUEST_DETAIL", function()
    -- Al siguiente fotograma, cuando ya se ve la ventana de la misión.
    C_Timer.After(0, function() pcall(ShowOffer) end)
end)
ns.On("QUEST_FINISHED", A.HideOffer)
ns.On("QUEST_ACCEPTED", A.HideOffer)

---------------------------------------------------------------------------
-- Cuándo volver a mirar
---------------------------------------------------------------------------

for _, event in ipairs({ "PLAYER_LEVEL_UP", "PLAYER_EQUIPMENT_CHANGED", "QUEST_ACCEPTED", "QUEST_REMOVED", "QUEST_TURNED_IN" }) do
    ns.On(event, function() A.Forget() end)
end

ns.On("GET_ITEM_INFO_RECEIVED", function()
    if waitingItems and ns.UI and ns.UI.IsShowing("misiones") then
        waitingItems = false
        ns.RequestRefresh()
    end
end)

-- Prepara los datos de recompensas y cadenas al poco de entrar, para que el
-- consejo esté listo al abrir Misiones o al ver una misión nueva.
local started = false
ns.On("PLAYER_ENTERING_WORLD", function()
    if started then return end
    started = true
    C_Timer.After(10, function()
        if ns.Important and ns.Quests.DB() then ns.Important.Start() end
    end)
end)

-- Para /thesito debug.
function A.DebugLines()
    local lines, counts = {}, {}
    local n = call(C_QuestLog.GetNumQuestLogEntries) or 0
    for i = 1, n do
        local info = call(C_QuestLog.GetInfo, i)
        local q = info and not info.isHeader and not info.isHidden and info.questID
        if q then
            local v = A.Judge(q, { inLog = true, level = info.level, complete = call(C_QuestLog.IsComplete, q) })
            counts[v.kind] = (counts[v.kind] or 0) + 1
            lines[#lines + 1] = ("consejo [%d] %s: %s; nivel %s (%s); exp %s (%s %%); %s"):format(q, tostring(info.title),
                v.kind, tostring(v.level), tostring(v.band), tostring(v.xp), v.pct and Pct(v.pct) or "?", tostring(v.reasons[1]))
        end
    end
    local status = ns.Important.Status()
    local summary = ("%d entregar, %d mantener, %d de paso, %d abandonar, %d mirando; datos %s; experiencia de Questie: %s."):format(
        counts.entregar or 0, counts.mantener or 0, counts.depaso or 0, counts.abandonar or 0, counts.espera or 0,
        tostring(status), XPTable() and "sí" or "no")
    return lines, summary
end
