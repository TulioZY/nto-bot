-- Categorias de loot: listas de IDs por finalidade (Task, Guild, Elementos, Gold e valiosos, Diversos).
-- Modos: TUDO (como sempre foi: lista do TargetBot + "todos os itens") ou CATEGORIAS (so as categorias ligadas).
-- Task automatica: enquanto uma task do Battle Pass esta em andamento, o bot pega SO o item da task
-- + as categorias marcadas como SEMPRE (padrao: Gold). Ao terminar a task volta ao modo escolhido.
-- Cada categoria pode ter uma bag de destino (ID da bag). O Loot especifico e o "SO ELEMENTOS" continuam
-- tendo prioridade sobre tudo isso. Depende de loot.lua (carregado antes).
if not (TargetBot and TargetBot.Looting and TargetBot.targetList and LootOnly) then return end

local accent = corText or "#F072DC"

storage.lootCat = storage.lootCat or {}
local cfg = storage.lootCat
-- cfg.mode: "tudo" ou "categorias" (vazio = categorias ate a migracao decidir)
if cfg.taskAuto == nil then cfg.taskAuto = true end
cfg.cats = cfg.cats or {}

local ORDER = { "task", "guild", "elementos", "gold", "diversos" }
local DEFAULT_BAG = "15309"   -- bag de loot sugerida (usada se o personagem nao tinha nenhuma configurada)
local ALL = { "task", "guild", "elementos", "gold", "diversos", "bags" }   -- bags: onde o bot guarda o loot (antigo "Containers for loot")
local DEFAULT = {
    task = { label = "TASK", ids = "3281, 8021, 5894, 5898, 793, 3339, 7386, 792, 9635", bag = "2870" },
    guild = { label = "GUILD", ids = "11774, 11787, 11781, 11775, 11779, 11795", bag = "2870" },
    elementos = { label = "ELEMENTOS", ids = "15163-15182", bag = "15309" },
    gold = { label = "GOLD E VALIOSOS", ids = "3043", always = true, bag = "2865" },
    diversos = { label = "DIVERSOS", ids = "4839, 3731, 5897, 6499, 9635, 11793, 11791", bag = "2869" },
    bags = { label = "BAGS DE LOOT", ids = "" },
}
for _, key in ipairs(ALL) do
    local cat = cfg.cats[key]
    if type(cat) ~= "table" then cat = {} cfg.cats[key] = cat end
    if cat.ids == nil then cat.ids = DEFAULT[key].ids end
    if cat.on == nil then cat.on = true end
    if cat.always == nil then cat.always = DEFAULT[key].always == true end
    if cat.bag == nil then cat.bag = DEFAULT[key].bag or "" end   -- bag padrao da categoria (ID); o usuario troca na janela
end

-- o ID do Nukenin Talisma na categoria Task estava errado nas primeiras versoes (9365): troca uma unica vez
if not cfg.taskIdFixed then
    cfg.taskIdFixed = true
    local fixed = tostring(cfg.cats.task.ids):gsub("%f[%d]9365%f[%D]", "9635")
    cfg.cats.task.ids = fixed
end

-- bags padrao: quem abriu o painel numa versao anterior ficou com as bags vazias; preenche uma unica vez
-- (depois disso o que o usuario deixar vazio fica vazio). BAGS DE LOOT sem bag so recebe a sugestao se a migracao
-- do painel antigo ja rodou (senao a migracao decide, usando as bags antigas se houver).
if not cfg.bagDefaultsApplied then
    cfg.bagDefaultsApplied = true
    for _, key in ipairs(ORDER) do
        local cat = cfg.cats[key]
        if (cat.bag == nil or cat.bag == "") and DEFAULT[key].bag then cat.bag = DEFAULT[key].bag end
    end
    if cfg.migrated and cfg.cats.bags.ids == "" then cfg.cats.bags.ids = DEFAULT_BAG end
end

local rev = 0   -- sobe a cada mudanca de configuracao (a macro so recalcula quando algo muda)

-- "3281, 8021, 15163-15182" -> { [3281] = true, ... }
local function parse(text)
    local set, total = {}, 0
    for part in tostring(text or ""):gmatch("[^,;%s]+") do
        local from, to = part:match("^(%d+)%-(%d+)$")
        if not from then from = part:match("^(%d+)$") to = from end
        from, to = tonumber(from), tonumber(to)
        if from and to and from >= 100 and to >= from and to <= 65535 and to - from <= 500 then
            for id = from, to do
                if total < 2000 then set[id] = true total = total + 1 end
            end
        end
    end
    return set
end

-- estado da task em andamento: nome do item, ID (ou nil)
local function taskItem()
    if not (BPTask and BPTask.isRunning and BPTask.isRunning() and BPTask.currentItem) then return nil end
    return BPTask.currentItem()
end

local function taskActive()
    return cfg.taskAuto and BPTask and BPTask.isRunning and BPTask.isRunning() or false
end

local warnedItem = nil

-- conjunto de IDs que o looting pode pegar (nil = nao filtrar: modo TUDO)
local function onlyIds()
    if taskActive() then
        local set = {}
        for _, key in ipairs(ORDER) do
            if cfg.cats[key].always then
                for id in pairs(parse(cfg.cats[key].ids)) do set[id] = true end
            end
        end
        local name, id = taskItem()
        if id then
            set[id] = true
        elseif name then
            -- entrega de um item que ainda nao esta na tabela: pega a categoria Task inteira e avisa uma vez
            for taskId in pairs(parse(cfg.cats.task.ids)) do set[taskId] = true end
            if warnedItem ~= name then
                warnedItem = name
                warn("[Loot] item da task sem ID conhecido (" .. tostring(name) .. "): pegando a categoria Task inteira.")
            end
        end
        return set
    end
    if cfg.mode ~= "tudo" then
        local set = {}
        for _, key in ipairs(ORDER) do
            if cfg.cats[key].on then
                for id in pairs(parse(cfg.cats[key].ids)) do set[id] = true end
            end
        end
        return set
    end
    return nil
end

local function bagRules()
    local rules = {}
    for _, key in ipairs(ORDER) do
        local bag = tonumber(cfg.cats[key].bag)
        if bag and bag >= 100 then
            for id in pairs(parse(cfg.cats[key].ids)) do rules[id] = bag end
        end
    end
    return rules
end

-- bags de loot (lista de IDs, na ordem)
local function bagIds()
    local list = {}
    for id in pairs(parse(cfg.cats.bags.ids)) do list[#list + 1] = id end
    table.sort(list)
    return list
end

-- Task automatica ligada e SEM task do Battle Pass em andamento: os IDs da categoria Task nao sao pegos
-- (mesmo com a categoria Task ligada ou no modo TUDO). Evita juntar itens de task de outros mobs fora da task.
local function blockedIds()
    if cfg.taskAuto and not taskActive() then return parse(cfg.cats.task.ids) end
    return nil
end

LootCat = { onlyIds = onlyIds, bagRules = bagRules, cfg = cfg, blockedIds = blockedIds }
TargetBot.Looting.bagOverride = bagIds   -- o looting usa estas bags no lugar do painel antigo

-- ---------------------------------------------------------------- janela
local ROW = [[
UIWidget
  height: 80
  margin-bottom: 4
  background-color: #FFFFFF12

  Label
    id: name
    anchors.top: parent.top
    anchors.left: parent.left
    margin-top: 11
    margin-left: 6
    font: verdana-11px-rounded
    color: ]] .. accent .. [[


  Button
    id: undo
    anchors.top: parent.top
    anchors.left: parent.left
    margin-top: 8
    margin-left: 112
    width: 56
    height: 20
    text: Desfazer
    font: verdana-11px-rounded
    color: #FFCA70
    visible: false

  BotSwitch
    id: always
    anchors.top: parent.top
    anchors.right: parent.right
    margin-top: 8
    margin-right: 4
    width: 60
    height: 20
    text: SEMPRE
    text-align: center
    font: verdana-11px-rounded
    image-source:
    background-color: #00000066
    $on:
      color: ]] .. accent .. [[

    $!on:
      color: #FFFFFF

  BotSwitch
    id: on
    anchors.top: parent.top
    anchors.right: prev.left
    margin-top: 8
    margin-right: 4
    width: 60
    height: 20
    text: LIGADA
    text-align: center
    font: verdana-11px-rounded
    image-source:
    background-color: #00000066
    $on:
      color: ]] .. accent .. [[

    $!on:
      color: #FFFFFF

  Button
    id: bagClear
    anchors.top: parent.top
    anchors.right: prev.left
    margin-top: 8
    margin-right: 8
    size: 18 20
    text: x
    font: verdana-11px-rounded

  BotItem
    id: bag
    anchors.top: parent.top
    anchors.right: prev.left
    margin-top: 2
    margin-right: 2

  Label
    id: bagLabel
    anchors.verticalCenter: prev.verticalCenter
    anchors.right: prev.left
    margin-right: 4
    text: Bag:
    font: verdana-11px-rounded

  Panel
    id: grid
    anchors.top: parent.top
    anchors.left: parent.left
    anchors.right: parent.right
    margin-top: 40
    margin-left: 6
    margin-right: 6
    height: 36
    layout:
      type: grid
      cell-size: 36 36
      flow: true
]]

local window = setupUI([[
UIWindow
  size: 390 100
  padding: 10
  background-color: #000000CC
  draggable: true
  focusable: true
  anchors.top: parent.top
  anchors.left: parent.left
  layout:
    type: verticalBox
    spacing: 4

  Label
    id: header
    height: 16
    text-align: center
    font: verdana-11px-rounded
    text: ~~ CATEGORIAS DE LOOT ~~
    color: ]] .. accent .. [[


  Panel
    id: modes
    height: 22

    BotSwitch
      id: modeAll
      anchors.top: parent.top
      anchors.left: parent.left
      width: 120
      height: 22
      text: TUDO
      text-align: center
      font: verdana-11px-rounded
      image-source:
      background-color: #00000066
      $on:
        color: ]] .. accent .. [[

      $!on:
        color: #FFFFFF

    BotSwitch
      id: modeCats
      anchors.top: parent.top
      anchors.left: prev.right
      margin-left: 4
      width: 120
      height: 22
      text: CATEGORIAS
      text-align: center
      font: verdana-11px-rounded
      image-source:
      background-color: #00000066
      $on:
        color: ]] .. accent .. [[

      $!on:
        color: #FFFFFF

    BotSwitch
      id: taskAuto
      anchors.top: parent.top
      anchors.left: prev.right
      anchors.right: parent.right
      margin-left: 4
      height: 22
      text: TASK AUTOMATICA
      text-align: center
      font: verdana-11px-rounded
      image-source:
      background-color: #00000066
      $on:
        color: ]] .. accent .. [[

      $!on:
        color: #FFFFFF

  Label
    id: legend
    height: 56
    text-wrap: true
    font: verdana-11px-rounded
    color: #9A9A9A
    text: LIGADA: pega no modo CATEGORIAS. SEMPRE: pega tambem durante a task. Clique num item para remover; use o quadrado vazio para acrescentar. Bag: onde a categoria vai (opcional).

  Panel
    id: rows
    height: 10
    layout:
      type: verticalBox

  Label
    id: info
    height: 28
    text-wrap: true
    font: verdana-11px-rounded
    color: #FFFFFF

  Button
    id: closeButton
    height: 22
    text: Fechar
    font: verdana-11px-rounded
]], g_ui.getRootWidget())
window:breakAnchors()
window:setPosition(cfg.pos or { x = 100, y = 120 })
-- a altura da janela e das linhas e calculada em layoutAll()
window:hide()
window.onDragLeave = function(widget)
    cfg.pos = widget:getPosition()
    return true
end
local modeAll = window:recursiveGetChildById("modeAll")
local modeCats = window:recursiveGetChildById("modeCats")
local taskAuto = window:recursiveGetChildById("taskAuto")
-- guardados antes: o painel CONFIGS move estes widgets para fora desta janela (window.rows / window.info deixam de existir)
local rowsPanel = window.rows
local infoLabel = window.info

local button
local function sync()
    modeAll:setOn(cfg.mode == "tudo")
    modeCats:setOn(cfg.mode ~= "tudo")
    taskAuto:setOn(cfg.taskAuto and true or false)
    if button then button:setOn(cfg.mode ~= "tudo") end
end

local function changed()
    rev = rev + 1
    sync()
end

modeAll.onClick = function() cfg.mode = "tudo" changed() end
modeCats.onClick = function() cfg.mode = "categorias" changed() end
taskAuto.onClick = function() cfg.taskAuto = not cfg.taskAuto changed() end
window.closeButton.onClick = function() window:hide() end

-- texto ao passar o mouse
local function tip(widget, text) pcall(function() widget:setTooltip(text) end) end
local rowWidgets = {}
local COLUMNS = 10

local function sortedIds(cat)
    local list = {}
    for id in pairs(parse(cat.ids)) do list[#list + 1] = id end
    table.sort(list)
    return list
end

-- {1,2,3,7} -> "1-3, 7" (sequencias de 3 ou mais viram intervalo)
local function formatIds(list)
    local parts, i = {}, 1
    while i <= #list do
        local j = i
        while list[j + 1] == list[j] + 1 do j = j + 1 end
        if j - i >= 2 then parts[#parts + 1] = list[i] .. "-" .. list[j]
        else for k = i, j do parts[#parts + 1] = tostring(list[k]) end end
        i = j + 1
    end
    return table.concat(parts, ", ")
end

local layoutAll
local removedStack = { task = {}, guild = {}, elementos = {}, gold = {}, diversos = {}, bags = {} }   -- itens tirados (para Desfazer)

local function updateUndo(key)
    local row, stack = rowWidgets[key], removedStack[key]
    if not row then return end
    local last = stack[#stack]
    row.undo:setVisible(last ~= nil)
    if last then
        tip(row.undo, "Desfazer: devolve o ultimo item tirado desta categoria (ID " .. last .. ")."
            .. (#stack > 1 and (" Ainda ha mais " .. (#stack - 1) .. " na fila.") or ""))
    end
end

local function fillGrid(key)
    local cat, row = cfg.cats[key], rowWidgets[key]
    row.grid:destroyChildren()
    local list = sortedIds(cat)
    for _, id in ipairs(list) do
        local icon = setupUI("UIItem\n  size: 34 34\n  margin: 1\n  border: 1 #FFFFFF22\n", row.grid)
        icon:setItemId(id)
        tip(icon, "ID " .. id .. ". Clique para tirar este item da categoria.")
        icon.onMouseRelease = function(self, pos, button)
            if not self:containsPoint(pos) then return false end
            local keep = {}
            for _, other in ipairs(list) do if other ~= id then keep[#keep + 1] = other end end
            cat.ids = formatIds(keep)
            local stack = removedStack[key]
            stack[#stack + 1] = id
            rev = rev + 1
            schedule(10, function() fillGrid(key) end)   -- refaz a grade fora do clique (o icone clicado e destruido)
            return true
        end
    end
    -- ultimo quadrado: arraste ou escolha um item para acrescentar na categoria
    local add = setupUI("BotItem\n  margin: 1\n", row.grid)
    tip(add, "Acrescentar item: arraste um item do jogo ou clique para escolher. Ele passa a fazer parte desta categoria.")
    add.onItemChange = function(widget)
        local id = widget:getItemId()
        if id <= 0 then return end
        local keep, seen = sortedIds(cat), false
        for _, other in ipairs(keep) do if other == id then seen = true end end
        if not seen then
            keep[#keep + 1] = id
            table.sort(keep)
            cat.ids = formatIds(keep)
            rev = rev + 1
        end
        schedule(10, function() fillGrid(key) end)
    end
    updateUndo(key)
    local lines = math.ceil((#list + 1) / COLUMNS)
    row:setHeight(40 + lines * 36 + 4)
    row.grid:setHeight(lines * 36)
    if layoutAll then layoutAll() end
end

layoutAll = function()
    local total = 0
    for _, key in ipairs(ALL) do
        if rowWidgets[key] then total = total + rowWidgets[key]:getHeight() + 4 end   -- linhas ainda nao criadas ficam de fora
    end
    rowsPanel:setHeight(total)
    window:setHeight(10 + 16 + 4 + 22 + 4 + 56 + 4 + total + 4 + 28 + 4 + 22 + 10 + 4)
    if ConfigsHub then ConfigsHub.refresh() end   -- painel CONFIGS: reajusta a altura da aba Itens
end

for _, key in ipairs(ALL) do
    local cat = cfg.cats[key]
    local row = setupUI(ROW, rowsPanel)
    rowWidgets[key] = row
    row.name:setText(DEFAULT[key].label)
    local isBags = key == "bags"
    if isBags then
        for _, id in ipairs({ "on", "always", "bag", "bagClear", "bagLabel" }) do row[id]:setVisible(false) end
    end
    row.on:setOn(cat.on and true or false)
    row.always:setOn(cat.always and true or false)
    row.bag:setItemId(tonumber(cat.bag) or 0)
    tip(row.bag, "Bag de destino: os itens desta categoria vao para esta bag em vez da bag normal do TargetBot. Arraste a bag aqui.")
    tip(row.bagClear, "Limpa a bag: os itens voltam a ir para a bag normal do TargetBot.")
    tip(row.bagLabel, "Bag de destino desta categoria.")
    row.on.onClick = function() cat.on = not cat.on row.on:setOn(cat.on) changed() end
    row.always.onClick = function() cat.always = not cat.always row.always:setOn(cat.always) changed() end
    row.bag.onItemChange = function(widget)
        local id = widget:getItemId()
        cat.bag = id > 0 and tostring(id) or ""
        rev = rev + 1
    end
    tip(row.name, isBags and "Bags onde o bot guarda o loot (a primeira que tiver espaco). Obrigatorio ter pelo menos uma. Itens de categoria com bag propria vao para a bag dela." or ("Categoria " .. DEFAULT[key].label .. ": itens pegos juntos."))
    tip(row.on, "LIGADA: no modo CATEGORIAS o bot pega os itens desta categoria.")
    tip(row.always, "SEMPRE: o bot pega estes itens mesmo durante uma task (quando so o item da task seria pego). Bom para Gold.")
    row.bagClear.onClick = function() row.bag:setItemId(0) end
    row.undo.onClick = function()
        local stack = removedStack[key]
        local id = table.remove(stack)
        if not id then return end
        local list = sortedIds(cat)
        local present = false
        for _, other in ipairs(list) do if other == id then present = true end end
        if not present then
            list[#list + 1] = id
            table.sort(list)
            cat.ids = formatIds(list)
            rev = rev + 1
        end
        fillGrid(key)
    end
    fillGrid(key)
end
layoutAll()

local function describe()
    local name, id = taskItem()
    if taskActive() then
        if id then return "Task em andamento: pegando so o item " .. id .. " + categorias SEMPRE." end
        if name then return "Task em andamento: item sem ID conhecido, pegando a categoria Task inteira." end
        return "Task em andamento: pegando so as categorias SEMPRE."
    end
    local warning = bagIds()[1] and "" or "  ATENCAO: nenhuma bag de loot definida."
    if cfg.mode ~= "tudo" then return "Modo CATEGORIAS: pegando so as categorias LIGADAS." .. warning end
    return "Modo TUDO: pegando todos os itens do corpo." .. warning
end

-- botao no painel do TargetBot, logo abaixo do Loot especifico
local panel = TargetBot.targetList:getParent():getParent()
button = setupUI([[
BotSwitch
  height: 20
  margin-top: 2
  margin-bottom: 2
  text-align: center
  font: verdana-11px-rounded
  text: CATEGORIAS DE LOOT
  $on:
    color: ]] .. accent .. [[

  $!on:
    color: #FFFFFF
]], panel)
pcall(function() panel:moveChildToIndex(button, panel:getChildIndex(LootOnly.last or button) + 1) end)
-- no painel CONFIGS (aba Itens): modos, legenda, categorias e a linha de informacao saem desta janela
if ConfigsParts then
    ConfigsParts.add("itens", 10, window:recursiveGetChildById("modes"))
    ConfigsParts.add("itens", 11, window.legend)
    ConfigsParts.add("itens", 12, window.rows)
    ConfigsParts.add("itens", 13, window.info)
end

button.onClick = function()
    if ConfigsHub then return ConfigsHub.open("itens") end   -- abre o painel CONFIGS na aba Itens
    if window:isVisible() then return window:hide() end
    infoLabel:setText(describe())
    window:show()
    window:raise()
    window:focus()
end
sync()

-- textos ao passar o mouse
tip(modeAll, "TUDO: o bot pega todos os itens do corpo (menos bags). Quem prefere lootear tudo usa este modo.")
tip(modeCats, "CATEGORIAS: o bot pega SO os itens das categorias com LIGADA marcado. O resto fica no corpo.")
tip(taskAuto, "TASK AUTOMATICA: enquanto uma task do Battle Pass esta em andamento, o bot pega so o item da task e as categorias marcadas SEMPRE. Ao terminar a task volta ao modo escolhido acima, mas os itens da categoria Task NAO sao pegos enquanto nao houver task em andamento.")
tip(window.closeButton, "Fecha esta janela (tudo e salvo na hora).")
tip(button, "Abre as categorias de loot: escolha quais itens o bot pega e em qual bag guarda.")

-- aplica mudancas ao looting (so quando algo muda: configuracao, task iniciada/parada, item da task)
local lastSignature = nil
local function signature()
    local name, id = taskItem()
    return table.concat({ tostring(rev), taskActive() and "t" or "-", tostring(id), tostring(name), tostring(cfg.mode) }, "|")
end

local function applyAll()
    TargetBot.Looting.lootAll = (not taskActive()) and cfg.mode == "tudo"
    pcall(TargetBot.Looting.updateItemsAndContainers)   -- recarrega as bags de loot
    LootOnly.rebuild()
    LootOnly.refresh()
end

-- painel antigo do TargetBot (Items to loot, Loot every item, Containers for loot): escondido; os dados migram uma vez
local HIDE_TEXT = { ["Items to loot"] = true, ["Containers for loot"] = true }
local HIDE_ID = { items = true, everyItem = true, containers = true }
local function hideLegacy()
    local legacy = TargetBot.Looting.legacy and TargetBot.Looting.legacy()
    if not legacy then return end
    for _, child in ipairs(legacy:getChildren() or {}) do
        local okText, text = pcall(function() return child:getText() end)
        if HIDE_ID[tostring(child:getId())] or (okText and HIDE_TEXT[text]) then
            pcall(function() child:setVisible(false) end)
        end
    end
end
pcall(hideLegacy)

local startedAt = now
local function migrate()
    if cfg.migrated then return end
    local ok, panelUi, items, bags, every = pcall(TargetBot.Looting.legacy)
    if not ok then return end
    local have = (items and #items > 0) or (bags and #bags > 0)
    if not have and now - startedAt < 20000 then return end   -- espera o perfil do TargetBot carregar
    cfg.migrated = true
    local known = {}
    for _, key in ipairs(ORDER) do
        for id in pairs(parse(cfg.cats[key].ids)) do known[id] = true end
    end
    local extra = sortedIds(cfg.cats.diversos)
    local added = 0
    for _, item in ipairs(items or {}) do
        if not known[item.id] then known[item.id] = true extra[#extra + 1] = item.id added = added + 1 end
    end
    if added > 0 then
        table.sort(extra)
        cfg.cats.diversos.ids = formatIds(extra)
    end
    if cfg.cats.bags.ids == "" and bags and #bags > 0 then
        local list = {}
        for _, bag in ipairs(bags) do list[#list + 1] = bag.id end
        table.sort(list)
        cfg.cats.bags.ids = formatIds(list)
    end
    if cfg.cats.bags.ids == "" then cfg.cats.bags.ids = DEFAULT_BAG end   -- sem bag antiga: usa a sugestao
    cfg.mode = every and "tudo" or "categorias"
    rev = rev + 1
    fillGrid("diversos")
    fillGrid("bags")
    sync()
    if added > 0 then warn("[Loot] " .. added .. " item(ns) da lista antiga foram para a categoria Diversos.") end
end

applyAll()
macro(500, function()
    pcall(migrate)
    local current = signature()
    if current ~= lastSignature then
        lastSignature = current
        applyAll()
    end
    infoLabel:setText(describe())
end)
