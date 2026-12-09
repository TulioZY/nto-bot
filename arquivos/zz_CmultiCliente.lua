-- Painel multi-cliente: cada cliente grava um resumo do proprio personagem em storage/nto_status.json e o painel le o
-- resumo de todos os personagens que tem esse arquivo. Tudo fica no computador (nada sai pela internet).
-- QUEM PRECISA DE AJUDA: toda vez que um sistema do bot toca o alarme (playSound alarm), o cliente guarda o motivo
-- (a ultima mensagem de aviso) e o painel mostra esse personagem no topo, em vermelho, com o motivo. O botao OK da
-- linha reconhece o alerta (o outro cliente le um pedido em storage/nto_cmd.json). A janela do cliente com alerta
-- recebe o titulo "!! NOME PRECISA DE AJUDA !!" (aparece na barra de tarefas) e, se marcado, vem para a frente.
-- Para tirar: apague este arquivo.
-- O nome carrega antes do zz_Design.lua (o botao fica na aba Macros).
setDefaultTab("Macros")

local accent = corText or "#F072DC"
local WRITE_MS = 4000
local ONLINE_S = 20            -- sem atualizar ha mais que isso: cliente fechado ou travado
local HIDE_AFTER_S = 120       -- sem sinal por mais que isso: sai da lista (client fechado); volta sozinho ao logar de novo
local IDLE_RED_S = 300         -- parado ha mais que isso: destaque em vermelho
local GREEN, YELLOW, RED, GRAY, WHITE = "#7EE08A", "#FFCA70", "#FF6B6B", "#9A9A9A", "#FFFFFF"

storage.multiCliente = storage.multiCliente or {}
local cfg = storage.multiCliente          -- opcoes deste personagem: auto, title, raise; alert = alerta pendente
if cfg.auto == nil then cfg.auto = true end
if cfg.title == nil then cfg.title = true end   -- padrao: mostra o nome do personagem no titulo da janela

local STATUS_FILE = configDir .. "/storage/nto_status.json"
local CMD_FILE = configDir .. "/storage/nto_cmd.json"
local OWN_FOLDER = tostring(configDir):match("([^/]+)$")
local lastActive = os.time()
local dirty, lastWrite = true, 0

-- ---------------------------------------------------------------- alerta deste cliente
local alert = type(cfg.alert) == "table" and cfg.alert or nil
pcall(function()
  cfg.windowApi = {}
  for _, name in ipairs({ "flash", "maximize", "minimize", "isMaximized", "isVisible", "hasFocus", "raise", "focus", "show", "hide" }) do
    cfg.windowApi[name] = g_window[name] ~= nil
  end
end)
local baseTitle = "NtoUltimate"
pcall(function()
  if g_window and g_window.getTitle then baseTitle = tostring(g_window.getTitle() or baseTitle) end
end)

local function playerName()
  local me = g_game.getLocalPlayer()
  return me and me:getName() or ""
end

local function applyTitle()
  pcall(function()
    local name = playerName()
    if alert then
      g_window.setTitle("!! " .. name .. " PRECISA DE AJUDA !!")
    elseif cfg.title and name ~= "" then
      g_window.setTitle(name .. " - " .. baseTitle)
    else
      g_window.setTitle(baseTitle)
    end
  end)
end

local write   -- definido mais abaixo; o alerta (e o reconhecimento) gravam o status na hora

-- Este cliente so tem g_window.maximize / isMaximized / isVisible / hasFocus / flash (nao tem raise nem focus). O Windows
-- tambem nao deixa um programa em segundo plano roubar o foco: entao restauramos a janela se estiver minimizada e piscamos o
-- botao dela na barra de tarefas.
-- executa depois de alguns ms sem esperar o laco lento do bot (cai para o schedule normal se nao houver)
local function later(ms, fn)
  local timer = modules.corelib and modules.corelib.scheduleEvent
  if type(timer) == "function" then return timer(fn, ms) end
  if schedule then return schedule(ms, fn) end
  fn()
end

local function bringToFront()
  local w = g_window
  if not w then return end
  if w.flash then
    if not pcall(w.flash) then pcall(w.flash, 5) end
  end
  pcall(function()
    local focused = w.hasFocus and w.hasFocus()
    local maximized = w.isMaximized and w.isMaximized()
    -- ja esta na frente, ou a janela nao fica maximizada (nao mexe no tamanho): nada a fazer
    if focused or not maximized then return end
    if w.minimize and w.maximize then
      -- Janela em segundo plano (so atras de outras): o Windows nao deixa um programa passar a frente de outro sozinho, mas
      -- RESTAURAR uma janela minimizada ele deixa. Entao minimiza e restaura (maximize) logo em seguida.
      -- restaura NA MESMA chamada (minimizada o cliente desacelera e um agendamento demora segundos); o agendamento fica so
      -- de reserva, caso a janela ainda nao esteja de volta
      w.minimize()
      pcall(w.maximize)
      later(150, function()
        if not (w.isVisible and w.isVisible()) or not (w.hasFocus and w.hasFocus()) then pcall(w.maximize) end
      end)
    elseif w.maximize then
      w.maximize()
    end
  end)
end

local function raiseAlert(reason)
  local t = os.time()
  if alert then
    alert.count, alert.t = (alert.count or 1) + 1, t
    if reason and reason ~= "alarme tocando" then alert.reason = reason end
  else
    alert = { t = t, first = t, reason = reason or "alarme tocando", count = 1 }
    if cfg.raise then bringToFront() end
  end
  cfg.alert = alert
  dirty = true
  applyTitle()
  if write then pcall(write) end   -- os outros clientes ja podem ver, sem esperar o proximo ciclo de gravacao
end

local function acknowledge()
  alert, cfg.alert = nil, nil
  dirty = true
  applyTitle()
  if write then pcall(write) end
end

-- o motivo e a ultima mensagem de aviso (warn) logo antes do alarme
local lastWarn, lastWarnAt = nil, 0
local realWarn = warn
warn = function(text, ...)
  lastWarn, lastWarnAt = tostring(text), now
  return realWarn(text, ...)
end

local realPlay = playSound
playSound = function(file, ...)
  if tostring(file):lower():find("alarm", 1, true) then
    local reason = "alarme tocando"
    if lastWarn and now - lastWarnAt < 3000 then
      reason = lastWarn:gsub("%s+", " ")
      if #reason > 90 then reason = reason:sub(1, 87) .. "..." end
    end
    pcall(raiseAlert, reason)
  end
  return realPlay(file, ...)
end
applyTitle()

-- ---------------------------------------------------------------- status deste cliente
local function activity()
  local fila = FilaDiaria and FilaDiaria.running() and FilaDiaria.step()
  if fila then return "Fila: " .. fila .. " (" .. tostring(FilaDiaria.index()) .. "/" .. tostring(FilaDiaria.count()) .. ")" end
  if CaveBot and not CaveBot.isOff() then
    return "CaveBot: " .. tostring(CaveBot.getCurrentProfile() or "?"), true
  end
  return "parado"
end

-- task que o personagem esta fazendo (Battle Pass ou Hagoromo): nome, quanto ja tem e a meta
local function currentTask()
  local ok, name, cur, goal = pcall(function()
    if BPTask and BPTask.currentProgress then return BPTask.currentProgress() end
  end)
  if ok and name then return { name = name, cur = cur, goal = goal } end
  local day
  ok, name, cur, goal, day = pcall(function()
    if HagoromoAuto and HagoromoAuto.progress then return HagoromoAuto.progress() end
  end)
  if ok and name then return { name = name, cur = cur, goal = goal, day = day } end
  return nil
end

write = function()
  local me = g_game.getLocalPlayer()
  if not me then return end
  dirty, lastWrite = false, now
  local text, active = activity()
  if active or text ~= "parado" then lastActive = os.time() end
  local pos = me:getPosition()
  local minutes = 0
  pcall(function() minutes = stamina() end)
  local data = {
    name = me:getName(),
    t = os.time(),
    activity = text,
    pos = pos and { x = pos.x, y = pos.y, z = pos.z } or nil,
    hp = hppercent(),
    level = me:getLevel(),
    stamina = minutes,
    deaths = storage.hagoromoMortes or 0,
    idle = os.time() - lastActive,
    task = currentTask(),
    alert = alert and { t = alert.t, first = alert.first or alert.t, reason = alert.reason, count = alert.count } or nil,
  }
  pcall(function() g_resources.writeFileContents(STATUS_FILE, json.encode(data, 2)) end)
end

-- grava a cada 4 s e na hora quando um alerta nasce ou e reconhecido
macro(1000, function()
  if dirty or now - lastWrite >= WRITE_MS then write() end
end)
write()

-- pedido de outro cliente (botao OK do painel): reconhecer o alerta
local function handleCommand()
  if not g_resources.fileExists(CMD_FILE) then return end
  local ok, data = pcall(function() return json.decode(g_resources.readFileContents(CMD_FILE)) end)
  pcall(g_resources.deleteFile, CMD_FILE)
  if ok and type(data) == "table" then
    if data.ack then acknowledge() end
    if data.go then
      bringToFront()   -- alguem clicou em "Ir" neste cliente
      cfg.lastGoDelay = os.time() - (tonumber(data.go) or os.time())   -- segundos entre o clique e agora (diagnostico)
    end
  end
end

-- ---------------------------------------------------------------- leitura de todos os clientes
local function readAll()
  local list = {}
  local ok, names = pcall(g_resources.listDirectoryFiles, "/bot/", false, false)
  if not ok or type(names) ~= "table" then return list end
  for _, folder in ipairs(names) do
    local path = "/bot/" .. folder .. "/storage/nto_status.json"
    if g_resources.fileExists(path) then
      local good, data = pcall(function() return json.decode(g_resources.readFileContents(path)) end)
      if good and type(data) == "table" and data.name and data.t then
        data.folder = folder
        list[#list + 1] = data
      end
    end
  end
  return list
end

local pendingAck = {}   -- [pasta] = { first = id do alerta, at = quando clicou OK }
local ACK_WAIT_MS = 8000

local function sorted(list)
  local now_ = os.time()
  -- cliente fechado: o arquivo de status fica no disco, mas some da lista depois de HIDE_AFTER_S sem sinal
  local visible = {}
  for _, data in ipairs(list) do
    if now_ - (tonumber(data.t) or 0) <= HIDE_AFTER_S then visible[#visible + 1] = data end
  end
  list = visible
  for _, data in ipairs(list) do
    data.age = math.max(now_ - (tonumber(data.t) or 0), 0)
    data.alive = data.age <= ONLINE_S
    data.help = data.alive and type(data.alert) == "table"
    if data.help and data.folder == OWN_FOLDER then
      data.help, data.ownAlert = false, true    -- o alarme deste cliente voce ja ve/ouve aqui: nao conta como "precisa de ajuda"
    end
    local pending = pendingAck[data.folder]
    if pending then
      local same = data.help and (data.alert.first or data.alert.t) == pending.first
      if not same or now - pending.at > ACK_WAIT_MS then
        pendingAck[data.folder] = nil          -- o outro cliente ja confirmou (ou nao respondeu a tempo)
      else
        data.help, data.acking = false, true   -- reconhecido: esconde o alerta ja
      end
    end
  end
  table.sort(list, function(a, b)
    if a.help ~= b.help then return a.help end
    return tostring(a.name) < tostring(b.name)
  end)
  return list
end

local window = setupUI([[
UIWindow
  size: 430 450
  padding: 10
  background-color: #000000CC
  draggable: true
  focusable: true
  anchors.top: parent.top
  anchors.left: parent.left

  Label
    id: header
    anchors.top: parent.top
    anchors.left: parent.left
    anchors.right: parent.right
    text-align: center
    font: verdana-11px-rounded
    text: ~~ MULTI-CLIENTE ~~
    color: ]] .. accent .. [[


  Label
    id: banner
    anchors.top: header.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    margin-top: 6
    height: 30
    text-wrap: true
    text-align: center
    font: verdana-11px-rounded

  ScrollablePanel
    id: listScroll
    anchors.top: banner.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.bottom: autoCheck.top
    margin-top: 6
    margin-right: 18
    margin-bottom: 6
    vertical-scrollbar: listBar
    Panel
      id: rows
      anchors.top: parent.top
      anchors.left: parent.left
      anchors.right: parent.right
      layout:
        type: verticalBox
        spacing: 2
        fit-children: true

  VerticalScrollBar
    id: listBar
    anchors.top: listScroll.top
    anchors.bottom: listScroll.bottom
    anchors.left: listScroll.right
    margin-left: 2
    step: 14
    pixels-scroll: true

  CheckBox
    id: autoCheck
    anchors.bottom: titleCheck.top
    anchors.left: parent.left
    anchors.right: parent.right
    margin-bottom: 2
    text: Abrir este painel quando outro cliente precisar de ajuda
    font: verdana-11px-rounded

  CheckBox
    id: titleCheck
    anchors.bottom: raiseCheck.top
    anchors.left: parent.left
    anchors.right: parent.right
    margin-bottom: 2
    text: Mostrar o nome do personagem no titulo da janela
    font: verdana-11px-rounded

  CheckBox
    id: raiseCheck
    anchors.bottom: summary.top
    anchors.left: parent.left
    anchors.right: parent.right
    margin-bottom: 6
    text: Trazer a janela para frente quando tocar um alarme
    font: verdana-11px-rounded

  Label
    id: summary
    anchors.bottom: closeButton.top
    anchors.left: parent.left
    anchors.right: parent.right
    margin-bottom: 6
    height: 16
    text-align: center
    font: verdana-11px-rounded

  UIWidget
    id: grip
    anchors.bottom: parent.bottom
    anchors.horizontalCenter: parent.horizontalCenter
    margin-bottom: 2
    size: 60 3
    background-color: #FFFFFF88
    phantom: true

  ResizeBorder
    id: bottomResizeBorder
    anchors.bottom: parent.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    height: 8
    minimum: 300
    maximum: 900

  Button
    id: closeButton
    anchors.bottom: parent.bottom
    anchors.horizontalCenter: parent.horizontalCenter
    margin-bottom: 10
    width: 80
    text: Fechar
    font: verdana-11px-rounded
]], g_ui.getRootWidget())
window:breakAnchors()
window:setPosition(storage.multiClientePos or { x = 130, y = 160 })
-- tamanho: arraste a barrinha de baixo (a altura fica lembrada)
local MIN_HEIGHT, MAX_HEIGHT = 300, 900
window:setHeight(math.max(MIN_HEIGHT, math.min(MAX_HEIGHT, tonumber(cfg.height) or 450)))
window:hide()
window.onDragLeave = function(widget)
  storage.multiClientePos = widget:getPosition()
  return true
end
window.closeButton.onClick = function() window:hide() end
window.autoCheck:setChecked(cfg.auto == true)
window.titleCheck:setChecked(cfg.title == true)
window.raiseCheck:setChecked(cfg.raise == true)
window.autoCheck.onClick = function()
  cfg.auto = not cfg.auto
  window.autoCheck:setChecked(cfg.auto)
end
window.titleCheck.onClick = function()
  cfg.title = not cfg.title
  window.titleCheck:setChecked(cfg.title)
  applyTitle()
end
window.raiseCheck.onClick = function()
  cfg.raise = not cfg.raise
  window.raiseCheck:setChecked(cfg.raise)
end

local ROW = [[
UIWidget
  height: 46
  background-color: #FFFFFF12

  Label
    id: top
    phantom: true
    anchors.top: parent.top
    anchors.left: parent.left
    anchors.right: goButton.left
    margin-top: 4
    margin-left: 6
    font: verdana-11px-rounded
    text-align: left

  Label
    id: sub
    phantom: true
    anchors.top: top.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    margin-top: 3
    margin-left: 6
    font: verdana-11px-rounded
    text-align: left

  Label
    id: task
    phantom: true
    anchors.top: sub.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    margin-top: 3
    margin-left: 6
    font: verdana-11px-rounded
    text-align: left

  Label
    id: taskDay
    phantom: true
    anchors.top: task.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    margin-top: 2
    margin-left: 6
    font: verdana-11px-rounded
    text-align: left

  Button
    id: goButton
    text: Ir
    anchors.top: parent.top
    anchors.right: ackButton.left
    margin-top: 4
    margin-right: 4
    size: 34 18
    font: verdana-11px-rounded

  Button
    id: ackButton
    text: OK
    anchors.top: parent.top
    anchors.right: parent.right
    margin-top: 4
    margin-right: 6
    size: 40 18
    font: verdana-11px-rounded
]]

local rowsPanel = window:recursiveGetChildById("rows")
local rowsByFolder = {}

local function ago(seconds)
  if seconds < 60 then return seconds .. "s" end
  if seconds < 3600 then return math.floor(seconds / 60) .. "min" end
  return math.floor(seconds / 3600) .. "h"
end

-- pede ao cliente dono da linha para reconhecer o alerta (o proprio cliente reconhece direto)
local refresh   -- definido mais abaixo
local summaryHold = 0   -- ate quando a mensagem do botao Ir fica no rodape

-- "Ir": pede ao outro cliente para restaurar e piscar a propria janela (um programa nao consegue tomar o foco de outro
-- sozinho: o Windows so deixa a propria janela se destacar; o botao dela na barra de tarefas pisca para voce achar)
local function askGo(data)
  pcall(function()
    g_resources.writeFileContents("/bot/" .. data.folder .. "/storage/nto_cmd.json", json.encode({ go = os.time() }))
  end)
  summaryHold = now + 5000
  window.summary:setText("Pedido enviado para " .. tostring(data.name) .. ": a janela dele vai piscar na barra de tarefas.")
  window.summary:setColor(YELLOW)
end

local function askAck(data)
  if data.folder == OWN_FOLDER then
    acknowledge()
  else
    pendingAck[data.folder] = { first = data.alert and (data.alert.first or data.alert.t), at = now }
    pcall(function()
      g_resources.writeFileContents("/bot/" .. data.folder .. "/storage/nto_cmd.json", json.encode({ ack = os.time() }))
    end)
  end
  if refresh then pcall(refresh) end   -- atualiza o painel agora, sem esperar o proximo ciclo
end

local function paintRow(row, data)
  local color, state = GREEN, ""
  if not data.alive then
    color, state = GRAY, "  (sem sinal ha " .. ago(data.age) .. ")"
  elseif data.help then
    color = RED
  elseif data.ownAlert then
    color = YELLOW
  elseif tostring(data.activity) == "parado" then
    local idle = tonumber(data.idle) or 0
    color = idle >= IDLE_RED_S and RED or YELLOW
    state = "  (parado ha " .. ago(idle) .. ")"
  end
  local prefix = data.help and "!! " or ""
  row.top:setText(prefix .. tostring(data.name) .. "  -  " .. tostring(data.activity) .. state)
  row.top:setColor(color)
  if data.help then
    local alertData = data.alert
    local since = math.max(os.time() - (tonumber(alertData.t) or os.time()), 0)
    local times = (tonumber(alertData.count) or 1) > 1 and (" (x" .. alertData.count .. ")") or ""
    row.sub:setText("PRECISA DE AJUDA: " .. tostring(alertData.reason) .. times .. "  |  ha " .. ago(since))
    row.sub:setColor("#FFFFFF")
    row:setBackgroundColor("#FF3B3B45")
  elseif data.ownAlert then
    local alertData = data.alert
    local since = math.max(os.time() - (tonumber(alertData.t) or os.time()), 0)
    local times = (tonumber(alertData.count) or 1) > 1 and (" (x" .. alertData.count .. ")") or ""
    row.sub:setText("Alarme tocou neste cliente: " .. tostring(alertData.reason) .. times .. "  |  ha " .. ago(since))
    row.sub:setColor(YELLOW)
    row:setBackgroundColor("#FFFFFF12")
  elseif data.acking then
    row.sub:setText("Alerta reconhecido: aguardando o cliente confirmar...")
    row.sub:setColor(GRAY)
    row:setBackgroundColor("#FFFFFF12")
  else
    local minutes = tonumber(data.stamina) or 0
    local pos = data.pos and (data.pos.x .. "," .. data.pos.y .. "," .. data.pos.z) or "?"
    row.sub:setText("Lv " .. tostring(data.level or "?") .. "  |  HP " .. tostring(data.hp or "?") .. "%  |  Stam "
      .. math.floor(minutes / 60) .. "h" .. string.format("%02d", minutes % 60) .. "  |  Mortes " .. tostring(data.deaths or 0)
      .. "  |  " .. pos)
    row.sub:setColor(data.alive and WHITE or GRAY)
    row:setBackgroundColor("#FFFFFF12")
  end
  row.ackButton:setVisible(data.help == true or data.ownAlert == true)
  row.goButton:setVisible(data.help == true and data.folder ~= OWN_FOLDER)   -- Ir: so para o cliente que disparou o alarme
  -- progresso da task atual: em quanto esta e quanto falta
  -- parado (CaveBot desligado e sem fila) nao esta fazendo task: o texto some
  local task = type(data.task) == "table" and data.alive and tostring(data.activity) ~= "parado" and data.task or nil
  if task and tonumber(task.goal) and tonumber(task.goal) > 0 then
    local cur, goal = tonumber(task.cur) or 0, tonumber(task.goal)
    local left = math.max(goal - cur, 0)
    row.task:setText("Task: " .. tostring(task.name) .. "  " .. cur .. "/" .. goal .. "  (faltam " .. left .. " - "
      .. math.floor(math.min(cur / goal, 1) * 100) .. "%)")
    row.task:setColor("#7FC8FF")
    row.task:setVisible(true)
    local day = type(task.day) == "table" and task.day or nil
    if day and tonumber(day.max) then
      row.taskDay:setText("Tasks de hoje: " .. (tonumber(day.done) or 0) .. " concluidas  |  faltam " .. (tonumber(day.left) or 0)
        .. " (de " .. day.max .. ")")
      row.taskDay:setColor("#7FC8FF")
      row.taskDay:setVisible(true)
      row:setHeight(78)
    else
      row.taskDay:setVisible(false)
      row:setHeight(62)
    end
  else
    row.task:setVisible(false)
    row.taskDay:setVisible(false)
    row:setHeight(46)
  end
end

local function counts(list)
  local helpers, others = 0, 0
  for _, data in ipairs(list) do
    if data.help then
      helpers = helpers + 1
      if data.folder ~= OWN_FOLDER then others = others + 1 end
    end
  end
  return helpers, others
end

local button   -- botao da aba Macros: mostra quantos precisam de ajuda

refresh = function(list)
  list = list or sorted(readAll())
  local present, online, offline = {}, 0, 0
  -- linhas novas / atualizadas (as existentes sao reaproveitadas: clicar no OK nao se perde numa reconstrucao)
  for index, data in ipairs(list) do
    present[data.folder] = true
    local row = rowsByFolder[data.folder]
    if not row then
      row = setupUI(ROW, rowsPanel)
      rowsByFolder[data.folder] = row
    end
    row.ackButton.onClick = function() askAck(data) end
    row.goButton.onClick = function() askGo(data) end
    paintRow(row, data)
    if rowsPanel:getChildIndex(row) ~= index then rowsPanel:moveChildToIndex(row, index) end
    if data.alive then online = online + 1 else offline = offline + 1 end
  end
  for folder, row in pairs(rowsByFolder) do
    if not present[folder] then
      pcall(function() row:destroy() end)
      rowsByFolder[folder] = nil
    end
  end
  local helpers = counts(list)
  if helpers > 0 then
    local names = {}
    for _, data in ipairs(list) do
      if data.help then names[#names + 1] = tostring(data.name) end
    end
    window.banner:setText("ATENCAO: " .. helpers .. " precisa(m) de ajuda: " .. table.concat(names, ", "))
    window.banner:setColor(RED)
  else
    window.banner:setText("Nenhum cliente precisa de ajuda.")
    window.banner:setColor(GREEN)
  end
  if now >= summaryHold then
    window.summary:setText(online .. " cliente(s) ativo(s)" .. (offline > 0 and (", " .. offline .. " sem sinal") or ""))
    window.summary:setColor(GRAY)
  end
end

local function show()
  refresh()
  window:show()
  window:raise()
  window:focus()
end

button = UI.Button("Multi-cliente", show)

-- lembra a altura escolhida
macro(1000, function()
  if not window:isVisible() then return end
  local height = window:getHeight()
  if type(height) == "number" and height ~= cfg.height then cfg.height = height end
end)

-- vigia (mesmo com o painel fechado): atualiza o botao e abre o painel quando OUTRO cliente passa a precisar de ajuda
local seenAlerts = {}
local lastLabel, lastAlarmed, normalColor = "Multi-cliente", false, nil
local vigiaTicks = 0
macro(500, function()
  vigiaTicks = vigiaTicks + 1
  if not window:isVisible() and vigiaTicks % 2 ~= 0 then return end   -- painel aberto: 0,5 s; fechado: 1 s
  local list = sorted(readAll())
  local helpers, others = counts(list)
  -- so mexe no botao quando algo muda (mexer a cada ciclo fazia o botao piscar junto com o design do bot)
  pcall(function()
    local label = helpers > 0 and ("Multi-cliente  (!" .. helpers .. ")") or "Multi-cliente"
    if label ~= lastLabel then
      lastLabel = label
      button:setText(label)
    end
    local alarmed = helpers > 0
    if alarmed ~= lastAlarmed then
      if alarmed then
        normalColor = button:getColor()      -- cor do design do bot, para voltar a ela depois
        button:setColor(RED)
      elseif normalColor then
        button:setColor(normalColor)
      end
      lastAlarmed = alarmed
    end
  end)
  local fresh = false
  for _, data in ipairs(list) do
    if data.help and data.folder ~= OWN_FOLDER then
      local key = data.folder .. ":" .. tostring(data.alert.first or data.alert.t)
      if not seenAlerts[key] then
        seenAlerts[key] = true
        fresh = true
      end
    end
  end
  if window:isVisible() then
    refresh(list)
  elseif fresh and cfg.auto and others > 0 then
    show()
  end
end)

-- Pedidos de outro cliente (Ir / OK). Dois caminhos que fazem a mesma coisa (o arquivo e apagado ao ler, entao um nao repete o outro):
--  1) macro de 50 ms: REDE DE SEGURANCA, sempre funciona, mas o laco principal do bot so volta depois de ~2x o tempo da passada
--     anterior (ate 1 s) e pode demorar segundos com o bot pesado;
--  2) temporizador proprio do cliente (modules.corelib.scheduleEvent, exposto pelo executor) a cada 40 ms: instantaneo.
--     Se ele nao existir ou falhar, o macro continua cuidando de tudo. O laco para sozinho quando o bot recarrega.
macro(50, handleCommand)
cfg.goMethod = "macro (rede de seguranca)"

do
  local fastSchedule = modules.corelib and modules.corelib.scheduleEvent
  local hasDestroyed = pcall(function() return window:isDestroyed() end)
  if type(fastSchedule) == "function" and hasDestroyed then
    cfg.goMethod = "macro + temporizador proprio"
    cfg.loopError = nil
    -- diagnostico (storage.multiCliente.loopRate): quantas vezes por segundo o laco de 40 ms roda e se a janela do cliente
    -- estava visivel/com foco (mostra se o cliente reduz a velocidade minimizado/atras de outras janelas)
    local ticks, tickSecond, rateMin, rateMax = 0, os.time(), nil, nil
    local function loop()
      local alive, destroyed = pcall(function() return window:isDestroyed() end)
      if not alive or destroyed then return end   -- bot recarregado (ou janela sem o metodo): este laco antigo para
      local ok, err = pcall(function()
        ticks = ticks + 1
        local second = os.time()
        if second ~= tickSecond then
          local rate = math.floor(ticks / math.max(second - tickSecond, 1))
          rateMin = rateMin and math.min(rateMin, rate) or rate
          rateMax = rateMax and math.max(rateMax, rate) or rate
          cfg.loopRate = { min = rateMin, max = rateMax, last = rate, at = second }
          pcall(function()
            cfg.loopRate.visible, cfg.loopRate.focus = g_window.isVisible(), g_window.hasFocus()
          end)
          ticks, tickSecond = 0, second
          if second % 30 == 0 then rateMin, rateMax = nil, nil end
        end
        handleCommand()
      end)
      if not ok then cfg.loopError = tostring(err) end
      fastSchedule(loop, 40)
    end
    fastSchedule(loop, 40)
  end
end
