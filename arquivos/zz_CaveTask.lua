-- Auto Task Hagoromo: painel (botao na aba Macros) e ciclo da rota HagoromoRouninWaraji.
-- Pega a task de Rounin Waraji, caca ate completar, sai da cave pelo caminho curto, confere no Hagoromo e
-- repete ate o limite do dia informado pelo servidor (3, ou mais com o passe).
-- Usa HagoromoTask (autoHagoromo.lua), SaidaCave e FarmRoute. Nunca cancela task nem compra nada.

local MOB = "Rounin Waraji"
local PROFILE = "HagoromoRouninWaraji"
local ROUTE = PROFILE:lower()
local RETRY_MS = 5000        -- espera entre tentativas de iniciar a saida
local MIN_KILLS = 5          -- abates antes de estimar o ritmo
local MIN_HUNT_MS = 60000    -- tempo de caca antes de estimar o ritmo

local lastTry = 0
local lastCount = nil        -- ultima contagem vista (para somar os abates do dia)
local idaStart, voltaStart = nil, nil
local lastTick = now
local stats                  -- storage.hagoromoPainel

local function today()
  local ok, day = pcall(function() return os.date("%Y-%m-%d") end)
  return ok and day or "?"
end

local function loadStats()
  stats = storage.hagoromoPainel
  if type(stats) ~= "table" or stats.day ~= today() then
    local old = type(stats) == "table" and stats or {}
    -- novo dia: zera abates e tempo de caca, mantem os tempos de viagem ja medidos
    stats = { day = today(), kills = 0, huntMs = 0, ida = old.ida, volta = old.volta }
    storage.hagoromoPainel = stats
  end
end
loadStats()

local function counting()
  local task = storage.hagoromo
  if not task or task.mob ~= MOB:lower() then return nil end
  return math.min(task.base + task.kills, task.total), task.total
end

local function done()
  local count, total = counting()
  if not count then return true end   -- sem task conhecida: confere no NPC
  return count >= total
end

local function onRoute()
  return tostring(CaveBot.getCurrentProfile() or ""):lower() == ROUTE
end

-- trecho da rota em que o CaveBot esta, pelo ultimo label conhecido antes do waypoint atual
local SECTIONS = { inicio = "preparando", hospital = "hospital / bless", viagem = "conferindo stamina",
  hagoromo = "no Hagoromo", farmnpc1 = "indo para a cave", hunt = "cacando", voltar = "voltando",
  descanso = "descansando", kamui = "saindo do Kamui" }

local function section()
  if not onRoute() then return nil end
  local list = CaveBot.actionList
  local focused = list and list:getFocusedChild()
  if not focused then return nil end
  local current = "inicio"
  for _, child in ipairs(list:getChildren()) do
    if child.action == "label" then
      local name = tostring(child.value):lower()
      if SECTIONS[name] then current = name end
    end
    if child == focused then return current end
  end
  return nil
end

HagoromoAuto = {}

local function stopRoute()
  CaveBot.gotoLabel("inicio")   -- ao religar, recomeca do inicio
  CaveBot.setOff()
end

-- no Hagoromo: aceita ou confirma a task; no limite do dia encerra a rota sem alarme de falha
function HagoromoAuto.visit(retries)
  TargetBot.setOff()
  local finished = false
  local result = HagoromoTask.accept(MOB, retries, function(view)
    finished = true
    storage.hagoromo = nil
    stats.finished = true
    warn("[Hagoromo] tasks do dia concluidas (" .. view.used .. "/" .. view.max .. "). CaveBot desligado.")
    pcall(playSound, "/sounds/alarm.ogg")
    return true
  end)
  if finished then
    stopRoute()
    return true
  end
  if result == true then
    if not counting() then
      warn("[Hagoromo] nao consegui iniciar a contagem da task. CaveBot desligado.")
      pcall(playSound, "/sounds/alarm.ogg")
      CaveBot.setOff()
      return "retry"
    end
    if voltaStart then stats.volta, voltaStart = now - voltaStart, nil end
    stats.finished = nil
    idaStart = now
    TargetBot.setOn()
  end
  return result
end

function HagoromoAuto.start()
  if not TargetBot or not CaveBot then return end
  CaveBot.setCurrentProfile(PROFILE)
  CaveBot.gotoLabel("inicio")
end

function HagoromoAuto.stop()
  SaidaCave.stop()
  CaveBot.setOff()
end

macro(500, function()
  loadStats()
  local elapsed = math.min(now - lastTick, 2000)
  lastTick = now
  local count = counting()
  if count and lastCount and count > lastCount then stats.kills = stats.kills + count - lastCount end
  lastCount = count

  if CaveBot.isOff() or not onRoute() then return end
  local where = section()
  if where == "hunt" then
    if idaStart then stats.ida, idaStart = now - idaStart, nil end
    if not done() then stats.huntMs = stats.huntMs + elapsed end
  end

  if SaidaCave.running() or (VigiaEscada and VigiaEscada.recovering()) then return end
  if where ~= "hunt" or not done() or now - lastTry < RETRY_MS then return end
  lastTry = now
  voltaStart = voltaStart or now
  warn("[Hagoromo] task completa: voltando para o Hagoromo.")
  SaidaCave.start()
end)

-- ---------------------------------------------------------------- painel
local function duration(ms)
  if not ms then return "--" end
  local minutes = math.floor(ms / 60000 + 0.5)
  if minutes < 1 then return "menos de 1min" end
  if minutes < 60 then return minutes .. "min" end
  return math.floor(minutes / 60) .. "h " .. string.format("%02d", minutes % 60) .. "min"
end

-- abates por milissegundo de caca; nil enquanto ha pouco dado
local function rate()
  if stats.kills < MIN_KILLS or stats.huntMs < MIN_HUNT_MS then return nil end
  return stats.kills / stats.huntMs
end

-- tempo para terminar a task atual e todas as do dia (nil = ainda sem dados)
local function estimate()
  local speed, count, total = rate(), counting()
  local view = HagoromoTask.lastView and HagoromoTask.lastView() or stats.view
  if not speed or not count then return nil, nil end
  local where = section()
  local current = (total - count) / speed
  if where ~= "hunt" and where ~= "voltar" and count < total then current = current + (stats.ida or 0) end
  if not view then return current, nil end
  local left = math.max(view.max - view.used, 0)
  local travel = (stats.ida or 0) + (stats.volta or 0)
  return current, current + (stats.volta or 0) + left * (travel + total / speed)
end

local function rows()
  local view = HagoromoTask.lastView and HagoromoTask.lastView()
  if view then stats.view = { used = view.used, max = view.max, passe = view.passe } end
  view = stats.view
  local count, total = counting()
  local where = section()
  local state = "parado"
  if stats.finished then state = "tasks do dia concluidas"
  elseif not CaveBot.isOff() and onRoute() then
    state = SaidaCave.running() and "saindo da cave" or SECTIONS[where] or "rodando"
  end
  local speed = rate()
  local current, all = estimate()
  local completed = view and (view.used - ((count and count < total) and 1 or 0)) or nil
  local minutes = stamina()
  return {
    state = "Estado: " .. state,
    task = view and ("Task: " .. view.used .. " de " .. view.max .. " (" .. math.max(completed, 0) .. " concluidas)")
      or "Task: fale com o Hagoromo",
    left = "Faltam pegar: " .. (view and math.max(view.max - view.used, 0) or "--"),
    passe = "Passe: " .. (view and view.passe ~= nil and (view.passe and "ativo" or "inativo") or "--"),
    kills = count and ("Abates: " .. count .. " / " .. total .. " (faltam " .. (total - count) .. ")") or "Abates: --",
    day = "Abates hoje: " .. stats.kills,
    speed = "Ritmo: " .. (speed and (math.floor(speed * 3600000 + 0.5) .. " por hora") or "medindo..."),
    eta = "Termina esta task: " .. (count and count >= total and "completa" or duration(current)),
    etaDay = "Termina o dia: " .. duration(all),
    travel = "Ida: " .. duration(stats.ida) .. "  |  Volta: " .. duration(stats.volta),
    stamina = "Stamina: " .. math.floor(minutes / 60) .. "h " .. string.format("%02d", minutes % 60) .. "min (descansa < 20h)",
  }
end

-- cores: verde = bom / andando, amarelo = atencao, vermelho = parado / baixo, azul = estimativas
local GREEN, YELLOW, RED, BLUE, ORANGE, WHITE, GRAY = "#5CFF7A", "#FFD75E", "#FF6B6B", "#6FD6FF",
  "#FFA23A", "#FFFFFF", "#A8A8A8"

local function colors()
  local count, total = counting()
  local minutes = stamina()
  local view = stats.view
  local running = not CaveBot.isOff() and onRoute()
  local state = RED
  if stats.finished then state = GREEN
  elseif running then
    state = (section() == "hunt" and not SaidaCave.running()) and GREEN or YELLOW
  end
  local kills = WHITE
  if count then kills = count >= total and GREEN or YELLOW end
  return {
    state = state,
    task = ORANGE,
    left = (view and view.max <= view.used) and GREEN or ORANGE,
    passe = (view and view.passe) and GREEN or GRAY,
    kills = kills,
    day = WHITE,
    speed = WHITE,
    eta = (count and count >= total) and GREEN or BLUE,
    etaDay = BLUE,
    travel = GRAY,
    stamina = minutes < 1200 and RED or (minutes < 1320 and YELLOW or GREEN),   -- avisa 2h antes de descansar
  }
end

local ROWS = { "state", "task", "left", "passe", "kills", "day", "speed", "eta", "etaDay", "travel", "stamina" }

local layout = [[
UIWindow
  size: 280 280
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
    text: ~~ AUTO HAGOROMO ~~
    color: ]] .. corText .. "\n"
for _, id in ipairs(ROWS) do
  layout = layout .. "\n  Label\n    id: " .. id .. "\n    anchors.top: prev.bottom\n    anchors.left: parent.left\n"
    .. "    anchors.right: parent.right\n    margin-top: " .. (id == "state" and 8 or 3)
    .. "\n    font: verdana-11px-rounded\n    color: #FFFFFF\n"
end
layout = layout .. [[

  Button
    id: startButton
    text: Iniciar
    anchors.bottom: closeButton.top
    anchors.horizontalCenter: parent.horizontalCenter
    margin-bottom: 4
    width: 140

  Button
    id: closeButton
    text: Fechar
    anchors.bottom: parent.bottom
    anchors.horizontalCenter: parent.horizontalCenter
    width: 80
]]

local window = setupUI(layout, g_ui.getRootWidget())
window:breakAnchors()
window:setPosition(storage.hagoromoPos or { x = 90, y = 130 })
window:hide()
window.onDragLeave = function(widget)
  storage.hagoromoPos = widget:getPosition()
  return true
end

local function update()
  for id, text in pairs(rows()) do window[id]:setText(text) end
  for id, color in pairs(colors()) do window[id]:setColor(color) end
  local running = not CaveBot.isOff() and onRoute()
  window.startButton:setText(running and "Parar" or "Iniciar")
  window.startButton:setColor(running and RED or GREEN)
end

window.startButton.onClick = function()
  if not CaveBot.isOff() and onRoute() then HagoromoAuto.stop() else HagoromoAuto.start() end
  update()
end
window.closeButton.onClick = function() window:hide() end

macro(1000, function()
  if window:isVisible() then update() end
end)

-- aba Macros, logo abaixo do "Battle Pass Tasks" (este arquivo carrega em seguida ao dele)
setDefaultTab("Macros")
UI.Button("Auto Hagoromo", function()
  update()
  window:show()
  window:raise()
  window:focus()
end)
