-- Funcoes para cavebots automaticos de farm/tasks.
-- Uso na rota (acao function):
--   return AutoFarm.bless(retries)
-- Se o NPC nao estiver por perto (relog no meio da rota), a funcao so segue a rota.
-- Com o NPC presente, uma falha desliga o CaveBot, toca alarme e fica no mesmo ponto.

AutoFarm = { states = {} }

local RANGE = 3           -- distancia maxima do NPC
local SKIP_MS = 1500      -- sem o NPC por perto, segue a rota
local OPEN_MS = 4000      -- esperando a janela
local TRIES = 3           -- quantas vezes tenta abrir a janela
local BUY_MS = 1000       -- janela carregada antes de comprar
local RESULT_MS = 3000    -- servidor responder antes de fechar
local REOPEN_MS = 1500    -- intervalo antes de falar de novo
local STALE_MS = 3000     -- sem chamadas: CaveBot pausado

local function fail(key, reason)
  AutoFarm.states[key] = nil
  warn('[Auto Farm] ' .. reason .. ' CaveBot desligado; a rota ficou neste ponto.')
  pcall(playSound, '/sounds/alarm.ogg')
  CaveBot.setOff()
  return 'retry'
end

local function findNpc(part)
  local origin = player:getPosition()
  for _, creature in ipairs(getSpectators()) do
    local position = creature:getPosition()
    if creature:isNpc() and creature:getName():lower():find(part, 1, true) and position
        and position.z == origin.z
        and math.max(math.abs(position.x - origin.x), math.abs(position.y - origin.y)) <= RANGE then
      return creature
    end
  end
  return nil
end

local function go(state, phase)
  state.phase, state.since = phase, now
end

local function getState(key, retries)
  local state = AutoFarm.states[key]
  if not state or retries == 0 or now - state.last > STALE_MS then
    state = { tries = 0, sent = false, last = now }
    go(state, 'find')
    AutoFarm.states[key] = state
  end
  state.last = now
  return state
end

------------------------------------------ BLESS (SAKURA) ------------------------------------------
-- Sem a Sakura por perto nao ha o que conferir: a rota continua.
-- O estado da janela da Sakura e legivel: confere se ja tem bless, se ha gold bar
-- suficiente e, depois de comprar, abre de novo para confirmar.
local function sakuraModule()
  local ok, m = pcall(function() return modules.game_npc end)
  if ok and m and type(m.sakura) == 'table' and type(m.sakuraAct) == 'function'
      and type(m.sakuraClose) == 'function' then
    return m
  end
  return nil
end

function AutoFarm.bless(retries)
  local state = getState('bless', retries)
  CaveBot.delay(200)

  if not findNpc('sakura') then
    -- pequena espera para as criaturas carregarem
    if state.missingSince == nil then state.missingSince = now end
    if now - state.missingSince >= SKIP_MS then
      AutoFarm.states.bless = nil
      info('[Auto Farm] Sakura nao esta por perto; seguindo sem conferir a bless.')
      return true
    end
    return 'retry'
  end
  state.missingSince = nil

  local m = sakuraModule()
  if not m then return fail('bless', 'Funcoes da Sakura nao acessiveis.') end

  if state.phase == 'find' then
    local npc = findNpc('sakura')
    if npc then
      state.tries = state.tries + 1
      state.oldData, state.saidBless = m.sakura.data, false   -- so vale resposta NOVA
      NPC.say('hi ' .. npc:getName())
      go(state, 'open')
    end

  elseif state.phase == 'open' then
    local data = m.sakura.data
    if m.sakura.active == true and type(data) == 'table' and data ~= state.oldData then
      state.tries = 0
      if data.blessed then
        info('[Auto Farm] bless ' .. (state.sent and 'comprada e confirmada.' or 'ja ativa.'))
        m.sakuraClose()
        go(state, 'done')
      elseif state.sent then
        return fail('bless', 'Comprei a bless mas ela nao consta como ativa.')
      elseif (tonumber(data.haveGoldBars) or 0) < (tonumber(data.cost) or 20) then
        return fail('bless', 'Gold bar insuficiente para a bless: tem ' .. (tonumber(data.haveGoldBars) or 0)
          .. ', precisa de ' .. (tonumber(data.cost) or 20) .. '.')
      else
        go(state, 'buy')
      end
    elseif now - state.since > OPEN_MS then
      if not state.saidBless then
        state.saidBless = true     -- caso a janela so abra com a palavra
        NPC.say('bless')
        go(state, 'open')
      elseif state.tries >= TRIES then
        return fail('bless', 'A janela da Sakura nao abriu.')
      else
        NPC.say('bye')
        go(state, 'reopen')
      end
    end

  elseif state.phase == 'buy' then
    if now - state.since >= BUY_MS then
      if m.sakura.active ~= true then
        return fail('bless', 'A janela da Sakura fechou antes da compra.')
      end
      state.sent = true            -- marcado antes: no maximo uma compra por visita
      m.sakuraAct('bless')
      go(state, 'result')
    end

  elseif state.phase == 'result' then
    if now - state.since >= RESULT_MS then
      m.sakuraClose()
      go(state, 'reopen')
    end

  elseif state.phase == 'reopen' then
    if now - state.since >= REOPEN_MS then go(state, 'find') end

  elseif state.phase == 'done' then
    if now - state.since >= REOPEN_MS then
      AutoFarm.states.bless = nil
      return true
    end
  end
  return 'retry'
end
