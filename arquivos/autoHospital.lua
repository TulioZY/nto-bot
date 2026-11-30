-- Hospital de outras cidades. Se o personagem APARECE (morte ou relog) num desses pontos com o
-- CaveBot ligado, troca para HOSPITAL_<cidade>: caminho ate a bless, Minoru, viagem para
-- Konoha e volta ao cavebot que estava rodando. O hospital de Konoha continua como era.
-- As rotas HOSPITAL_<cidade> usam: AutoHospital.bless / arrived / finish.

local CITIES = {   -- onde o personagem aparece em cada cidade (1o waypoint da rota)
  Amegakure = { x = 971, y = 1427, z = 4 },
  Iwagakure = { x = 1874, y = 1254, z = 6 },
  Kirigakure = { x = 1139, y = 1178, z = 7 },
  Kumogakure = { x = 2335, y = 1445, z = 2 },
  Sunagakure = { x = 659, y = 1120, z = 6 },
}
local SPAWN_RANGE = 3    -- ao surgir (morte / relog)
local START_RANGE = 10   -- ao ligar o CaveBot dentro do hospital
local KONOHA = { x = 1025, y = 906, z = 7 }   -- chegada da viagem em Konoha
local PREFIX = "HOSPITAL_"

AutoHospital = {}

local lastPos, pending, state, arrival = nil, nil, nil, nil

local function distance(a, b)
  if a.z ~= b.z then return 9999 end
  return math.max(math.abs(a.x - b.x), math.abs(a.y - b.y))
end

local function cityAt(pos, range)
  for city, spawn in pairs(CITIES) do
    if distance(pos, spawn) <= range then return city end
  end
end

local function fail(reason)
  state, arrival = nil, nil
  warn("[Hospital] " .. reason .. " CaveBot desligado.")
  pcall(playSound, "/sounds/alarm.ogg")
  CaveBot.setOff()
  return "retry"
end

-- vigia: age quando o personagem surge no hospital (entrou no jogo ou foi teleportado)
-- ou quando o CaveBot e ligado estando no hospital
local wasOn, range = false, SPAWN_RANGE

macro(300, function()
  local pos = player:getPosition()
  local appeared = not lastPos or distance(pos, lastPos) > 10
  lastPos = { x = pos.x, y = pos.y, z = pos.z }
  local on = CaveBot.isOn()
  local switchedOn = on and not wasOn
  wasOn = on
  if switchedOn and cityAt(pos, START_RANGE) then
    pending, range = cityAt(pos, START_RANGE), START_RANGE
  elseif appeared then
    pending, range = cityAt(pos, SPAWN_RANGE), SPAWN_RANGE
  end
  if not pending or not on then return end
  if cityAt(pos, range) ~= pending then pending = nil return end
  local current = tostring(CaveBot.getCurrentProfile() or "")
  local city = pending
  pending = nil
  if current:sub(1, #PREFIX) == PREFIX then return end
  if not g_resources.fileExists(configDir .. "/cavebot_configs/" .. PREFIX .. city .. ".cfg") then
    return fail("Falta a rota " .. PREFIX .. city .. ".")
  end
  storage.hospital = { back = current, city = city }
  warn("[Hospital] renascido em " .. city .. ": comprando bless e voltando para " .. current .. ".")
  CaveBot.setCurrentProfile(PREFIX .. city)
end)

local function findNpc(part)
  local me = player:getPosition()
  for _, creature in ipairs(getSpectators()) do
    if creature:isNpc() and creature:getName():lower():find(part, 1, true)
        and distance(creature:getPosition(), me) <= 3 then
      return creature
    end
  end
end

-- Sakura (Konoha/Kiri): compra conferida pelo AutoFarm.
-- Hiourinin (demais): o bot nao consegue ler a janela, entao pede a bless uma unica vez.
function AutoHospital.bless(retries)
  if findNpc("sakura") then
    state = nil
    return AutoFarm.bless(retries)
  end
  CaveBot.delay(200)
  if not state or retries == 0 then state = { phase = "find", since = now } end

  if state.phase == "find" then
    local npc = findNpc("hiourinin")
    if npc then
      NPC.say("hi " .. npc:getName())
      state = { phase = "open", since = now }
    elseif now - state.since > 4000 then
      return fail("NPC da bless nao encontrado.")
    end
  elseif state.phase == "open" and now - state.since >= 2500 then
    local ok, npcModule = pcall(function() return modules.game_npc end)
    if not ok or not npcModule or type(npcModule.hiourininAct) ~= "function" then
      return fail("Funcoes do Hiourinin nao acessiveis.")
    end
    npcModule.hiourininAct("buy_bless")
    state = { phase = "close", since = now, module = npcModule }
  elseif state.phase == "close" and now - state.since >= 2500 then
    if type(state.module.hiourininClose) == "function" then state.module.hiourininClose() end
    state = nil
    warn("[Hospital] bless pedida ao Hiourinin (sem como conferir; veja se ha gold bar).")
    return true
  end
  return "retry"
end

-- depois do "konohagakure": espera o teleporte
function AutoHospital.arrived(retries)
  CaveBot.delay(500)
  if retries == 0 or not arrival then arrival = now end
  if distance(player:getPosition(), KONOHA) <= 10 then
    arrival = nil
    return true
  end
  if now - arrival > 15000 then return fail("A viagem para Konoha nao aconteceu.") end
  return "retry"
end

-- label para onde a rota pula quando ja esta na praca de Konoha (conferencia que ela mesma faz)
local function townLabel()
  for _, child in ipairs(CaveBot.actionList:getChildren()) do
    if child.action == "function" then
      local code = tostring(child.value)
      if code:match("x%s*=%s*10[23]%d%s*,%s*y%s*=%s*9[01]%d%s*,%s*z%s*=%s*7") then
        local label = code:match("gotoLabel%s*%(%s*[\"']([^\"']+)")
        if label then return label end
      end
    end
  end
end

-- volta ao cavebot de antes
function AutoHospital.finish()
  local data = storage.hospital
  storage.hospital = nil
  if not data or not data.back or data.back == "" then return fail("Nao sei para qual cavebot voltar.") end
  CaveBot.setCurrentProfile(data.back)
  local label = townLabel()
  if not (label and CaveBot.gotoLabel(label)) then
    -- sem esse label: comeca a rota do inicio (o CaveBot avanca uma linha apos esta acao)
    local children = CaveBot.actionList:getChildren()
    if children[#children] then CaveBot.actionList:focusChild(children[#children]) end
  end
  warn("[Hospital] de volta a " .. data.back .. ".")
  return true
end
