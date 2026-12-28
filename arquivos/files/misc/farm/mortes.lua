-- Registro de morte: guarda os ultimos 30 s (dano por atacante, jogadores na tela, mensagens)
-- e, ao morrer, grava em storage/mortes.json. So observa; nao reage a nada.
-- Painel: lista de mortes a esquerda; a direita o resumo (quem matou), quem causou dano,
-- jogadores envolvidos, linha do tempo e mensagens relevantes. O arquivo antigo
-- storage/mortes.txt nao e alterado: as mortes dele aparecem na lista como "antiga".
setDefaultTab("Macros")   -- no modo Farm o botao fica na aba Macros (depois do Multi-cliente)

local accent = corText or "#F072DC"
local WINDOW = 30000
local MAX_REPORTS = 30
local FILE = configDir .. "/storage/mortes.json"
local LEGACY = configDir .. "/storage/mortes.txt"
local MARK = "===== MORTE "

local RED, GRAY, TEXT, WHITE, GREEN = "#FF6B6B", "#9A9A9A", "#E6E6E6", "#FFFFFF", "#7EE08A"

local hits, messages, players = {}, {}, {}
local lastDeath = -60000

local function prune(list)
    while list[1] and (now - list[1].at > WINDOW or #list > 200) do table.remove(list, 1) end
end

local function seen(name)
    players[name] = players[name] or { said = {}, attacked = 0, shots = 0 }
    return players[name]
end

local function isPlayerName(name)
    if players[name] then return true end
    local ok, creature = pcall(getCreatureByName, name)
    return ok and creature ~= nil and creature:isPlayer()
end

-- repeticao nao empilha: a mesma linha vira uma so, com contador, e vai para o fim
local function keep(list, text, mode)
    local count = 1
    for i = #list, 1, -1 do
        local old = list[i]
        if old.text == text and old.mode == mode then
            if now - old.at <= WINDOW then count = old.count + 1 end
            table.remove(list, i)
            break
        end
    end
    list[#list + 1] = { at = now, text = text, mode = mode, count = count }
end

local function fmt(n)
    n = tonumber(n) or 0
    if n >= 1000000 then return string.format("%.2fM", n / 1000000) end
    if n >= 1000 then return string.format("%.1fk", n / 1000) end
    return tostring(math.floor(n))
end

-- nome do atacante: corta o que vem depois do primeiro ponto (ex.: "Fulano. It is a ...")
local function clean(name)
    return (tostring(name):match("^([^%.]+)") or tostring(name)):gsub("%s+$", "")
end

local function cut(text, size)
    text = tostring(text)
    if #text > size then return text:sub(1, size - 3) .. "..." end
    return text
end

-- mensagens que so poluem (cura, nosso ataque, regeneracao, pocao...): o dano ja aparece em "quem causou dano"
local NOISE = { "you are healed", "due to your attack", "you lose %d+ hitpoint", "you lose %d+ chakra",
    "using one of", "you are regenerated", "you do not have enough", "you are dead", "you gained", "loot of", "you see", "you have" }

local function relevant(text)
    local low = text:lower()
    for _, pattern in ipairs(NOISE) do
        if low:find(pattern) then return false end
    end
    return true
end

-- foto dos ultimos 30 s (usada ao morrer e na linha "AGORA")
local function snapshot()
    prune(hits)
    prune(messages)
    local by, attackers, total = {}, {}, 0
    for _, hit in ipairs(hits) do
        local item = by[hit.name]
        if not item then
            item = { name = hit.name, damage = 0, count = 0, player = hit.player and true or false }
            by[hit.name] = item
            attackers[#attackers + 1] = item
        end
        item.damage, item.count = item.damage + hit.damage, item.count + 1
        total = total + hit.damage
    end
    table.sort(attackers, function(a, b) return a.damage > b.damage end)
    for _, item in ipairs(attackers) do item.pct = total > 0 and math.floor(item.damage * 100 / total + 0.5) or 0 end

    local last = hits[#hits]
    local timeline = {}
    for _, hit in ipairs(hits) do
        local group = timeline[#timeline]
        if group and group.name == hit.name then
            group.damage, group.count, group.sec = group.damage + hit.damage, group.count + 1, math.floor((now - hit.at) / 1000)
        else
            timeline[#timeline + 1] = { name = hit.name, damage = hit.damage, count = 1, player = hit.player and true or false,
                sec = math.floor((now - hit.at) / 1000) }
        end
    end
    while #timeline > 12 do table.remove(timeline, 1) end

    local near = {}
    for name, info in pairs(players) do
        if info.at and now - info.at <= WINDOW then
            local said = {}
            for _, line in ipairs(info.said) do
                if now - line.at <= WINDOW then said[#said + 1] = cut(line.text, 50) .. (line.count > 1 and (" (x" .. line.count .. ")") or "") end
            end
            near[#near + 1] = {
                name = name, distance = info.distance or "?", said = said,
                attacked = info.attacked > 0 and now - info.attacked <= WINDOW,
                attackedAgo = info.attacked > 0 and math.floor((now - info.attacked) / 1000) or nil,
                shots = (info.shots > 0 and now - info.shotAt <= WINDOW) and info.shots or 0,
            }
        end
    end
    table.sort(near, function(a, b) return a.name < b.name end)

    local msgs = {}
    for i = 1, #messages do
        local message = messages[i]
        if relevant(message.text) then
            msgs[#msgs + 1] = { sec = math.floor((now - message.at) / 1000), text = cut(message.text, 80), count = message.count }
        end
    end
    while #msgs > 8 do table.remove(msgs, 1) end

    return {
        date = os.date("%d/%m/%Y"), time = os.date("%H:%M:%S"),
        last = last and { name = last.name, damage = last.damage, player = last.player and true or false } or nil,
        total = total, attackers = attackers, timeline = timeline, near = near, msgs = msgs,
    }
end

-- ---------------------------------------------------------------- arquivos
local function readFile(path)
    if not g_resources.fileExists(path) then return nil end
    return g_resources.readFileContents(path)
end

local stored = {}
do
    local text = readFile(FILE)
    if text then
        local ok, result = pcall(json.decode, text)
        if ok and type(result) == "table" and type(result.entries) == "table" then stored = result.entries end
    end
end

local function saveStored()
    while #stored > MAX_REPORTS do table.remove(stored) end
    local ok, result = pcall(json.encode, { entries = stored }, 2)
    if ok then g_resources.writeFileContents(FILE, result) end
end

-- mortes do arquivo antigo (texto): so leitura
local function legacyEntries()
    local text = readFile(LEGACY)
    local out = {}
    if not text then return out end
    local from = 1
    local starts = {}
    while true do
        local start = text:find(MARK, from, true)
        if not start then break end
        starts[#starts + 1] = start
        from = start + 1
    end
    for index, start in ipairs(starts) do
        local block = text:sub(start, (starts[index + 1] or #text + 1) - 1)
        local day, hour = block:match("(%d+/%d+/%d+) (%d+:%d+:%d+)")
        if day then
            local entry = { date = day, time = hour, legacy = true, attackers = {}, timeline = {}, near = {}, msgs = {}, total = 0 }
            local section
            for line in block:gmatch("[^\r\n]+") do
                local name, damage = line:match("^Ultimo golpe: (.-) %((%d+)%)$")
                if name then
                    entry.last = { name = clean(name), damage = tonumber(damage), player = false }
                elseif line:find("^DANO DE JOGADORES") then section = "p"
                elseif line:find("^DANO DE MOBS") then section = "m"
                elseif line:find("^JOGADORES VISTOS") then section = "v"
                elseif line:find("^MENSAGENS DO JOGO") then section = "g"
                elseif section == "p" or section == "m" then
                    local who, dmg, count = line:match("^%s+(.-): (%d+) de dano em (%d+) golpes")
                    if who then
                        who = clean(who)
                        entry.attackers[#entry.attackers + 1] = { name = who, damage = tonumber(dmg), count = tonumber(count), player = section == "p" }
                        entry.total = entry.total + tonumber(dmg)
                        if section == "p" and entry.last and entry.last.name == who then entry.last.player = true end
                    end
                elseif section == "v" then
                    local who = line:match("^%s+([^,]+),")
                    if who then
                        local said = line:match("falou: (.*)$")
                        entry.near[#entry.near + 1] = { name = who, distance = line:match("a (%S+) sqm") or "?",
                            attacked = line:find("ME ATACOU", 1, true) ~= nil, attackedAgo = tonumber(line:match("%(quadrado%) (%d+) s antes")),
                            shots = tonumber(line:match("projeteis em mim: (%d+)")) or 0, said = said and { cut(said, 60) } or {} }
                    end
                elseif section == "g" then
                    local sec, msg = line:match("^%s+%[%d+%] (%d+) s antes: (.*)$")
                    if msg then
                        local count = tonumber(msg:match(" %(x(%d+)%)$")) or 1
                        msg = msg:gsub(" %(x%d+%)$", "")
                        if relevant(msg) then entry.msgs[#entry.msgs + 1] = { sec = tonumber(sec), text = cut(msg, 80), count = count } end
                    end
                end
            end
            table.sort(entry.attackers, function(a, b) return a.damage > b.damage end)
            for _, item in ipairs(entry.attackers) do item.pct = entry.total > 0 and math.floor(item.damage * 100 / entry.total + 0.5) or 0 end
            while #entry.msgs > 8 do table.remove(entry.msgs, 1) end
            out[#out + 1] = entry
        end
    end
    return out
end

-- ---------------------------------------------------------------- painel
local window = setupUI([[
UIWindow
  size: 700 470
  background-color: #000000B0
  focusable: true
  draggable: true
  anchors.centerIn: parent

  Label
    id: header
    anchors.top: parent.top
    anchors.left: parent.left
    anchors.right: parent.right
    margin-top: 10
    text-align: center
    font: verdana-11px-rounded
    text: ~~ REGISTRO DE MORTE ~~
    color: #FFFFFF

  ScrollablePanel
    id: listScroll
    anchors.top: header.bottom
    anchors.left: parent.left
    anchors.bottom: separator.top
    width: 190
    margin-top: 10
    margin-left: 10
    margin-bottom: 8
    vertical-scrollbar: listBar
    Panel
      id: rows
      anchors.top: parent.top
      anchors.left: parent.left
      anchors.right: parent.right
      layout:
        type: verticalBox
        fit-children: true

  VerticalScrollBar
    id: listBar
    anchors.top: listScroll.top
    anchors.bottom: listScroll.bottom
    anchors.left: listScroll.right
    margin-left: 2
    step: 14
    pixels-scroll: true

  VerticalSeparator
    id: divider
    anchors.top: listScroll.top
    anchors.bottom: listScroll.bottom
    anchors.left: listBar.right
    margin-left: 6

  VerticalScrollBar
    id: detailBar
    anchors.top: listScroll.top
    anchors.bottom: listScroll.bottom
    anchors.right: parent.right
    margin-right: 8
    step: 14
    pixels-scroll: true

  ScrollablePanel
    id: detailScroll
    anchors.top: listScroll.top
    anchors.bottom: listScroll.bottom
    anchors.left: divider.right
    anchors.right: detailBar.left
    margin-left: 8
    margin-right: 2
    vertical-scrollbar: detailBar
    Panel
      id: detail
      anchors.top: parent.top
      anchors.left: parent.left
      anchors.right: parent.right
      layout:
        type: verticalBox
        fit-children: true

  HorizontalSeparator
    id: separator
    anchors.right: parent.right
    anchors.left: parent.left
    anchors.bottom: closeButton.top
    margin-bottom: 6
    margin-left: 8
    margin-right: 8

  Button
    id: clearButton
    text: Limpar registro
    font: verdana-11px-rounded
    anchors.left: parent.left
    anchors.bottom: parent.bottom
    margin-left: 10
    margin-bottom: 10
    size: 120 22

  Button
    id: closeButton
    text: Fechar
    font: verdana-11px-rounded
    anchors.horizontalCenter: parent.horizontalCenter
    anchors.bottom: parent.bottom
    margin-bottom: 10
    size: 100 22
]], g_ui.getRootWidget())
window:hide()
if BotPanelSkin and BotPanelSkin.grip then BotPanelSkin.grip(window, true) end
if BotPanelSkin then BotPanelSkin.register(window, 69) end
window.closeButton.onClick = function() window:hide() end
local rowsPanel = window:recursiveGetChildById("rows")
local detailPanel = window:recursiveGetChildById("detail")

local ROW = [[
UIWidget
  height: 34
  margin-bottom: 3
  background-color: #FFFFFF12
  focusable: true
  Label
    id: top
    phantom: true
    anchors.top: parent.top
    anchors.left: parent.left
    anchors.right: parent.right
    margin-top: 3
    margin-left: 6
    font: verdana-11px-rounded
    text-align: left
  Label
    id: sub
    phantom: true
    anchors.top: top.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    margin-top: 1
    margin-left: 6
    font: verdana-11px-rounded
    text-align: left
]]

local LINE = [[
Label
  height: 15
  font: verdana-11px-rounded
  text-align: left
]]

local HEAD = [[
Label
  height: 22
  font: sans-bold-16px
  text-align: left
]]

local function clear(panel)
    for _, child in ipairs(panel:getChildren()) do child:destroy() end
end

local function line(text, color, top, indent)
    local label = setupUI(LINE, detailPanel)
    label:setText(text)
    label:setColor(color or TEXT)
    if top then label:setMarginTop(top) end
    if indent then label:setMarginLeft(indent) end
    return label
end

local function section(title)
    line(title, accent, 10)
end

local function ago(sec)
    return "-" .. sec .. " s"
end

local function render(entry, live)
    clear(detailPanel)
    local last = entry.last
    local killer = last and last.name or "sem mensagem de dano"
    local headline = setupUI(HEAD, detailPanel)
    if live then
        headline:setText("Situacao atual (ultimos 30 s)")
        headline:setColor(WHITE)
    else
        headline:setText("Morto por " .. cut(killer, 34) .. (last and (last.player and " (jogador)" or " (mob)") or ""))
        headline:setColor(last and last.player and RED or WHITE)
    end

    local top = entry.attackers[1]
    local parts = {}
    if last then parts[#parts + 1] = "Ultimo golpe: " .. fmt(last.damage) end
    if top then parts[#parts + 1] = "Maior dano: " .. cut(top.name, 24) .. " (" .. top.pct .. "%)" end
    parts[#parts + 1] = "Total: " .. fmt(entry.total) .. " em 30 s"
    line(table.concat(parts, "  -  "), GRAY, 2)

    -- jogadores envolvidos: causaram dano, atacaram (quadrado) ou atiraram em mim
    local involved = {}
    for _, item in ipairs(entry.attackers) do
        if item.player then involved[item.name] = true end
    end
    for _, who in ipairs(entry.near) do
        if who.attacked or who.shots > 0 then involved[who.name] = true end
    end
    local names = {}
    for name in pairs(involved) do names[#names + 1] = name end
    table.sort(names)
    if #names > 0 then
        line("JOGADOR ENVOLVIDO: " .. cut(table.concat(names, ", "), 60), RED, 6)
    else
        line("Nenhum jogador envolvido.", GREEN, 6)
    end

    section("QUEM CAUSOU DANO")
    if #entry.attackers == 0 then line("sem registro de dano", GRAY, 2, 6) end
    for index, item in ipairs(entry.attackers) do
        if index > 6 then
            line("+ " .. (#entry.attackers - 6) .. " outros", GRAY, 0, 6)
            break
        end
        line(string.format("%3d%%  %s  %s  (%d golpes)", item.pct, cut(item.name, 26), fmt(item.damage), item.count),
            item.player and RED or TEXT, 0, 6)
    end

    section("JOGADORES")
    local calm = {}
    local any = false
    for _, who in ipairs(entry.near) do
        if who.attacked or who.shots > 0 then
            any = true
            local text = cut(who.name, 24) .. ", a " .. who.distance .. " sqm"
            if who.attacked then text = text .. ", atacou" .. (who.attackedAgo and (" (" .. ago(who.attackedAgo) .. ")") or "") end
            if who.shots > 0 then text = text .. ", projeteis: " .. who.shots end
            line(text, RED, 0, 6)
            if #who.said > 0 then line("falou: " .. cut(table.concat(who.said, " / "), 70), GRAY, 0, 18) end
        else
            calm[#calm + 1] = cut(who.name, 20) .. " (" .. who.distance .. ")"
        end
    end
    if #calm > 0 then
        any = true
        line("Tambem por perto: " .. cut(table.concat(calm, ", "), 70), GRAY, 0, 6)
    end
    if not any then line("nenhum jogador por perto", GRAY, 0, 6) end

    section("LINHA DO TEMPO")
    if entry.legacy then
        line("registro antigo: sem linha do tempo", GRAY, 2, 6)
    elseif #entry.timeline == 0 then
        line("sem dano registrado", GRAY, 2, 6)
    else
        for _, step in ipairs(entry.timeline) do
            line(string.format("%5s   %s  %s%s", ago(step.sec), cut(step.name, 26), fmt(step.damage),
                step.count > 1 and (" (x" .. step.count .. ")") or ""), step.player and RED or TEXT, 0, 6)
        end
        if not live then line("    0 s   MORREU", RED, 0, 6) end
    end

    section("MENSAGENS RELEVANTES")
    if #entry.msgs == 0 then line("nenhuma", GRAY, 2, 6) end
    for _, message in ipairs(entry.msgs) do
        line(ago(message.sec) .. "  " .. message.text .. (message.count > 1 and (" (x" .. message.count .. ")") or ""), TEXT, 0, 6)
    end
end

local selected
local function refreshList()
    clear(rowsPanel)
    local items = { { live = true } }
    for _, entry in ipairs(stored) do items[#items + 1] = { entry = entry } end
    for _, entry in ipairs(legacyEntries()) do items[#items + 1] = { entry = entry } end
    if not selected then selected = items[2] or items[1] end
    local rows = {}
    local function mark()
        for _, row in ipairs(rows) do
            row.widget:setBackgroundColor(row.item == selected and "#FFFFFF38" or "#FFFFFF12")
        end
    end
    for _, item in ipairs(items) do
        local widget = setupUI(ROW, rowsPanel)
        local topLabel, subLabel = widget:recursiveGetChildById("top"), widget:recursiveGetChildById("sub")
        local entry = item.entry
        if item.live then
            topLabel:setText("AGORA")
            subLabel:setText("ultimos 30 s")
            topLabel:setColor(accent)
            subLabel:setColor(GRAY)
        else
            local who = entry.last and entry.last.name or "sem dano"
            topLabel:setText(entry.date:sub(1, 5) .. "  " .. entry.time .. (entry.legacy and "  (antiga)" or ""))
            topLabel:setColor(WHITE)
            subLabel:setText(cut(who, 24) .. (entry.last and (entry.last.player and " - jogador" or " - mob") or ""))
            subLabel:setColor(entry.last and entry.last.player and RED or GRAY)
        end
        rows[#rows + 1] = { widget = widget, item = item }
        widget.onClick = function()
            selected = item
            mark()
            if item.live then render(snapshot(), true) else render(item.entry, false) end
        end
    end
    mark()
    if selected.live then render(snapshot(), true) else render(selected.entry, false) end
end

-- limpar: pede um segundo clique em 4 s; guarda copia do mortes.txt antigo antes de esvazia-lo
local clearButton = window:recursiveGetChildById("clearButton")
local clearArmed = 0
clearButton.onClick = function()
    if now - clearArmed > 4000 then
        clearArmed = now
        clearButton:setText("Confirmar?")
        schedule(4100, function() clearButton:setText("Limpar registro") end)
        return
    end
    clearArmed = 0
    clearButton:setText("Limpar registro")
    local old = readFile(LEGACY)
    if old and old ~= "" then
        g_resources.writeFileContents(configDir .. "/storage/mortes_backup_" .. os.date("%Y%m%d_%H%M%S") .. ".txt", old)
        g_resources.writeFileContents(LEGACY, "")
    end
    stored = {}
    saveStored()
    selected = nil
    refreshList()
    warn("[Registro de morte] registro limpo.")
end

local function open()
    selected = nil
    refreshList()
    window:show()
    window:raise()
    window:focus()
end

-- ---------------------------------------------------------------- coleta
-- Morte de verdade = o cliente abre a janela de morte (modules.game_playerdeath.deathWindow).
-- Jutsu de fuga zera a vida por um instante mas NAO abre essa janela: nao conta como morte.
-- Devolve true/false; nil quando o modulo nao esta acessivel (ai vale o texto "You are dead").
local function deathScreen()
    local ok, result = pcall(function()
        local module = modules.game_playerdeath
        if type(module) ~= "table" then return nil end
        return module.deathWindow ~= nil
    end)
    if ok then return result end
    return nil
end

local deathShown = false

local function death()
    if now - lastDeath < 30000 then return end
    lastDeath = now
    local entry = snapshot()
    table.insert(stored, 1, entry)
    saveStored()
    local last = entry.last
    warn("[Registro de morte] " .. (last and ("morto por " .. last.name .. (last.player and " (jogador)" or " (mob)")) or "sem autor do dano")
        .. ". Veja no botao REGISTRO DE MORTE.")
end

onTextMessage(function(mode, text)
    keep(messages, text, mode)
    prune(messages)
    local damage, attacker = text:match("You lose (%d+) hitpoints? due to an attack by (.-)%.?$")
    if damage then
        local mob = attacker:match("^[Aa]n? (.+)$")
        attacker = clean(attacker)
        mob = mob and clean(mob)
        hits[#hits + 1] = { at = now, damage = tonumber(damage), name = mob or attacker,
            player = not mob and isPlayerName(attacker) }
        prune(hits)
    else
        damage = text:match("You lose (%d+) hitpoints?")
        if damage then hits[#hits + 1] = { at = now, damage = tonumber(damage), name = "sem autor", player = false } end
    end
    if text:find("You are dead") and deathScreen() == nil then death() end
end)

onTalk(function(name, level, mode, text)
    local info = players[name]
    if not info or not info.at or now - info.at > WINDOW then return end
    keep(info.said, text:sub(1, 60))
    while #info.said > 5 do table.remove(info.said, 1) end
end)

onMissle(function(missle)
    pcall(function()
        local from, to, mine = missle:getSource(), missle:getDestination(), pos()
        if to.x ~= mine.x or to.y ~= mine.y or to.z ~= mine.z then return end
        local tile = g_map.getTile(from)
        if not tile then return end
        for _, creature in ipairs(tile:getCreatures()) do
            if creature:isPlayer() and not creature:isLocalPlayer() then
                local info = seen(creature:getName())
                info.shots, info.shotAt, info.at = info.shots + 1, now, now
            end
        end
    end)
end)

onPlayerHealthChange(function(healthPercent)
    if healthPercent > 0 then return end
    if deathScreen() == nil then death() return end
    -- vida zerou: se a janela de morte nao abrir em 2 s foi fuga/teleporte, nao morte
    schedule(2000, function()
        if not deathShown and now - lastDeath > 30000 then
            warn("[Registro de morte] vida zerou sem tela de morte (fuga?): ignorado.")
        end
    end)
end)

macro(200, function()
    local state = deathScreen()
    if state == nil then return end
    if state and not deathShown then death() end
    deathShown = state
end)

macro(250, function()
    local mine = pos()
    for _, creature in ipairs(getSpectators()) do
        if creature:isPlayer() and not creature:isLocalPlayer() then
            local info = seen(creature:getName())
            info.at, info.distance = now, getDistanceBetween(mine, creature:getPosition())
            if creature:isTimedSquareVisible() then info.attacked = now end
        end
    end
end)

local button = UI.Button("REGISTRO DE MORTE", function()
    if window:isVisible() then window:hide() return end
    local ok, err = pcall(open)
    if not ok then warn("[Registro de morte] erro ao abrir: " .. tostring(err)) end
end)
button:setColor(accent)
MortesButton = button -- o loader mantem este botao sempre por ultimo na aba Macros
