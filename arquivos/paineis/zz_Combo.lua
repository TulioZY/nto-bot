-- Painel de Combo (novo visual). Abre com o botao direito em COMBO, como antes.
-- Usa os MESMOS dados do painel antigo (storageProfiles.comboSpells): formato, ordem e o macro de combo
-- do C_Loader nao mudam. O painel antigo continua no C_Loader, so fica escondido.
-- Esquerda: lista de jutsus (arraste uma linha para mudar a ordem; o combo usa de cima para baixo).
-- Direita: formulario para adicionar ou editar o jutsu selecionado. Recarga em SEGUNDOS (ex.: 2.5).
-- PERFIS: cada perfil e uma copia da lista de jutsus (arquivo combo_perfis_<mundo>.json). A lista ao vivo
-- (comboSpells) e sempre o perfil ativo: o Combo Lab e o painel editam ela, e o perfil ativo acompanha.
-- PRIORIDADE: ComboPriority.run() e chamado pelo macro do C_Loader (opcional por perfil e por jutsu).
if not (comboIcon and comboInterface and refreshComboList and scriptFuncs and firstLetterUpper) then return end

local accent = corText or "#F072DC"
local RED, GRAY, TEXT, WHITE, GREEN, CYAN, PINK = "#FF6B6B", "#9A9A9A", "#E6E6E6", "#FFFFFF", "#7EE08A", "#00FFFF", "#FF7FB0"

-- ================================================================ prioridade (usado pelo macro do combo)
-- Opcoes do perfil ativo: oneAtATime = um jutsu por vez, respeitando o exhaust MEDIDO pelo Combo Lab
-- (combo_lab_latest_result_v1.json: pairLocks = ms entre a confirmacao de um jutsu e o proximo).
ComboPriority = ComboPriority or {}
ComboPriority.options = ComboPriority.options or { oneAtATime = false }
ComboPriority.exhaust = ComboPriority.exhaust or { locks = {}, default = 0, available = false, covered = 0, total = 0 }

do
  local RETRY = 1000      -- ms esperando a confirmacao (mensagem laranja) de um jutsu enviado; depois ele cede a vez
  local GRACE = 400       -- ms: o jutsu recem enviado ainda "bloqueia" o Fallback do de baixo
  local attempts = setmetatable({}, { __mode = "k" })   -- ultimo envio de cada jutsu
  local penalty = setmetatable({}, { __mode = "k" })    -- jutsu que nao confirmou: fora da fila ate esse instante
  local inFlight, lastConfirm = nil, nil
  local function key(name) return (tostring(name or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")) end
  -- O exhaust medido pelo Lab e um LIMITE SUPERIOR (maior intervalo observado, com atraso de rede/tick).
  -- Por isso o proximo jutsu sai quando passar uma FRACAO desse tempo e o bot aprende o ponto certo de cada par:
  -- bateu em "You are exhausted" -> espera um pouco mais naquele par; saiu limpo -> tenta um pouco mais cedo na proxima.
  local START_FACTOR, MIN_FACTOR = 0.85, 0.5
  local factors = {}
  local function factorOf(from, to) return factors[key(from.spellCast) .. ">" .. key(to.spellCast)] or START_FACTOR end
  local dirty = false
  -- Protecao contra lag: (1) uma rajada de "exhausted" conta como UM ajuste por par a cada LEARN_GAP ms;
  -- (2) confirmacao muito mais lenta que o normal (pico de lag) e tela travada nao ensinam nada por LAG_HOLD ms.
  local LEARN_GAP, LAG_HOLD, RISE, FALL = 2000, 3000, 0.06, 0.94
  local lastRise = {}          -- por par: instante do ultimo aumento
  local lagUntil = 0
  local avgDelay = nil         -- media (EMA) do tempo enviar -> confirmar, sem contar os picos
  local lastRunAt = nil
  local function setFactor(from, to, value)
    local k = key(from.spellCast) .. ">" .. key(to.spellCast)
    local new = math.floor(math.max(MIN_FACTOR, math.min(1, value)) * 1000 + 0.5) / 1000
    if factors[k] ~= new then factors[k] = new dirty = true end
  end
  -- o aprendizado fica salvo no arquivo de perfis (sobrevive a relogar / fechar o client)
  function ComboPriority.getFactors() return factors end
  function ComboPriority.setFactors(saved)
    for k, v in pairs(type(saved) == "table" and saved or {}) do
      if type(k) == "string" and type(v) == "number" then factors[k] = math.max(MIN_FACTOR, math.min(1, v)) end
    end
  end
  function ComboPriority.takeDirty() local was = dirty dirty = false return was end


  -- le o exhaust medido pelo Combo Lab e confere quantos jutsus do combo atual ele cobre
  function ComboPriority.refreshExhaust()
    local info = { locks = {}, default = 0, available = false, covered = 0, total = 0 }
    local sum, count = 0, 0
    pcall(function()
      local list = storageProfiles and storageProfiles.comboSpells or {}
      for _, entry in ipairs(list) do if entry.enabled then info.total = info.total + 1 end end
      local path = (MAIN_DIRECTORY or "") .. "combo_lab_latest_result_v1.json"
      if not g_resources.fileExists(path) then return end
      local data = json.decode(g_resources.readFileContents(path))
      if type(data) ~= "table" or type(data.model) ~= "table" or type(data.model.spells) ~= "table" then return end
      if type(data.scope) == "table" and data.scope.character and data.scope.character ~= player:getName() then return end
      local byId = {}
      for _, spell in ipairs(data.model.spells) do byId[spell.id] = key(spell.spellCast) end
      for _, spell in ipairs(data.model.spells) do
        local from = key(spell.spellCast)
        info.locks[from] = info.locks[from] or {}
        for toId, ms in pairs(spell.pairLocks or {}) do
          local to = byId[toId]
          if to and type(ms) == "number" then
            info.locks[from][to] = ms
            sum, count = sum + ms, count + 1
          end
        end
      end
      for _, entry in ipairs(list) do
        if entry.enabled and info.locks[key(entry.spellCast)] then info.covered = info.covered + 1 end
      end
      -- basta existir medicao do Combo Lab deste personagem: jutsu adicionado depois (ou nao medido) NAO bloqueia nada,
      -- ele segue a ordem da lista e usa o exhaust medio dos pares medidos
      if count > 0 then info.default = math.floor(sum / count + 0.5) end
      info.available = count > 0
    end)
    ComboPriority.exhaust = info
    return info
  end

  -- exhaust (ms) entre o fim de um jutsu e o inicio do outro; par sem medicao usa a media dos valores medidos
  local function pairLock(from, to)
    local info = ComboPriority.exhaust
    local row = info.locks[key(from.spellCast)]
    return (row and row[key(to.spellCast)]) or info.default
  end

  -- chamado quando a mensagem laranja do proprio personagem confirma um jutsu do combo
  function ComboPriority.confirmed(entry)
    if inFlight and inFlight.entry == entry then
      local delay = now - inFlight.sentAt
      local spike = avgDelay ~= nil and delay > 300 and delay > avgDelay * 3
      if spike then
        lagUntil = now + LAG_HOLD                              -- pico de lag: nao aprende nada agora
      else
        avgDelay = avgDelay and (avgDelay * 0.8 + delay * 0.2) or delay
        if inFlight.from and now >= lagUntil then              -- saiu limpo: da para tentar um pouco mais cedo
          setFactor(inFlight.from, entry, inFlight.factor * FALL)
        end
      end
      inFlight = nil
    end
    lastConfirm = { entry = entry, at = now }
  end

  -- mensagens do jogo que liberam a fila na hora (sem esperar 1 s): exhausted / sem chakra
  function ComboPriority.message(text)
    if not inFlight then return end
    local low = tostring(text):lower()
    if low:find("you are exhausted", 1, true) then
      if inFlight.from and now >= lagUntil then
        local k = key(inFlight.from.spellCast) .. ">" .. key(inFlight.entry.spellCast)
        if not lastRise[k] or now - lastRise[k] >= LEARN_GAP then
          lastRise[k] = now
          setFactor(inFlight.from, inFlight.entry, inFlight.factor + RISE)
        end
      end
      inFlight = nil                                           -- tenta de novo no proximo tick (esperando um pouco mais)
    elseif low:find("not have enough chakra", 1, true) or low:find("not enough chakra", 1, true) then
      penalty[inFlight.entry] = now + 500                      -- sem chakra: o proximo da lista tem a vez
      inFlight = nil
    end
  end

  -- o jutsu i pode ser usado agora? asPrev: avaliacao feita para o "Fallback" do jutsu de baixo
  local function canUse(list, i, distance, target, memo, asPrev)
    local k = asPrev and (-i) or i
    if memo[k] ~= nil then return memo[k] end
    local entry = list[i]
    local ok = entry ~= nil and entry.enabled and distance <= entry.distance
      and (not entry.cooldownSpells or entry.cooldownSpells <= now)
    if ok and penalty[entry] and now < penalty[entry] then ok = false end
    if ok and asPrev then
      local at = attempts[entry]
      if (inFlight and inFlight.entry == entry) or (at and now - at < GRACE) then
        memo[k] = true                       -- acabou de ser enviado: ainda aguardando a confirmacao
        return true
      end
      if at and now - at < RETRY then ok = false end   -- enviado e nao confirmou: libera o Fallback
    end
    if ok and entry.targetHpMax and target and target:getHealthPercent() > entry.targetHpMax then ok = false end
    if ok and entry.minMana and manapercent and manapercent() < entry.minMana then ok = false end
    if ok and entry.onlyIfPrevCd and i > 1 and canUse(list, i - 1, distance, target, memo, true) then ok = false end
    memo[k] = ok and true or false
    return memo[k]
  end

  local function run(distance, target)
    local list = storageProfiles and storageProfiles.comboSpells
    if type(list) ~= "table" then return false end
    local memo = {}
    -- tela/client travou com um jutsu em voo: nao conta como "sem confirmacao" e nao ensina nada por um tempo
    if lastRunAt and inFlight then
      local gap = now - lastRunAt
      if gap > 5000 then
        inFlight = nil                         -- ficou parado (combate acabou): o envio antigo nao vale mais
      elseif gap > 600 then
        inFlight.sentAt = now
        lagUntil = now + LAG_HOLD
      end
    end
    lastRunAt = now
    if ComboPriority.options.oneAtATime and ComboPriority.exhaust.available then
      -- um por vez, na ordem da lista: espera a confirmacao do anterior e o exhaust medido antes de mandar o proximo
      if inFlight then
        if now - inFlight.sentAt < RETRY then return true end
        penalty[inFlight.entry] = now + RETRY      -- nao confirmou: o proximo da lista tem a vez
        inFlight = nil
      end
      for i, entry in ipairs(list) do
        if canUse(list, i, distance, target, memo, false) then
          local from, factor = lastConfirm and lastConfirm.entry, nil
          if from then
            factor = factorOf(from, entry)
            if now < lastConfirm.at + pairLock(from, entry) * factor then return true end   -- espera, sem pular a ordem
          end
          say(entry.spellCast)
          attempts[entry] = now
          inFlight = { entry = entry, sentAt = now, from = from, factor = factor }
          return true
        end
      end
      return true
    end
    -- modo normal: igual ao antigo (todos os jutsus prontos no alcance), mais as condicoes opcionais
    for i, entry in ipairs(list) do
      if canUse(list, i, distance, target, memo, false) then
        say(entry.spellCast)
        attempts[entry] = now
      end
    end
    return true
  end

  ComboPriority.run = function(distance, target)
    local ok, handled = pcall(run, distance, target)
    return ok and handled or false          -- se algo falhar, o macro cai no laco antigo
  end
end

-- ================================================================ janela
local window = setupUI([[
UIWindow
  size: 780 560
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
    text: ~~ COMBO ~~
    color: #FFFFFF

  Button
    id: closeX
    text: X
    anchors.top: parent.top
    anchors.right: parent.right
    margin-top: 6
    margin-right: 6
    size: 16 16
    color: #FF5555
    font: verdana-11px-rounded

  Panel
    id: profileBar
    anchors.top: header.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    margin-top: 8
    margin-left: 12
    margin-right: 14
    height: 22
    Label
      anchors.top: parent.top
      anchors.left: parent.left
      margin-top: 4
      font: verdana-11px-rounded
      color: #9A9A9A
      text: Perfil:
    ComboBox
      id: profile
      anchors.top: parent.top
      anchors.left: parent.left
      margin-left: 46
      width: 170
      height: 20
      font: verdana-11px-rounded
    TextEdit
      id: profileName
      anchors.top: parent.top
      anchors.left: parent.left
      margin-left: 230
      width: 130
      height: 20
    Button
      id: profileAdd
      anchors.top: parent.top
      anchors.left: parent.left
      margin-left: 366
      width: 150
      height: 20
      font: verdana-11px-rounded
      text: Criar (copia do atual)
      color: #7EE08A
    Button
      id: profileDel
      anchors.top: parent.top
      anchors.left: parent.left
      margin-left: 522
      width: 100
      height: 20
      font: verdana-11px-rounded
      text: Excluir perfil
      color: #FF5555
    Button
      id: profileRename
      anchors.top: parent.top
      anchors.left: parent.left
      margin-left: 628
      width: 100
      height: 20
      font: verdana-11px-rounded
      text: Renomear
      color: #FFCA70

  Panel
    id: optionBar
    anchors.top: profileBar.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    margin-top: 6
    margin-left: 12
    margin-right: 14
    height: 22
    BotSwitch
      id: oneAtATime
      anchors.top: parent.top
      anchors.left: parent.left
      width: 150
      height: 20
      text: Um jutsu por vez
      font: verdana-11px-rounded
      image-source:
      background-color: #FFFFFF14
      $on:
        color: #F072DC
      $!on:
        color: #FFFFFF
    Label
      id: optionHint
      anchors.top: parent.top
      anchors.left: parent.left
      margin-top: 4
      margin-left: 162
      font: verdana-11px-rounded
      color: #9A9A9A

  Label
    id: hint
    anchors.top: optionBar.bottom
    anchors.left: parent.left
    width: 350
    height: 30
    margin-top: 8
    margin-left: 12
    font: verdana-11px-rounded
    color: #9A9A9A
    text-wrap: true
    text-align: left

  ScrollablePanel
    id: listScroll
    anchors.top: hint.bottom
    anchors.left: parent.left
    anchors.bottom: separator.top
    width: 350
    margin-top: 6
    margin-left: 12
    margin-bottom: 8
    vertical-scrollbar: listBar
    Panel
      id: rows
      anchors.top: parent.top
      anchors.left: parent.left
      anchors.right: parent.right
      layout:
        type: verticalBox
        spacing: 3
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
    margin-left: 8

  Panel
    id: form
    anchors.top: listScroll.top
    anchors.bottom: listScroll.bottom
    anchors.left: divider.right
    anchors.right: parent.right
    margin-left: 12
    margin-right: 14

    Label
      id: formTitle
      anchors.top: parent.top
      anchors.left: parent.left
      font: verdana-11px-rounded
      color: #F072DC
      text: NOVO JUTSU

    Label
      anchors.top: parent.top
      anchors.left: parent.left
      margin-top: 24
      font: verdana-11px-rounded
      color: #9A9A9A
      text: Jutsu (o que se digita no jogo)
    TextEdit
      id: cast
      anchors.top: parent.top
      anchors.left: parent.left
      anchors.right: parent.right
      margin-top: 40

    Label
      anchors.top: parent.top
      anchors.left: parent.left
      margin-top: 68
      font: verdana-11px-rounded
      color: #9A9A9A
      text: Mensagem laranja
    CheckBox
      id: same
      anchors.top: parent.top
      anchors.right: parent.right
      margin-top: 68
      width: 120
      font: verdana-11px-rounded
      text: igual ao jutsu
    TextEdit
      id: orange
      anchors.top: parent.top
      anchors.left: parent.left
      anchors.right: parent.right
      margin-top: 84

    Label
      anchors.top: parent.top
      anchors.left: parent.left
      margin-top: 112
      font: verdana-11px-rounded
      color: #9A9A9A
      text: Nome na tela
    TextEdit
      id: onScreen
      anchors.top: parent.top
      anchors.left: parent.left
      anchors.right: parent.right
      margin-top: 128

    Label
      anchors.top: parent.top
      anchors.left: parent.left
      margin-top: 158
      font: verdana-11px-rounded
      color: #9A9A9A
      text: Recarga (s)
    TextEdit
      id: cooldown
      anchors.top: parent.top
      anchors.left: parent.left
      margin-top: 174
      width: 110

    Label
      anchors.top: parent.top
      anchors.left: parent.left
      margin-top: 158
      margin-left: 122
      font: verdana-11px-rounded
      color: #9A9A9A
      text: Alcance (sqm)
    TextEdit
      id: distance
      anchors.top: parent.top
      anchors.left: parent.left
      margin-top: 174
      margin-left: 122
      width: 110

    Button
      id: detect
      anchors.top: parent.top
      anchors.left: parent.left
      margin-top: 174
      margin-left: 244
      width: 110
      height: 20
      font: verdana-11px-rounded
      text: Detectar recarga
      color: #FFCA70

    Label
      anchors.top: parent.top
      anchors.left: parent.left
      margin-top: 206
      font: verdana-11px-rounded
      color: #9A9A9A
      text: Alvo vida ate (%)
    TextEdit
      id: targetHp
      anchors.top: parent.top
      anchors.left: parent.left
      margin-top: 222
      width: 110

    Label
      anchors.top: parent.top
      anchors.left: parent.left
      margin-top: 206
      margin-left: 122
      font: verdana-11px-rounded
      color: #9A9A9A
      text: Meu chakra min (%)
    TextEdit
      id: minMana
      anchors.top: parent.top
      anchors.left: parent.left
      margin-top: 222
      margin-left: 122
      width: 110

    Label
      anchors.top: parent.top
      anchors.left: parent.left
      margin-top: 206
      margin-left: 244
      font: verdana-11px-rounded
      color: #9A9A9A
      text: Condicao
    BotSwitch
      id: fallback
      anchors.top: parent.top
      anchors.left: parent.left
      margin-top: 222
      margin-left: 244
      width: 110
      height: 20
      text: Fallback
      font: verdana-11px-rounded
      image-source:
      background-color: #FFFFFF14
      $on:
        color: #F072DC
      $!on:
        color: #FFFFFF

    Label
      id: help
      anchors.top: parent.top
      anchors.left: parent.left
      anchors.right: parent.right
      margin-top: 252
      height: 90
      font: verdana-11px-rounded
      color: #9A9A9A
      text-wrap: true
      text-align: left

    Label
      id: status
      anchors.top: parent.top
      anchors.left: parent.left
      anchors.right: parent.right
      margin-top: 350
      height: 16
      font: verdana-11px-rounded
      color: #FF6B6B

    Button
      id: save
      anchors.top: parent.top
      anchors.left: parent.left
      margin-top: 374
      width: 130
      height: 22
      font: verdana-11px-rounded
      text: Adicionar jutsu
      color: #7EE08A
    Button
      id: cancel
      anchors.top: parent.top
      anchors.left: parent.left
      margin-top: 374
      margin-left: 140
      width: 100
      height: 22
      font: verdana-11px-rounded
      text: Novo jutsu
    Button
      id: test
      anchors.top: parent.top
      anchors.left: parent.left
      margin-top: 374
      margin-left: 250
      width: 100
      height: 22
      font: verdana-11px-rounded
      text: Testar
      color: #00FFFF

  HorizontalSeparator
    id: separator
    anchors.right: parent.right
    anchors.left: parent.left
    anchors.bottom: closeButton.top
    margin-bottom: 6
    margin-left: 8
    margin-right: 8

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
if BotPanelSkin then BotPanelSkin.register(window, 69) end
comboInterface:hide()

local function child(id) return window:recursiveGetChildById(id) end
local rowsPanel = child("rows")
child("hint"):setText("Ordem de uso: de cima para baixo (arraste para mudar)." .. string.char(10)
  .. "ON/OFF liga | Tela mostra a recarga no jogo | X remove")
local F = {}
for _, id in ipairs({ "formTitle", "cast", "same", "orange", "onScreen", "cooldown", "distance", "detect", "targetHp", "minMana",
  "fallback", "help", "status", "save", "cancel", "test", "profile", "profileName", "profileAdd", "profileDel", "profileRename", "oneAtATime",
  "optionHint" }) do
  F[id] = child(id)
end
local NL = string.char(10)
F.help:setText("Recarga: tempo ate usar de novo, em segundos (ex.: 2.5)." .. NL
  .. "Alcance: so usa com o alvo a ate esse numero de sqm." .. NL
  .. "Alvo/Chakra: condicoes opcionais (vazio = sem condicao)." .. NL
  .. "Fallback: so usa se o jutsu de cima nao puder ser usado agora." .. NL
  .. "Detectar recarga: usa o jutsu 2 vezes e mede o tempo.")

local ROW = [[
UIWidget
  height: 52
  background-color: #FFFFFF12
  focusable: true
  draggable: true
  Label
    id: num
    phantom: true
    anchors.top: parent.top
    anchors.left: parent.left
    margin-top: 5
    margin-left: 6
    width: 18
    font: verdana-11px-rounded
    text-align: left
    color: #F072DC
  Label
    id: name
    phantom: true
    anchors.top: parent.top
    anchors.left: num.right
    anchors.right: parent.right
    margin-top: 5
    margin-right: 108
    font: verdana-11px-rounded
    text-align: left
    color: #FFFFFF
  Label
    id: info
    phantom: true
    anchors.top: name.bottom
    anchors.left: num.right
    anchors.right: parent.right
    margin-top: 2
    font: verdana-11px-rounded
    text-align: left
    color: #9A9A9A
  Label
    id: state
    phantom: true
    anchors.top: info.bottom
    anchors.left: num.right
    margin-top: 2
    width: 92
    font: verdana-11px-rounded
    text-align: left
  Label
    id: tags
    phantom: true
    anchors.top: info.bottom
    anchors.left: state.right
    anchors.right: parent.right
    margin-top: 2
    font: verdana-11px-rounded
    text-align: left
    color: #9A9A9A
  Button
    id: rm
    text: X
    anchors.top: parent.top
    anchors.right: parent.right
    margin-top: 5
    margin-right: 6
    size: 20 18
    color: #FF5555
    font: verdana-11px-rounded
  Button
    id: ts
    text: Tela
    anchors.top: parent.top
    anchors.right: rm.left
    margin-top: 5
    margin-right: 3
    size: 38 18
    font: verdana-11px-rounded
  Button
    id: en
    text: ON
    anchors.top: parent.top
    anchors.right: ts.left
    margin-top: 5
    margin-right: 3
    size: 32 18
    font: verdana-11px-rounded
]]

-- ================================================================ dados e perfis
local function list() return (storageProfiles and storageProfiles.comboSpells) or {} end

local function copyOf(value) return json.decode(json.encode(value)) end

local function stripped(spells)   -- copia sem o que e so de execucao
  local out = copyOf(spells)
  for _, entry in ipairs(out) do entry.cooldownSpells = nil end
  return out
end

local PROFILES_FILE = (MAIN_DIRECTORY or ("/bot/" .. modules.game_bot.contentsPanel.config:getCurrentOption().text .. "/storage/"))
  .. "combo_perfis_" .. g_game.getWorldName() .. ".json"

local profiles = { active = "Principal", list = {} }

local function activeProfile()
  for _, profile in ipairs(profiles.list) do
    if profile.name == profiles.active then return profile end
  end
  return profiles.list[1]
end

local function writeProfiles()
  local ok, text = pcall(json.encode, { active = profiles.active, profiles = profiles.list, learned = ComboPriority.getFactors() }, 2)
  if ok then g_resources.writeFileContents(PROFILES_FILE, text) end
end

local function loadProfiles()
  if g_resources.fileExists(PROFILES_FILE) then
    local ok, data = pcall(function() return json.decode(g_resources.readFileContents(PROFILES_FILE)) end)
    if ok and type(data) == "table" and type(data.profiles) == "table" and #data.profiles > 0 then
      profiles.list, profiles.active = data.profiles, data.active
      ComboPriority.setFactors(data.learned)
      for _, profile in ipairs(profiles.list) do
        profile.options = profile.options or { oneAtATime = false }
        profile.spells = profile.spells or {}
      end
      if not activeProfile() then profiles.active = profiles.list[1].name end
      return
    end
  end
  profiles.list = { { name = "Principal", spells = stripped(list()), options = { oneAtATime = false } } }
  profiles.active = "Principal"
  writeProfiles()
end

-- a lista ao vivo e a verdade do perfil ativo: copia para o perfil
local lastSignature = nil
local function syncActive()
  local profile = activeProfile()
  if not profile then return end
  local spells = stripped(list())
  local signature = json.encode(spells)
  if signature ~= lastSignature then
    profile.spells = spells
    lastSignature = signature
    writeProfiles()
  end
end

local function applyOptions()
  local profile = activeProfile()
  local options = profile and profile.options or { oneAtATime = false }
  ComboPriority.options.oneAtATime = options.oneAtATime == true
end

local builtSignature, listSignature
local function save()
  scriptFuncs.saveProfile(STORAGE_DIRECTORY, storageProfiles)
  if listSignature then builtSignature = listSignature() end
  syncActive()
end

-- renumera (index = posicao), refaz os widgets de tempo na tela e salva (adicionar / trocar de perfil)
local function apply()
  local jutsus = list()
  for position, entry in ipairs(jutsus) do entry.index = position end
  refreshComboList(comboInterface, jutsus)
  save()
end

-- os textos de recarga na tela (comboSpellsWidget) sao indexados pela posicao do jutsu na lista.
-- Ao mudar a ordem, cada widget acompanha o seu jutsu (nada e destruido nem recriado).
local function snapshotWidgets()
  local map = {}
  for _, entry in ipairs(list()) do map[entry] = comboSpellsWidget and comboSpellsWidget[entry.index] end
  return map
end

local function renumberAndRemap(map)
  local jutsus = list()
  for position, entry in ipairs(jutsus) do entry.index = position end
  if comboSpellsWidget then
    for key in pairs(comboSpellsWidget) do comboSpellsWidget[key] = nil end
    for position, entry in ipairs(jutsus) do
      local widget = map[entry]
      if widget then
        comboSpellsWidget[position] = widget
        if attachSpellWidgetCallbacks then attachSpellWidgetCallbacks(widget, position, jutsus) end
      end
    end
  end
  save()
end

local selected = nil
local rows = {}
local build
local dragMap = nil

local function trim(text) return (tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", "")) end

local function seconds(ms)
  local value = (tonumber(ms) or 0) / 1000
  if value == math.floor(value) then return tostring(math.floor(value)) end
  return string.format("%.1f", value)
end

local function stateOf(entry)
  if not entry.enabled then return "DESLIGADO", GRAY end
  if entry.cooldownSpells and entry.cooldownSpells > now then
    return "RECARGA " .. math.ceil((entry.cooldownSpells - now) / 1000) .. "s", PINK
  end
  return "PRONTO", GREEN
end

local function tagsOf(entry)
  local tags = {}
  if entry.onlyIfPrevCd then tags[#tags + 1] = "Fallback" end
  if entry.targetHpMax then tags[#tags + 1] = "alvo<=" .. entry.targetHpMax .. "%" end
  if entry.minMana then tags[#tags + 1] = "chakra>=" .. entry.minMana .. "%" end
  return table.concat(tags, " | ")
end

local function paintRow(row)
  local entry = row.entry
  row.name:setText((entry.onScreen and entry.onScreen ~= "") and entry.onScreen or firstLetterUpper(entry.spellCast))
  row.info:setText("recarga " .. seconds(entry.cooldown) .. "s  |  alcance " .. tostring(entry.distance) .. " sqm")
  row.tags:setText(tagsOf(entry))
  row.en:setText(entry.enabled and "ON" or "OFF")
  row.en:setColor(entry.enabled and GREEN or GRAY)
  row.ts:setColor(entry.enableTimeSpell and accent or GRAY)
  row.widget:setBackgroundColor(entry == selected and "#FFFFFF38" or "#FFFFFF12")
  row.widget:setTooltip("Jutsu: " .. tostring(entry.spellCast) .. "\nMensagem laranja: " .. tostring(entry.orangeSpell))
end

local function paintState(row)
  local text, color = stateOf(row.entry)
  row.state:setText(text)
  row.state:setColor(color)
end

local function renumber()   -- so atualiza os numeros na ordem atual dos widgets (sem recriar nada)
  local position = 0
  for _, widget in ipairs(rowsPanel:getChildren()) do
    position = position + 1
    if widget.row then widget.row.num:setText(tostring(position)) end
  end
end

-- ================================================================ formulario
local function note(text, color)
  F.status:setText(text or "")
  F.status:setColor(color or RED)
end

local function clearForm()
  selected = nil
  F.formTitle:setText("NOVO JUTSU")
  F.save:setText("Adicionar jutsu")
  F.cancel:setVisible(false)
  F.cast:setText("")
  F.orange:setText("")
  F.same:setChecked(true)
  F.orange:setEnabled(false)
  F.onScreen:setText("")
  F.cooldown:setText("")
  F.distance:setText("")
  F.targetHp:setText("")
  F.minMana:setText("")
  F.fallback.flag = false
  F.fallback:setOn(false)
end

local function loadForm(entry)
  F.formTitle:setText("EDITANDO JUTSU")
  F.save:setText("Salvar alteracoes")
  F.cancel:setVisible(true)
  F.cast:setText(tostring(entry.spellCast or ""))
  local same = entry.orangeSpell == nil or entry.orangeSpell == entry.spellCast
  F.same:setChecked(same)
  F.orange:setText(tostring(entry.orangeSpell or entry.spellCast or ""))
  F.orange:setEnabled(not same)
  F.onScreen:setText(tostring(entry.onScreen or ""))
  F.cooldown:setText(seconds(entry.cooldown))
  F.distance:setText(tostring(entry.distance or ""))
  F.targetHp:setText(entry.targetHpMax and tostring(entry.targetHpMax) or "")
  F.minMana:setText(entry.minMana and tostring(entry.minMana) or "")
  F.fallback.flag = entry.onlyIfPrevCd == true
  F.fallback:setOn(F.fallback.flag)
end

local function optionalPercent(text, label)
  text = trim(text)
  if text == "" then return nil, nil end
  local value = tonumber(text)
  if not value or value < 1 or value > 100 then return nil, label .. " deve ser de 1 a 100 (ou vazio)." end
  return math.floor(value), nil
end

local function readForm()
  local cast = trim(F.cast:getText()):lower()
  if cast == "" then return nil, "Digite o jutsu." end
  local orange = F.same:isChecked() and cast or trim(F.orange:getText()):lower()
  if orange == "" then orange = cast end
  local onScreen = trim(F.onScreen:getText())
  if onScreen == "" then onScreen = firstLetterUpper(cast) end
  local cooldown = tonumber((trim(F.cooldown:getText()):gsub(",", ".")))
  if not cooldown or cooldown <= 0 then return nil, "Informe a recarga em segundos (ex.: 2.5)." end
  local distance = tonumber(trim(F.distance:getText()))
  if not distance or distance < 1 or distance > 10 then return nil, "Alcance deve ser de 1 a 10." end
  local targetHp, problem = optionalPercent(F.targetHp:getText(), "Alvo vida")
  if problem then return nil, problem end
  local minMana
  minMana, problem = optionalPercent(F.minMana:getText(), "Chakra min")
  if problem then return nil, problem end
  return { cast = cast, orange = orange, onScreen = onScreen, cooldown = math.floor(cooldown * 1000 + 0.5),
    distance = math.floor(distance), targetHpMax = targetHp, minMana = minMana, fallback = F.fallback.flag == true }
end

local function applyData(entry, data)
  entry.spellCast, entry.orangeSpell, entry.onScreen = data.cast, data.orange, data.onScreen
  entry.cooldown, entry.distance = data.cooldown, data.distance
  entry.targetHpMax, entry.minMana = data.targetHpMax, data.minMana
  entry.onlyIfPrevCd = data.fallback and true or nil
end

-- ================================================================ lista
local function choose(entry)
  selected = entry
  for _, row in ipairs(rows) do paintRow(row) end
  loadForm(entry)
  note("")
end

local function makeRow(entry)
  local widget = setupUI(ROW, rowsPanel)
  local row = { widget = widget, entry = entry }
  for _, id in ipairs({ "num", "name", "info", "state", "tags", "rm", "ts", "en" }) do row[id] = widget:recursiveGetChildById(id) end
  widget.row = row
  rows[#rows + 1] = row

  widget.onClick = function() choose(entry) end

  row.en.onClick = function()
    entry.enabled = not entry.enabled
    save()
    paintRow(row)
    paintState(row)
  end
  row.ts.onClick = function()
    entry.enableTimeSpell = not entry.enableTimeSpell
    local shown = comboSpellsWidget and comboSpellsWidget[entry.index]
    if shown then
      if entry.enableTimeSpell then shown:show() else shown:hide() end
    end
    save()
    paintRow(row)
  end
  row.ts:setTooltip("Tela: mostra ou esconde a recarga deste jutsu na tela do jogo")
  row.en:setTooltip("Ligar/desligar este jutsu no combo")
  row.rm:setTooltip("Remover (clique duas vezes)")
  local armed = 0
  row.rm.onClick = function()
    if now - armed > 3000 then
      armed = now
      row.rm:setText("?")
      schedule(3100, function() if row.rm then pcall(function() row.rm:setText("X") end) end end)
      return
    end
    local jutsus, map = list(), snapshotWidgets()
    for position, value in ipairs(jutsus) do
      if value == entry then table.remove(jutsus, position) break end
    end
    if map[entry] then pcall(function() map[entry]:destroy() end) end
    if selected == entry then clearForm() end
    renumberAndRemap(map)
    build()
  end

  -- arrastar para reordenar: a linha vai trocando de lugar com a que estiver sob o mouse
  widget.onDragEnter = function(self, mousePos)
    self:setOpacity(0.6)
    dragMap = snapshotWidgets()
    return true
  end
  widget.onDragMove = function(self, mousePos, moved)
    for _, other in ipairs(rowsPanel:getChildren()) do
      if other ~= self and mousePos.y >= other:getY() and mousePos.y < other:getY() + other:getHeight() then
        rowsPanel:moveChildToIndex(self, rowsPanel:getChildIndex(other))
        break
      end
    end
    return true
  end
  widget.onDragLeave = function(self)
    self:setOpacity(1)
    local jutsus, ordered = list(), {}
    for _, other in ipairs(rowsPanel:getChildren()) do
      if other.row then ordered[#ordered + 1] = other.row.entry end
    end
    if #ordered == #jutsus and dragMap then
      for position = 1, #jutsus do jutsus[position] = nil end
      for position, value in ipairs(ordered) do jutsus[position] = value end
      renumberAndRemap(dragMap)
      renumber()
    end
    dragMap = nil
    return true
  end

  paintRow(row)
  paintState(row)
  return row
end

listSignature = function()
  local parts = {}
  for _, e in ipairs(list()) do
    parts[#parts + 1] = table.concat({ tostring(e.spellCast), tostring(e.orangeSpell), tostring(e.enabled), tostring(e.cooldown), tostring(e.distance), tostring(e.index) }, "|")
  end
  return table.concat(parts, ";")
end

build = function()
  builtSignature = listSignature()
  for _, widget in ipairs(rowsPanel:getChildren()) do widget:destroy() end
  rows = {}
  local jutsus = list()
  for _, entry in ipairs(jutsus) do makeRow(entry) end
  renumber()
  if #jutsus == 0 then
    local empty = setupUI("Label\n  height: 30\n  font: verdana-11px-rounded\n  text-align: left\n  color: #9A9A9A\n", rowsPanel)
    empty:setText("Nenhum jutsu ainda. Use o formulario ao lado.")
  end
end

-- ================================================================ perfis (interface)
local populating = false

local function refreshProfileBox()
  populating = true
  F.profile:clearOptions()
  for _, profile in ipairs(profiles.list) do F.profile:addOption(profile.name) end
  F.profile:setCurrentOption(profiles.active, true)
  populating = false
  local profile = activeProfile()
  ComboPriority.refreshExhaust()
  F.oneAtATime:setOn(profile.options.oneAtATime == true and ComboPriority.exhaust.available)
  local info = ComboPriority.exhaust
  if info.available then
    F.optionHint:setText("exhaust medio do Combo Lab: ~" .. info.default .. " ms  (" .. info.covered .. " de " .. info.total .. " jutsus medidos; os outros seguem a ordem da lista)")
    F.optionHint:setColor(GREEN)
  else
    F.optionHint:setText("indisponivel: precisa de uma medicao do Combo Lab deste personagem")
    F.optionHint:setColor(GRAY)
  end
end

-- por que NAO pode trocar de perfil agora (nil = pode)
local function switchBlocker()
  if storageProfiles and storageProfiles.comboLabRotation ~= nil then
    return "Libere o Combo Lab (rotacao aplicada) antes de trocar de perfil."
  end
  if ComboLabRuntime and (ComboLabRuntime.editing or ComboLabRuntime.active or ComboLabRuntime.buffWait) then
    return "O Combo Lab esta em uso. Termine antes de trocar de perfil."
  end
  if testSpell or detectOrangeSpell then return "Espere a deteccao de recarga terminar." end
  return nil
end

local function switchProfile(name)
  local target
  for _, profile in ipairs(profiles.list) do if profile.name == name then target = profile end end
  if not target or target.name == profiles.active then return true end
  local blocker = switchBlocker()
  if blocker then note(blocker) return false end
  syncActive()                                   -- guarda o que esta ao vivo (inclui edicoes do Combo Lab)
  local jutsus = list()
  for position = #jutsus, 1, -1 do jutsus[position] = nil end
  for position, entry in ipairs(copyOf(target.spells)) do
    entry.cooldownSpells = nil
    jutsus[position] = entry
  end
  profiles.active = target.name
  lastSignature = nil
  apply()                                        -- renumera, refaz os textos na tela e salva
  if ComboLabAppliedCombo and ComboLabAppliedCombo.invalidate then pcall(ComboLabAppliedCombo.invalidate, "configuration_write") end
  applyOptions()
  writeProfiles()
  selected = nil
  build()
  clearForm()
  refreshProfileBox()
  note("Perfil ativo: " .. target.name, GREEN)
  return true
end

F.profile.onOptionChange = function(widget, text)
  if populating then return end
  if not switchProfile(text) then
    populating = true
    F.profile:setCurrentOption(profiles.active, true)
    populating = false
  end
end

F.profileAdd.onClick = function()
  local name = trim(F.profileName:getText())
  if name == "" then return note("Digite o nome do novo perfil ao lado.") end
  if #name > 20 then return note("Nome do perfil: ate 20 caracteres.") end
  for _, profile in ipairs(profiles.list) do
    if profile.name:lower() == name:lower() then return note("Ja existe um perfil com esse nome.") end
  end
  local blocker = switchBlocker()
  if blocker then return note(blocker) end
  syncActive()
  local current = activeProfile()
  profiles.list[#profiles.list + 1] = { name = name, spells = copyOf(current.spells), options = copyOf(current.options) }
  F.profileName:setText("")
  writeProfiles()
  switchProfile(name)
end

-- renomear o perfil ativo (vale tambem para o "Principal"): digite o novo nome no campo ao lado
F.profileRename.onClick = function()
  local name = trim(F.profileName:getText())
  if name == "" then return note("Digite o novo nome no campo ao lado e clique em Renomear.") end
  if #name > 20 then return note("Nome do perfil: ate 20 caracteres.") end
  local current = activeProfile()
  for _, profile in ipairs(profiles.list) do
    if profile ~= current and profile.name:lower() == name:lower() then return note("Ja existe um perfil com esse nome.") end
  end
  local old = current.name
  current.name = name
  profiles.active = name
  F.profileName:setText("")
  writeProfiles()
  refreshProfileBox()
  note("Perfil '" .. old .. "' renomeado para '" .. name .. "'.", GREEN)
end
F.profileRename:setTooltip("Renomeia o perfil ATIVO (inclusive o Principal) para o nome digitado ao lado")

local deleteArmed = 0
F.profileDel.onClick = function()
  if #profiles.list <= 1 then return note("Nao da para excluir o unico perfil.") end
  if now - deleteArmed > 3000 then
    deleteArmed = now
    F.profileDel:setText("Certeza?")
    schedule(3100, function() pcall(function() F.profileDel:setText("Excluir perfil") end) end)
    return
  end
  deleteArmed = 0
  F.profileDel:setText("Excluir perfil")
  local removed = profiles.active
  local other
  for _, profile in ipairs(profiles.list) do if profile.name ~= removed then other = profile.name break end end
  if not switchProfile(other) then return end      -- troca primeiro (respeita o bloqueio do Combo Lab)
  for position, profile in ipairs(profiles.list) do
    if profile.name == removed then table.remove(profiles.list, position) break end
  end
  writeProfiles()
  refreshProfileBox()
  note("Perfil '" .. removed .. "' excluido.", GREEN)
end
F.profileDel:setTooltip("Exclui o perfil ATIVO (troca antes para outro perfil)")
F.profileAdd:setTooltip("Cria um perfil novo com a copia do combo atual e passa a usar ele")

F.oneAtATime.onClick = function()
  local profile = activeProfile()
  local turnOn = not (profile.options.oneAtATime == true and ComboPriority.exhaust.available)
  if turnOn then
    ComboPriority.refreshExhaust()
    if not ComboPriority.exhaust.available then
      refreshProfileBox()
      return note("Precisa de uma medicao do Combo Lab deste personagem. Rode o Lab uma vez.")
    end
  end
  profile.options.oneAtATime = turnOn
  applyOptions()
  writeProfiles()
  refreshProfileBox()
  note(turnOn and "Um jutsu por vez ligado (segue a ordem da lista e o exhaust do Combo Lab)." or "Um jutsu por vez desligado.", GREEN)
end
F.oneAtATime:setTooltip("Manda um jutsu por vez, na ordem da lista. Tenta sair um pouco ANTES do exhaust medido acabar e aprende o ponto certo de cada par (menos exhaust, sem atrasar o combo).")

-- ================================================================ botoes e eventos
F.same.onCheckChange = function(self, checked)
  F.orange:setEnabled(not checked)
  if not checked and trim(F.orange:getText()) == "" then F.orange:setText(F.cast:getText()) end
end
F.cast.onTextChange = function(self, text)
  if F.same:isChecked() then F.orange:setText(text) end
end

F.fallback.onClick = function()
  F.fallback.flag = not F.fallback.flag
  F.fallback:setOn(F.fallback.flag)
end
F.fallback:setTooltip("Fallback: so usa este jutsu quando o de cima nao puder ser usado agora (recarga, fora de alcance ou sem condicao).")
F.targetHp:setTooltip("So usa quando a vida do alvo estiver neste valor ou abaixo (ex.: finalizador). Vazio = sempre.")
F.minMana:setTooltip("So usa quando o seu chakra estiver neste valor ou acima. Vazio = sempre.")

F.cancel.onClick = function()
  clearForm()
  for _, row in ipairs(rows) do paintRow(row) end
  note("")
end

F.save.onClick = function()
  local data, problem = readForm()
  if not data then return note(problem) end
  local jutsus = list()
  if selected then
    applyData(selected, data)
    save()
    for _, row in ipairs(rows) do paintRow(row) end
    note("Alteracoes salvas.", GREEN)
    return
  end
  for _, value in ipairs(jutsus) do
    if value.spellCast == data.cast then return note("Esse jutsu ja esta no combo. Selecione-o para editar.") end
  end
  local entry = { index = #jutsus + 1, enableTimeSpell = true, enabled = true }
  applyData(entry, data)
  jutsus[#jutsus + 1] = entry
  apply()
  build()
  clearForm()
  for _, row in ipairs(rows) do paintRow(row) end
  note((data.fallback and #jutsus == 1) and "Adicionado. Fallback no primeiro da lista nao tem efeito." or "Jutsu adicionado.", GREEN)
end

F.test.onClick = function()
  local cast = trim(F.cast:getText()):lower()
  if cast == "" then return note("Digite o jutsu para testar.") end
  say(cast)
  note("Testando: " .. cast, GREEN)
end
F.test:setTooltip("Lanca o jutsu agora, para conferir se o nome esta certo")

-- detectar recarga: usa o mecanismo do C_Loader (ele usa o jutsu e mede o tempo entre duas mensagens laranja)
local detecting, detectSince = false, 0
F.detect.onClick = function()
  local cast = trim(F.cast:getText()):lower()
  if cast == "" then return note("Digite o jutsu antes de detectar.") end
  local orange = F.same:isChecked() and cast or trim(F.orange:getText()):lower()
  comboInterface.castSpell:setText(cast)
  comboInterface.orangeSpell:setText(orange == cast and "" or orange)
  detectOrangeSpell, testSpell = true, true
  spellTime = { 0, "" }
  detecting, detectSince = true, now
  note("Detectando... o bot usa o jutsu duas vezes.", CYAN)
end
F.detect:setTooltip("Mede a recarga do jutsu automaticamente (usa o jutsu 2 vezes)")

macro(200, function()
  if not detecting then return end
  if not testSpell then
    detecting = false
    local value = comboInterface.cooldown:getValue()
    if value and value > 0 then
      F.cooldown:setText(seconds(value))
      note("Recarga detectada: " .. seconds(value) .. "s", GREEN)
    end
  elseif now - detectSince > 30000 then
    detecting, detectOrangeSpell, testSpell = false, false, false
    note("Nao foi possivel detectar. Confira o jutsu e a mensagem laranja.")
  end
end)

local function close()
  if detecting then detecting, detectOrangeSpell, testSpell = false, false, false end
  window:hide()
  save()
  if ComboPriority.takeDirty() then writeProfiles() end
end
child("closeButton").onClick = close
child("closeX").onClick = close

local function open()
  syncActive()
  refreshProfileBox()
  build()
  clearForm()
  note("")
  window:show()
  window:raise()
  window:focus()
end

-- botao direito em COMBO abre este painel; clique normal fecha (como antes)
comboIcon.onMouseRelease = function(widget, mousePos, mouseButton)
  if mouseButton == 2 then
    local ok, err = pcall(open)
    if not ok then warn("[Combo] erro ao abrir o painel: " .. tostring(err)) end
  else
    window:hide()
    save()
  end
end

-- mensagem laranja do proprio personagem confirma um jutsu do combo (marca o inicio do exhaust)
onTalk(function(name, level, mode, text)
  if name ~= player:getName() then return end
  local said = trim(text):lower()
  for _, entry in ipairs(list()) do
    if said == tostring(entry.orangeSpell or entry.spellCast or ""):lower() then
      ComboPriority.confirmed(entry)
      return
    end
  end
end)

onTextMessage(function(mode, text)
  ComboPriority.message(text)
end)

-- situacao (pronto / recarga) em tempo real
macro(400, function()
  if not window:isVisible() then return end
  -- a lista mudou por fora (ex.: Combo Lab aplicou um combo): reconstroi as linhas na hora
  if builtSignature ~= nil and listSignature() ~= builtSignature then pcall(build) end
  for _, row in ipairs(rows) do paintState(row) end
end)

-- o perfil ativo acompanha a lista ao vivo (por exemplo, depois de uma edicao do Combo Lab)
macro(3000, function() pcall(syncActive) end)
macro(15000, function() pcall(ComboPriority.refreshExhaust) end)
macro(10000, function() if ComboPriority.takeDirty() then pcall(writeProfiles) end end)   -- salva o que o combo aprendeu

loadProfiles()
syncActive()
applyOptions()
ComboPriority.refreshExhaust()
clearForm()
