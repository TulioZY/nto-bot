-- Modo PVP / Modo Farm (dois botoes no topo da aba Main).
--
-- PVP  : os arquivos de farm nao carregam (sem macros, eventos nem paineis deles), e o CaveBot / TargetBot nem sao
--        carregados (a aba Cave fica so com os alarmes). Fica o que ajuda no PVP: Combo, Fugas, Keys, Sense, Time Spell,
--        Buffs, Follow, BugMap, Escadas, summons, HP...
-- Farm : tudo como sempre.
--
-- Trocar para PVP: pausa NA HORA (guarda o estado e desliga CaveBot, TargetBot e os sistemas de farm) e depois reinicia o
-- bot para descarregar os arquivos, so quando for seguro (nenhum outro player na tela, sem alvo player e sem perder vida
-- por 8 s, ou imediatamente quando estiver em protection zone) ou ao clicar de novo no botao PVP ("limpar agora"). Voltar para Farm reinicia (se ja tinha descarregado) e
-- restaura o que estava rodando. Padrao: Farm, entao nada muda ate clicar em PVP.
--
-- Precisa ser o PRIMEIRO arquivo a carregar (00_): os arquivos de farm comecam com
--   if ModoBot and ModoBot.pvp then return end

ModoBot = ModoBot or {}
local M = ModoBot
if M.ready then return end
M.ready = true

storage.modoBot = type(storage.modoBot) == "table" and storage.modoBot or {}
local cfg = storage.modoBot
M.pvp = cfg.mode == "pvp"          -- o que foi carregado nesta sessao
local SAFE_MS = 8000

local function try(name, fn)
  local ok, err = pcall(fn)
  if not ok then warn("[Modo] " .. name .. ": " .. tostring(err)) end
  return ok
end

-- CaveBot "vazio" para quem pergunta se ele esta ligado (so PVP; chamado por finndev/cavebot.lua no lugar de carregar o CaveBot)
function M.installStubs()
  CaveBot = CaveBot or {}
  local function no() end
  local function off() return false end
  local function on() return true end
  CaveBot.isOn, CaveBot.isOff = off, on
  CaveBot.setOn, CaveBot.setOff, CaveBot.delay, CaveBot.resetWalking = no, no, no, no
  CaveBot.gotoLabel, CaveBot.setCurrentProfile = off, no
  CaveBot.getCurrentProfile = function() return "" end
  CaveBot.walkTo = off
  CaveBot.isUnsticking = off
  -- TargetBot: "objeto vazio". Qualquer campo devolve ele mesmo, chamar nao faz nada, atribuir e ignorado e nao tem
  -- itens (pairs/ipairs vazios). Assim um arquivo que use TargetBot ao carregar (ex.: creature_priority.lua solto na raiz
  -- de uma pasta antiga) nao da erro no modo PVP.
  if TargetBot == nil then
    local empty = {}
    setmetatable(empty, {
      __index = function(_, key) if type(key) == "number" then return nil end return empty end,
      __newindex = function() end,
      __call = function() return nil end,
    })
    TargetBot = empty
  end
end

-- ---------------------------------------------------------------- estado do farm
local function snapshot()
  local s = { at = os.time() }
  try("estado do CaveBot", function()
    s.cavebotOn = CaveBot.isOn()
    s.profile = tostring(CaveBot.getCurrentProfile() or "")
    local list = CaveBot.actionList
    local focused = list and list:getFocusedChild()
    if focused then s.index = list:getChildIndex(focused) end
  end)
  try("estado do TargetBot", function() s.targetOn = TargetBot.isOn() end)
  try("summons", function() if SummonsSwitch then s.summons = SummonsSwitch.isOn() end end)
  try("looting", function() if LootingSwitch then s.looting = LootingSwitch.isOn() end end)
  try("fila", function()
    if FilaDiaria and FilaDiaria.running() then s.fila = FilaDiaria.index() end
  end)
  try("zoltan", function() if ZoltanTask and ZoltanTask.isRunning() then s.zoltan = true end end)
  try("passe", function() if BPTask and BPTask.isRunning and BPTask.isRunning() then s.bp = true end end)
  try("hagoromo", function() if HagoromoAuto and HagoromoAuto.isRunning and HagoromoAuto.isRunning() then s.hagoromo = true end end)
  try("dungeons", function() if AutoDungeon and AutoDungeon.isActive and AutoDungeon.isActive() then s.dungeon = true end end)
  cfg.snapshot = s
end

local function pauseFarm()
  try("fila", function() if FilaDiaria and FilaDiaria.running() then FilaDiaria.stop() end end)
  try("zoltan", function() if ZoltanTask and ZoltanTask.isRunning() then ZoltanTask.stop() end end)
  try("passe", function() if BPTask and BPTask.isRunning and BPTask.isRunning() then BPTask.stop() end end)
  try("hagoromo", function() if HagoromoAuto and HagoromoAuto.isRunning and HagoromoAuto.isRunning() then HagoromoAuto.stop() end end)
  try("dungeons", function() if AutoDungeon and AutoDungeon.isActive and AutoDungeon.isActive() then AutoDungeon.stop() end end)
  try("saida da cave", function() if SaidaCave and SaidaCave.running and SaidaCave.running() then SaidaCave.stop() end end)
  try("CaveBot", function() CaveBot.setOff() end)
  try("TargetBot", function() TargetBot.setOff() end)
  try("alvo", function() if g_game.isAttacking() then g_game.cancelAttackAndFollow() end end)
end

local function restoreFarm()
  local s = cfg.snapshot
  cfg.restore = false
  if type(s) ~= "table" then return end
  try("summons", function() if s.summons ~= nil and SummonsSwitch then SummonsSwitch.set(s.summons) end end)
  try("looting", function() if s.looting ~= nil and LootingSwitch then LootingSwitch.set(s.looting) end end)
  local started = false
  if s.fila then
    started = try("fila", function() FilaDiaria.resume(s.fila) end)
  elseif s.zoltan then
    started = try("zoltan", function() ZoltanTask.start() end)
  elseif s.bp then
    started = try("passe", function() BPTask.start() end)
  elseif s.hagoromo then
    started = try("hagoromo", function() HagoromoAuto.start() end)
  elseif s.dungeon then
    started = try("dungeons", function() AutoDungeon.state = nil AutoDungeon.start_button() end)
  end
  if not started then
    -- CaveBot solto: mesma rota, no mesmo waypoint (a rota retoma pelo ponto mais proximo se o personagem se afastou)
    try("CaveBot", function()
      if s.profile and s.profile ~= "" and tostring(CaveBot.getCurrentProfile() or "") ~= s.profile then
        CaveBot.setCurrentProfile(s.profile)
      end
      local list = CaveBot.actionList
      if s.index and list and list:getChildByIndex(s.index) then list:focusChild(list:getChildByIndex(s.index)) end
      if s.cavebotOn then CaveBot.setOn() end
    end)
    try("TargetBot", function() if s.targetOn then TargetBot.setOn() end end)
  end
  warn("[Modo] farm restaurado" .. (s.fila and (" (fila, passo " .. s.fila .. ")") or "") .. ".")
end

-- ---------------------------------------------------------------- reinicio seguro
local dangerAt, lastHp, lastNotice, pzSince = -SAFE_MS, nil, 0, nil
local PZ_SAFE_MS = 1000
local function danger()
  local hp = player:getHealthPercent()
  -- em protection zone ninguem pode atacar: com players na tela tambem e seguro (depois de 1 s la dentro)
  if isInPz() then
    pzSince = pzSince or now
    lastHp = hp
    if now - pzSince >= PZ_SAFE_MS then dangerAt = -SAFE_MS return false end
    return true, "entrando na protection zone"
  end
  pzSince = nil
  if lastHp and hp < lastHp then dangerAt = now end
  lastHp = hp
  local attacked = g_game.getAttackingCreature()
  if attacked and attacked:isPlayer() then return true, "voce esta atacando um player" end
  for _, creature in ipairs(getSpectators()) do
    if creature:isPlayer() and not creature:isLocalPlayer() then
      local ok, friend = pcall(isFriend, creature)
      if not (ok and friend == true) then
        local named, name = pcall(function() return creature:getName() end)
        return true, "player na tela" .. (named and (": " .. tostring(name)) or "")
      end
    end
  end
  return false
end

local buttons = {}
local paint

local function watch()
  if cfg.mode ~= "pvp" or M.pvp then M.watching = false return end
  local ok, bad, reason = pcall(danger)
  if not ok then reason = "erro ao checar: " .. tostring(bad) bad = true end
  if bad then dangerAt = now end
  if not (now - dangerAt >= SAFE_MS) and now - lastNotice >= 20000 then
    lastNotice = now
    warn("[Modo] aguardando para reiniciar o bot: " .. (reason or "vida caiu ha pouco") .. ". Reinicia sozinho quando ficar " ..
      (SAFE_MS / 1000) .. " s sem player na tela; ou clique em PVP de novo para reiniciar agora.")
  end
  if now - dangerAt >= SAFE_MS then
    M.watching = false
    warn("[Modo] seguro: reiniciando o bot para o modo PVP.")
    reload()
    return
  end
  schedule(500, watch)
end

-- ---------------------------------------------------------------- troca de modo
function M.toPvp()
  if M.pvp then return end
  if cfg.mode == "pvp" then            -- ja pausou: segundo clique = limpar agora
    warn("[Modo] limpando agora (reiniciando o bot).")
    reload()
    return
  end
  snapshot()
  cfg.mode = "pvp"
  pauseFarm()
  warn("[Modo] PVP: farm pausado e estado guardado. O bot reinicia quando for seguro (ou clique em PVP de novo).")
  dangerAt, lastNotice = -SAFE_MS, 0
  if not M.watching then M.watching = true schedule(500, watch) end
  paint()
end

function M.toFarm()
  if cfg.mode ~= "pvp" then return end
  cfg.mode = "farm"
  cfg.restore = true
  if M.pvp then                        -- os arquivos de farm nao estao carregados: reinicia e restaura ao subir
    warn("[Modo] Farm: reiniciando o bot.")
    reload()
    return
  end
  restoreFarm()                        -- so estava pausado: restaura na hora
  paint()
end

function M.mode() return M.pvp and "pvp" or (cfg.mode == "pvp" and "pvp (pausado)" or "farm") end

-- ---------------------------------------------------------------- botoes
local row = setupUI([[
Panel
  height: 22

  Button
    id: designModoPvp
    anchors.top: parent.top
    anchors.bottom: parent.bottom
    anchors.left: parent.left
    anchors.right: parent.horizontalCenter
    margin-right: 2
    text: MODO PVP
    font: verdana-11px-rounded
    image-source:
    background-color: #00000066

  Button
    id: designModoFarm
    anchors.top: parent.top
    anchors.bottom: parent.bottom
    anchors.left: parent.horizontalCenter
    anchors.right: parent.right
    margin-left: 2
    text: MODO FARM
    font: verdana-11px-rounded
    image-source:
    background-color: #00000066
]])

-- ids "design..." sao ignorados pelo zz_Design (que repinta todo botao com a cor do bot a cada 200 ms):
-- aqui o ativo fica na cor do bot (corText) e o inativo em branco.
local function activeColor()
  return (storage.botDesign and storage.botDesign.color) or corText or "#F072DC"
end
paint = function()
  local mode = cfg.mode == "pvp" and "pvp" or "farm"
  local waiting = mode == "pvp" and not M.pvp        -- pausado, ainda nao reiniciou
  local active = activeColor()
  M.painted = active
  local pvp, farm = row.designModoPvp, row.designModoFarm
  pvp:setText(waiting and "PVP: limpar agora" or "MODO PVP")
  pvp:setColor(mode == "pvp" and active or "#FFFFFF")
  farm:setText("MODO FARM")
  farm:setColor(mode == "farm" and active or "#FFFFFF")
end

-- a cor do bot so existe depois do C_Loader (este arquivo carrega antes) e o jogador pode trocar no Design: repinta quando mudar
macro(500, function()
  if M.painted ~= activeColor() then try("pintar botoes", paint) end
end)

row.designModoPvp.onClick = function() M.toPvp() paint() end
row.designModoFarm.onClick = function() M.toFarm() paint() end
try("pintar botoes", paint)

-- ao subir em modo Farm depois de um PVP: restaura o que estava rodando (espera os sistemas carregarem)
if not M.pvp and cfg.restore then
  schedule(6000, function() try("restaurar", restoreFarm) paint() end)
end
-- reiniciou no meio da espera (ex.: o proprio bot recarregou): continua vigiando
if cfg.mode == "pvp" and not M.pvp then
  M.watching = true
  schedule(3000, watch)
end
