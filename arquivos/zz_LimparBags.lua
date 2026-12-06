-- Limpar bags de dungeon: junta os itens que valem a pena numa bag e joga o resto fora (no chao).
-- Fica no painel EXTRAS (abre pelo botao Extras da aba Macros). So roda quando voce clica no botao (clicar de novo para). Procura nas bolsas abertas as bags 2866, abre cada uma,
-- passa os itens da lista KEEP para a bag de destino (ID que voce digita) e dropa o resto, depois dropa a bag vazia.
-- Bags/recipientes DENTRO das bags 2866 nao sao mexidos (podem ter itens bons): ficam la e aparecem no aviso final.
setDefaultTab("User")
local host = extrasWindow and extrasWindow.content and extrasWindow.content.left   -- painel EXTRAS (se nao existir, fica na aba)

local accent = corText or "#F072DC"
local SOURCE_ID = 2866
local KEEP = { [3043] = true, [11821] = true, [6499] = true, [9365] = true, [107] = true, [3027] = true, [10657] = true }
local STEP_MS = 350      -- espera entre uma jogada e outra
local STALL_MAX = 10     -- jogadas seguidas sem nada mudar: para

storage.limpaBag = storage.limpaBag or {}
local cfg = storage.limpaBag

UI.Separator(host)
local title = UI.Label("~~ Limpar bags de dungeon ~~", host)
title:setColor(accent)
UI.Label("ID da bag de destino:", host)
UI.TextEdit(tostring(cfg.destino or ""), function(widget, text)
  cfg.destino = text
end, host)

local button = setupUI([[
BotSwitch
  height: 20
  margin-top: 2
  text: LIMPAR BAGS 2866
  text-align: center
  font: verdana-11px-rounded
  image-source:
  background-color: #00000066
  $on:
    color: ]] .. accent .. [[

  $!on:
    color: #FFFFFF
]], host)
local status = UI.Label("Parado", host)
status:setColor("#FFFFFF")

local running, waitTill, openTries = false, 0, 0
local emptySince, openedAt = nil, 0   -- bag so e dada como vazia depois de ficar vazia por um tempo (evita ler a janela antes de carregar)
local openedBag = nil   -- o item da bag 2866 como aparece na bolsa (e ele que se move; o da janela aberta nao tem posicao)
local kept, dropped, stall, lastSig = 0, 0, 0, 0, nil

local function say_(text) status:setText(text) end

local function stop(text)
  running = false
  button:setOn(false)
  say_(text)
end

local function destId()
  local id = tonumber((tostring(cfg.destino or ""):gsub("%s", "")))
  if id and id > 0 and id ~= SOURCE_ID then return id end
  return nil
end

local function amount(item)
  if item:isStackable() then return math.max(item:getCount(), 1) end
  return 1
end

-- containers abertos; os "de origem" sao as janelas das bags 2866 que a macro abriu
local function openContainers()
  local list = {}
  for _, container in pairs(g_game.getContainers()) do list[#list + 1] = container end
  return list
end

local function containerId(container)
  local item = container:getContainerItem()
  return item and item:getId() or 0
end

local function findDest(did, exclude)
  for _, container in ipairs(openContainers()) do
    if containerId(container) == did then return container end
  end
  -- nao aberta ainda: procura o item dentro das bolsas abertas
  for _, container in ipairs(openContainers()) do
    if containerId(container) ~= SOURCE_ID then
      for _, item in ipairs(container:getItems()) do
        if item:getId() == did then return nil, item end
      end
    end
  end
  return nil, nil
end

local function moveKeep(item, dest)
  if item:isStackable() then
    for slot, other in ipairs(dest:getItems()) do
      if other:getId() == item:getId() and other:getCount() < 100 then
        g_game.move(item, dest:getSlotPosition(slot - 1), amount(item))
        return true
      end
    end
  end
  if dest:getItemsCount() >= dest:getCapacity() then return false end
  g_game.move(item, dest:getSlotPosition(dest:getItemsCount()), amount(item))
  return true
end

-- sqm de descarte: a 2 sqm do personagem (nao fica no sqm dele, assim a janela da bag aberta fecha). Escolhe qualquer
-- lado livre; fica com o mesmo sqm enquanto ele continuar valido.
local dropTile = nil
local RING = { {2,0}, {-2,0}, {0,2}, {0,-2}, {2,2}, {-2,-2}, {2,-2}, {-2,2},
               {2,1}, {2,-1}, {-2,1}, {-2,-1}, {1,2}, {-1,2}, {1,-2}, {-1,-2} }
local function usable(pos)
  local tile = g_map.getTile(pos)
  if not tile or not tile:isWalkable() then return false end
  local okShoot, shoot = pcall(function() return tile:canShoot() end)
  return not okShoot or shoot ~= false
end
local function dropPos()
  local me = player:getPosition()
  if dropTile and dropTile.z == me.z and math.max(math.abs(dropTile.x - me.x), math.abs(dropTile.y - me.y)) == 2
     and usable(dropTile) then
    return dropTile
  end
  for _, d in ipairs(RING) do
    local pos = { x = me.x + d[1], y = me.y + d[2], z = me.z }
    if usable(pos) then dropTile = pos return pos end
  end
  return nil
end

local function step()
  local did = destId()
  if not did then return stop("Digite o ID da bag de destino (diferente de 2866)") end

  local dest, destItem = findDest(did)
  if not dest then
    if not destItem then return stop("Bag de destino (" .. did .. ") nao encontrada nas bolsas abertas") end
    g_game.open(destItem)           -- janela nova
    waitTill = now + 600
    return
  end

  -- 1) alguma bag 2866 aberta? esvazia
  for _, container in ipairs(openContainers()) do
    if containerId(container) == SOURCE_ID and container ~= dest then
      openTries = 0
      local items = container:getItems()
      local work = nil
      for _, item in ipairs(items) do
        if not item:isContainer() then work = item break end
      end
      if work then
        emptySince = nil
        local sig = #items .. ":" .. dest:getItemsCount()
        stall = (sig == lastSig) and (stall + 1) or 0
        lastSig = sig
        if stall >= STALL_MAX then return stop("Travou (bag destino cheia ou item preso). Veja as bolsas.") end
        if KEEP[work:getId()] then
          if not moveKeep(work, dest) then return stop("Bag de destino cheia") end
          kept = kept + amount(work)
        else
          local where = dropPos()
          if not where then return stop("Sem sqm livre a 2 sqm para jogar os itens") end
          g_game.move(work, where, amount(work))
          dropped = dropped + amount(work)
        end
        waitTill = now + STEP_MS
        say_("Mantidos " .. kept .. " | jogados fora " .. dropped)
        return
      end
      -- so sobraram recipientes dentro da bag: nao mexe (podem ter itens bons); para para voce olhar
      if #items > 0 then
        emptySince = nil
        return stop("Parei: a bag 2866 aberta tem recipiente dentro. Confira e rode de novo")
      end
      -- parece vazia: confirma por ~1,5 s (a janela pode ainda nao ter carregado o conteudo)
      if not emptySince then emptySince = now end
      if now - emptySince < 1500 or now - openedAt < 2000 then
        waitTill = now + 250
        return
      end
      -- vazia mesmo: dropa a propria bag (fecha sozinha)
      stall = stall + 1
      if stall >= STALL_MAX then return stop("Travou ao jogar a bag vazia fora") end
      if not openedBag then return stop("Nao achei a bag vazia para jogar fora; jogue-a a mao") end
      local where = dropPos()
      if not where then return stop("Sem sqm livre a 2 sqm para jogar a bag") end
      g_game.move(openedBag, where, 1)
      emptySince = nil
      waitTill = now + STEP_MS
      return
    end
  end

  -- 2) nenhuma bag aberta: abre a proxima bag 2866 que estiver dentro de uma bolsa aberta
  for _, container in ipairs(openContainers()) do
    if containerId(container) ~= SOURCE_ID and container ~= dest then
      for _, item in ipairs(container:getItems()) do
        if item:getId() == SOURCE_ID then
          openTries = openTries + 1
          if openTries > 4 then return stop("Nao consegui abrir uma bag 2866") end
          g_game.open(item)         -- janela nova (nao troca a bolsa)
          openedBag, openedAt, emptySince = item, now, nil
          stall = 0
          waitTill = now + 600
          lastSig = nil
          return
        end
      end
    end
  end

  stop("Pronto: " .. kept .. " mantidos, " .. dropped .. " jogados fora")
end

button.onClick = function()
  if running then return stop("Parado") end
  if not destId() then return say_("Digite o ID da bag de destino (diferente de 2866)") end
  running, kept, dropped, stall, lastSig, waitTill, openTries = true, 0, 0, 0, nil, 0, 0
  button:setOn(true)
  say_("Limpando...")
end

macro(100, function()
  if not running or now < waitTill then return end
  local ok, err = pcall(step)
  if not ok then stop("Erro: " .. tostring(err)) end
end)
