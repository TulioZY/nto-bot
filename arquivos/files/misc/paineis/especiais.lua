-- Painel JUTSUS ESPECIAIS (novo visual). Abre com o botao direito em JUTSUS ESPECIAIS (aba Main).
-- Traps/Mundos e Stack: ao salvar, o jutsu tambem entra no Time Spell (contador) e nas Manual Keys (tecla); remover aqui
-- remove dos dois. Outros: entra so no Time Spell. Retas: lista com prioridade (de cima para baixo).
-- Esquerda: categorias + lista (arraste para reordenar). Direita: formulario. As regras ficam em especiais_motor.lua.
if not (especiaisIcon and Especiais and PanelKit and scriptFuncs and firstLetterUpper) then return end

local accent = corText or "#F072DC"
local RED, GRAY, GREEN, CYAN = "#FF6B6B", "#9A9A9A", "#7EE08A", "#00FFFF"
local db = Especiais.db
local NL = string.char(10)

-- ---------------------------------------------------------------- campos do formulario
-- cada helper devolve o OTUI de um widget filho de um painel de formulario (6 espacos = filho de formTrap/formStack/...)
local function labelAt(text, y, x, id)
    return string.format("\n      Label\n%s        anchors.top: parent.top\n        anchors.left: parent.left\n        margin-top: %d\n        margin-left: %d\n"
        .. "        font: verdana-11px-rounded\n        color: #9A9A9A\n%s        text: %s\n", id and ("        id: " .. id .. "\n") or "", y, x,
        id and "        anchors.right: parent.right\n" or "", text)
end

local function comboAt(id, y, x, width)   -- gaveta (lista de selecionar), como no resto do bot
    return string.format("\n      ComboBox\n        id: %s\n        anchors.top: parent.top\n        anchors.left: parent.left\n        margin-top: %d\n        margin-left: %d\n"
        .. "        width: %d\n        height: 20\n        font: verdana-11px-rounded\n", id, y, x, width)
end

local function editAt(id, y, x, width)
    local size = width and ("        width: " .. width .. "\n") or "        anchors.right: parent.right\n"
    return string.format("      TextEdit\n        id: %s\n        anchors.top: parent.top\n        anchors.left: parent.left\n        margin-top: %d\n        margin-left: %d\n%s", id, y + 16, x, size)
end

local function field(text, id, y, x, width) return labelAt(text, y, x) .. editAt(id, y, x, width) end

local function switchAt(id, text, y, x, width)
    return string.format("\n      BotSwitch\n        id: %s\n        anchors.top: parent.top\n        anchors.left: parent.left\n        margin-top: %d\n        margin-left: %d\n"
        .. "        width: %d\n        height: 20\n        text: %s\n        font: verdana-11px-rounded\n        image-source:\n        background-color: #FFFFFF14\n"
        .. "        $on:\n          color: #F072DC\n        $!on:\n          color: #FFFFFF\n", id, y, x, width, text)
end

local function buttonAt(id, text, y, x, width, color)
    return string.format("\n      Button\n        id: %s\n        anchors.top: parent.top\n        anchors.left: parent.left\n        margin-top: %d\n        margin-left: %d\n"
        .. "        width: %d\n        height: 20\n        font: verdana-11px-rounded\n        text: %s\n%s", id, y, x, width, text,
        color and ("        color: " .. color .. "\n") or "")
end

local function keyRow(prefix, y)   -- tecla (so leitura) + Capturar + Limpar
    return labelAt("Tecla (Manual Keys)", y, 0)
        .. string.format("      TextEdit\n        id: %sKey\n        anchors.top: parent.top\n        anchors.left: parent.left\n        margin-top: %d\n        width: 110\n        editable: false\n", prefix, y + 16)
        .. buttonAt(prefix .. "Capture", "Capturar", y + 16, 118, 150, "#FFCA70") .. buttonAt(prefix .. "KeyClear", "Limpar", y + 16, 276, 60)
end

local function basics(prefix, jutsuLabel)   -- jutsu, nome na tela, recarga, dura
    return field(jutsuLabel, prefix .. "Spell", 0, 0)
        .. field("Nome na tela", prefix .. "Name", 40, 0, 170) .. field("Recarga (s)", prefix .. "Total", 40, 178, 70)
        .. field("Dura (s)", prefix .. "Active", 40, 256, 70)
end

-- mini lista das falas do trap: ScrollablePanel + barra no padrao seguro (a lista vai ate a borda e a barra fica ao lado dela)
local speechList = "\n      ScrollablePanel\n        id: tSpeechScroll\n        anchors.top: parent.top\n        anchors.left: parent.left\n        anchors.right: parent.right\n"
    .. "        margin-top: 202\n        margin-right: 18\n        height: 76\n        vertical-scrollbar: tSpeechBar\n"
    .. "        Panel\n          id: tSpeechRows\n          anchors.top: parent.top\n          anchors.left: parent.left\n          anchors.right: parent.right\n"
    .. "          layout:\n            type: verticalBox\n            spacing: 2\n            fit-children: true\n"
    .. "\n      VerticalScrollBar\n        id: tSpeechBar\n        anchors.top: tSpeechScroll.top\n        anchors.bottom: tSpeechScroll.bottom\n"
    .. "        anchors.left: tSpeechScroll.right\n        margin-left: 2\n        step: 14\n        pixels-scroll: true\n"

local trapFields = basics("t", "Jutsu") .. keyRow("t", 80)
    .. field("Usar so com o alvo a ate (sqm, 1-10)", "tDist", 120, 0, 70) .. switchAt("tOnlyTarget", "So com alvo", 136, 178, 150)
    .. labelAt("Falas laranja do alvo que disparam o jutsu (opcional)", 160, 0) .. editAt("tSpeech", 160, 0, 236)
    .. buttonAt("tSpeechAdd", "Adicionar", 176, 244, 90) .. speechList
    .. switchAt("tShow", "Contador do jutsu na tela", 288, 0, 200)

-- Jutsu 2: a gaveta escolhe o tipo; so depois de escolher um tipo aparecem nome/ID, distancia e recarga (sSecondBox, escondido
-- ate la). Os widgets de dentro ficam 2 niveis abaixo do painel de formulario: o texto ganha 2 espacos a mais.
local function deeper(text) return (text:gsub("\n([^\n])", "\n  %1"):gsub("^([^\n])", "  %1")) end
local secondBox = "\n      Panel\n        id: sSecondBox\n        anchors.top: parent.top\n        anchors.left: parent.left\n        anchors.right: parent.right\n"
    .. "        margin-top: 206\n        height: 124\n"
    .. deeper(labelAt("Nome do jutsu", 0, 0, "sSecondLabel") .. editAt("sSecond", 0, 0)
        .. field("Trocar a (sqm)", "sSwitch", 40, 0, 70) .. field("Recarga (s)", "sSecondCd", 40, 104, 70)
        .. switchAt("sShowItem", "Contador do item", 56, 190, 160) .. switchAt("sShowSecond", "Contador do Jutsu 2", 56, 190, 160)
        .. labelAt("Mensagem de confirmacao do item (trecho)", 84, 0, "sConfirmLabel") .. editAt("sConfirm", 84, 0))

local stackFields = basics("s", "Jutsu do stack") .. keyRow("s", 80)
    .. field("Usar so com o alvo a ate (sqm, 1-10)", "sDist", 120, 0, 70) .. switchAt("sShow", "Contador do stack", 136, 178, 170)
    .. labelAt("Jutsu 2 (usado logo depois do stack)", 164, 0) .. comboAt("sKind", 180, 0, 230) .. secondBox

local retaFields = field("Jutsu da reta", "rSpell", 0, 0)
    .. field("Recarga (s)", "rTotal", 44, 0, 90) .. field("Alvo com HP% ate", "rHp", 44, 190, 90)
    .. field("Alcance (sqm)", "rDist", 90, 0, 90) .. field("Outfit ID (0 = qualquer)", "rOutfit", 90, 190, 90) .. buttonAt("rOutfitNow", "Atual", 106, 288, 56)
    .. switchAt("rMove", "Mover-se sozinho", 140, 0, 160) .. switchAt("rWho", "So players", 140, 168, 160)
    .. labelAt("Quando sai em relacao ao combo", 170, 0) .. comboAt("rSync", 186, 0, 230)
    .. buttonAt("rDiag", "Por que nao sai?", 220, 0, 160, "#00FFFF") .. switchAt("rShow", "Contador na tela", 220, 168, 170)

local outrosFields = basics("o", "Jutsu")
    .. field("Usar com o MEU HP% ate", "oHp", 84, 0, 90) .. field("Alvo a ate (sqm, 1-10)", "oDist", 84, 190, 90)
    .. switchAt("oShow", "Contador na tela", 130, 0, 170)
    .. switchAt("oMulti", "Multi uso", 160, 0, 120)
    .. labelAt("Usos ate a recarga", 156, 130, "oUsesLabel") .. editAt("oUses", 156, 130, 80)

local TABS = { { "tabTrap", "Traps" }, { "tabStack", "Stack" }, { "tabReta", "Retas" }, { "tabOutros", "Outros" } }
local tabsOtui = ""
for index, tab in ipairs(TABS) do
    tabsOtui = tabsOtui .. string.format([[

  BotSwitch
    id: %s
    anchors.top: hint.bottom
    anchors.left: %s
    margin-top: 6
    margin-left: %d
    width: 78
    height: 20
    text: %s
    font: verdana-11px-rounded
    image-source:
    background-color: #FFFFFF14
    $on:
      color: #F072DC
    $!on:
      color: #FFFFFF
]], tab[1], index == 1 and "parent.left" or "prev.right", index == 1 and 12 or 4, tab[2])
end

local function formPanel(id, fields)
    return string.format("\n    Panel\n      id: %s\n      anchors.top: parent.top\n      anchors.left: parent.left\n      anchors.right: parent.right\n      margin-top: 22\n      height: 340\n", id) .. fields
end

local window = setupUI([[
UIWindow
  size: 760 630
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
    text: ~~ JUTSUS ESPECIAIS ~~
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

  Label
    id: hint
    anchors.top: header.bottom
    anchors.left: parent.left
    width: 330
    height: 30
    margin-top: 8
    margin-left: 12
    font: verdana-11px-rounded
    color: #9A9A9A
    text-wrap: true
    text-align: left
]] .. tabsOtui .. [[

  ScrollablePanel
    id: listScroll
    anchors.top: tabTrap.bottom
    anchors.left: parent.left
    anchors.bottom: separator.top
    width: 330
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
    anchors.top: hint.bottom
    anchors.bottom: listScroll.bottom
    anchors.left: divider.right
    anchors.right: parent.right
    margin-top: 6
    margin-left: 12
    margin-right: 14

    Label
      id: formTitle
      anchors.top: parent.top
      anchors.left: parent.left
      font: verdana-11px-rounded
      color: #F072DC
]] .. formPanel("formTrap", trapFields) .. formPanel("formStack", stackFields) .. formPanel("formReta", retaFields)
.. formPanel("formOutros", outrosFields) .. [[

    Label
      id: help
      anchors.top: parent.top
      anchors.left: parent.left
      anchors.right: parent.right
      margin-top: 352
      height: 74
      font: verdana-11px-rounded
      color: #9A9A9A
      text-wrap: true
      text-align: left

    Label
      id: status
      anchors.top: parent.top
      anchors.left: parent.left
      anchors.right: parent.right
      margin-top: 430
      height: 16
      font: verdana-11px-rounded
      color: #FF6B6B

    Button
      id: save
      anchors.top: parent.top
      anchors.left: parent.left
      margin-top: 452
      width: 130
      height: 22
      font: verdana-11px-rounded
      color: #7EE08A
    Button
      id: cancel
      anchors.top: parent.top
      anchors.left: parent.left
      margin-top: 452
      margin-left: 138
      width: 100
      height: 22
      font: verdana-11px-rounded
      text: Novo
    Button
      id: test
      anchors.top: parent.top
      anchors.left: parent.left
      margin-top: 452
      margin-left: 246
      width: 90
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
if BotPanelSkin and BotPanelSkin.grip then BotPanelSkin.grip(window, true) end
if BotPanelSkin then BotPanelSkin.register(window, 69) end

local function child(id) return window:recursiveGetChildById(id) end
local rowsPanel = child("rows")
local hint = child("hint")
local F = {}
for _, id in ipairs({ "formTitle", "formTrap", "formStack", "formReta", "formOutros", "help", "status", "save", "cancel", "test",
    "tabTrap", "tabStack", "tabReta", "tabOutros",
    "tSpell", "tName", "tTotal", "tActive", "tKey", "tCapture", "tKeyClear", "tDist", "tOnlyTarget", "tSpeech", "tSpeechAdd", "tSpeechRows",
    "sSpell", "sName", "sTotal", "sActive", "sKey", "sCapture", "sKeyClear", "sDist", "sSwitch", "sSecondCd", "sKind", "sSecond", "sSecondBox", "sSecondLabel", "sConfirm", "sConfirmLabel", "sShow", "sShowItem", "sShowSecond", "rShow", "tShow", "oShow", "oMulti", "oUses", "oUsesLabel",
    "rSpell", "rTotal", "rHp", "rDist", "rOutfit", "rOutfitNow", "rMove", "rWho", "rDiag", "rSync",
    "oSpell", "oName", "oTotal", "oActive", "oHp", "oDist" }) do F[id] = child(id) end

local trim = PanelKit.trim
local note = PanelKit.noteFor(F.status, RED)

-- ---------------------------------------------------------------- dicas
local function counterTips(p)
    F[p .. "Name"]:setTooltip("Nome do contador que aparece na tela (Time Spell). Vazio = o proprio jutsu.")
    F[p .. "Total"]:setTooltip("Recarga total do jutsu, em segundos. Vai para o contador do Time Spell.")
    F[p .. "Active"]:setTooltip("Quanto tempo o efeito fica ativo, em segundos (0 = sem tempo ativo).")
end
counterTips("t")
counterTips("s")
counterTips("o")
F.tSpell:setTooltip("Nome do jutsu (a fala). Ex.: shouton suishou rousou" .. NL
    .. "Se a mensagem laranja que aparece for DIFERENTE do nome, separe com |  ->  comando | fala laranja" .. NL
    .. "A recarga so conta quando a mensagem laranja aparece (jutsu realmente usado).")
F.tKey:setTooltip("Tecla ou botao do mouse. Fica gravada em MANUAL KEYS (que precisa estar ligado). Vazio = sem tecla.")
F.tCapture:setTooltip("Clique e aperte a tecla, combinacao (ex.: Ctrl+Q) ou botao do mouse (meio/lateral). Esc cancela.")
F.tDist:setTooltip("Usa o jutsu so se o alvo estiver a ate X sqm de voce (1 a 10, padrao 7). Vale para a tecla e para a fala do alvo.")
F.tOnlyTarget:setTooltip("So age enquanto voce estiver atacando um alvo.")
F.tSpeech:setTooltip("Exemplo: kawarimi" .. NL .. "Digite a mensagem laranja e clique em Adicionar. Quando o seu alvo falar QUALQUER uma"
    .. NL .. "das mensagens da lista, o jutsu sai sozinho (precisa do botao JUTSUS ESPECIAIS ligado).")
F.tSpeechAdd:setTooltip("Acrescenta a mensagem a lista. Clique no X de uma mensagem para tirar.")
F.sSpell:setTooltip("Jutsu do stack (o que leva voce ate o alvo). Ex.: shunshin no shisui")
F.sKey:setTooltip("Tecla ou botao do mouse que voce SEGURA para rodar a sequencia. Fica em MANUAL KEYS (sem jutsu: so pausa o combo)." .. NL
    .. "Precisa do botao MANUAL KEYS ligado.")
F.sCapture:setTooltip("Clique e aperte a tecla, combinacao (ex.: Ctrl+Q) ou botao do mouse (meio/lateral). Esc cancela.")
F.sDist:setTooltip("Stack sempre exige um alvo atacado. So age se o alvo estiver a ate X sqm de voce (1 a 10, padrao 7).")
F.sSwitch:setTooltip("Alvo mais longe que isso: usa o STACK. Alvo a ate X sqm (padrao 2): usa o Jutsu 2.")
F.sConfirm:setTooltip("Cole um trecho da mensagem que o jogo mostra quando o item e usado de verdade (em qualquer chat ou mensagem)." .. NL
    .. "Com isso preenchido, o bot fica TENTANDO usar o item enquanto voce segura a tecla e so comeca a contar a recarga quando o trecho aparece." .. NL
    .. "Se o jogo avisar 'Aguarde N segundos para usar ... novamente', ele para e espera esse tempo. Vazio = uma tentativa por recarga.")
F.sSecondCd:setTooltip("Recarga do Jutsu 2, em segundos (padrao 2).")
F.sSecond:setTooltip("Reta/Mundo: o nome do jutsu 2." .. NL .. "Item: o ID do item (numero).")
F.rSpell:setTooltip("Nome do jutsu da reta. Ex.: katon kairyudan no jutsu" .. NL
    .. "Se a mensagem laranja que aparece for DIFERENTE do nome, separe com |  ->  comando | fala laranja" .. NL
    .. "A recarga so conta quando a mensagem laranja aparece (jutsu realmente usado).")
F.rTotal:setTooltip("Recarga da reta em segundos. O bot espera esse tempo antes de usar de novo.")
F.rHp:setTooltip("Usa a reta quando o ALVO estiver com essa % de vida ou menos (100 = sempre).")
F.rDist:setTooltip("Alcance maximo em sqm (1 a 10, padrao 2).")
F.rOutfit:setTooltip("Usa a reta so com esta outfit (ID do visual). 0 ou vazio = qualquer outfit." .. NL
    .. "Exemplo (Madara): duas retas so existem no modo Rikkudou (a transformacao)." .. NL
    .. "Ponha aqui o ID da outfit do Rikkudou e elas so serao usadas nessa forma." .. NL
    .. "Dica: transforme o personagem e clique em Atual para pegar o ID.")
F.rOutfitNow:setTooltip("Pega o ID da outfit que o personagem esta usando agora.")
F.rMove:setTooltip("DESLIGADO: nao anda. Vira para o lado em que o alvo esta e usa a reta, mesmo sem alinhamento exato." .. NL
    .. "LIGADO: alem de virar, da um passo quando o alvo esta no mesmo SQM ou colado na diagonal, para ficar de frente (Face Target V2).")
F.rWho:setTooltip("Quando mover-se sozinho estiver ligado: andar so para ficar de frente de PLAYERS, ou tambem de monstros.")
F.oSpell:setTooltip("Jutsu que so pode ser usado com alvo, mas que funciona como fuga.")
F.oHp:setTooltip("Usa o jutsu quando o SEU HP estiver nessa % ou menos (soma o bonus por atacante, como as Fugas).")
F.oDist:setTooltip("So usa com o alvo a ate X sqm (1 a 10, padrao 7).")
F.test:setTooltip("Lanca o jutsu agora, para conferir se o nome esta certo")

-- ---------------------------------------------------------------- categorias
-- key/capture = a categoria tem tecla (Manual Keys); counter = a categoria cria contador no Time Spell
local CATS = {
    trap = { list = function() return db.traps end, form = "formTrap", tab = "tabTrap", spell = "tSpell", key = true,
        counter = true, title = "TRAP / MUNDO", add = "Adicionar trap",
        help = "Salvar cria tambem o contador no Time Spell e a tecla no Manual Keys; remover aqui remove dos dois." .. NL
        .. "Com o botao JUTSUS ESPECIAIS ligado, a fala laranja do alvo dispara o trap (ex.: kawarimi)." },
    stack = { list = function() return db.stacks end, form = "formStack", tab = "tabStack", spell = "sSpell", key = true,
        counter = true, title = "STACK", add = "Adicionar stack",
        help = "Segure a tecla: alvo longe = usa o stack; alvo perto = usa o Jutsu 2 (se voce escolher um)." .. NL
        .. "Precisa do botao MANUAL KEYS ligado. Jutsu 2 do tipo Reta: vira e anda sozinho (como as Retas)." },
    reta = { list = function() return db.retas end, form = "formReta", tab = "tabReta", spell = "rSpell", title = "RETA",
        add = "Adicionar reta",
        help = "Retas: de cima para baixo, a primeira que se aplica sai (alvo com HP baixo, outfit certa, fora de recarga)." .. NL
        .. "Precisa do botao JUTSUS ESPECIAIS ligado e de um alvo atacado." .. NL
        .. "Mover-se sozinho desligado: vira para o alvo e usa a reta mesmo sem alinhamento exato. Ligado: so sai alinhada e da um passo quando o alvo esta no mesmo SQM ou na diagonal." },
    outros = { list = function() return db.outros end, form = "formOutros", tab = "tabOutros", spell = "oSpell", counter = true,
        title = "OUTRO JUTSU", add = "Adicionar jutsu",
        help = "Jutsu que so existe com alvo mas funciona como fuga. Sai com o seu HP no limite e um alvo ao alcance." .. NL
        .. "Nao entra na lista do painel de Fugas: nao espera outra fuga e nao trava as demais." .. NL
        .. "Precisa do botao JUTSUS ESPECIAIS ligado." },
}
local ORDER = { "trap", "stack", "reta", "outros" }

local category = "trap"
local selected = nil
local rows = {}
local build

local function cat() return CATS[category] end
local function listOf() return cat().list() end

-- ---------------------------------------------------------------- vinculos (Time Spell / Manual Keys)
local function keyList() return (storageProfiles and storageProfiles.keySpells) or {} end

local function keyOf(entry)
    for _, mk in ipairs(keyList()) do
        if mk.especialId == entry.id then return mk end
    end
    return nil
end

local function keyConflict(key, entry)
    for _, mk in ipairs(keyList()) do
        if mk.keyPress == key and mk.especialId ~= entry.id then return mk end
    end
    return nil
end

-- trap: a tecla usa o jutsu; stack: entrada sem jutsu (so pausa o combo; o motor roda a sequencia enquanto a tecla esta segurada)
local function applyKey(entry, key, isStack)
    local keys = keyList()
    local mk = keyOf(entry)
    if key == "" then
        if mk then
            for position, value in ipairs(keys) do
                if value == mk then table.remove(keys, position) break end
            end
            for position, value in ipairs(keys) do value.index = position end
            pcall(Jutsus.save)
        end
        return
    end
    -- o nome do jutsu vai para o Manual Keys (aparece na lista); no Stack a entrada e uma "sequencia": o Manual Keys so pausa o
    -- combo enquanto a tecla esta segurada e quem usa os jutsus (stack e Jutsu 2) e o motor dos Jutsus Especiais
    local only = (not isStack and entry.onlyTarget) and true or nil
    local sequence = isStack and true or nil
    if mk then
        mk.keyPress, mk.spellCast, mk.onlyWithTarget, mk.sequencia = key, entry.spell, only, sequence
    else
        keys[#keys + 1] = { index = #keys + 1, spellCast = entry.spell, keyPress = key, enabled = true, onlyWithTarget = only,
            sequencia = sequence, especialId = entry.id }
    end
    pcall(Jutsus.save)
end

local function tsAll() return TimeSpellConfig and TimeSpellConfig.spells end

local function tsDrop(name)
    local widgets = TimeSpellWidgets
    local widget = widgets and widgets[name]
    if widget then
        pcall(function() widget:destroy() end)
        widgets[name] = nil
    end
end

local function tsMine(entry, name)
    local all = tsAll()
    local found = all and name and all[name]
    if found and found.especialId == entry.id then return found end
    return nil
end

-- outra entrada (de qualquer aba) com o MESMO jutsu: ela passa a ser a dona do contador em vez dele ser apagado
local function otherEntryWithSpell(spell, ignoreId)
    for _, list in ipairs({ db.traps, db.stacks, db.outros }) do
        for _, value in ipairs(list) do
            if value.id ~= ignoreId and value.spell == spell then return value end
        end
    end
    return nil
end

-- cria/atualiza o contador do Time Spell. Devolve um aviso se ja existia um contador do usuario para o jutsu.
-- centro da tela do jogo (onde os contadores nascem quando sao ligados pela primeira vez, para serem faceis de achar)
local function screenCenter()
    local ok, x, y = pcall(function()
        local root = g_ui.getRootWidget()
        return math.floor(root:getWidth() / 2 - 50), math.floor(root:getHeight() / 2 - 10)
    end)
    if ok and type(x) == "number" and type(y) == "number" then return math.max(0, x), math.max(0, y) end
    return 400, 300
end

local function applyTimeSpell(entry, oldSpell, recenter)
    local all = tsAll()
    if not all then return nil end
    local mine = tsMine(entry, oldSpell) or tsMine(entry, entry.spell)
    local other = all[entry.spell]
    if other and other ~= mine then
        if other.especialId and otherEntryWithSpell(entry.spell, entry.id) then   -- mesmo jutsu em outra tecla: dividem o contador
            -- o contador compartilhado aparece se QUALQUER uma das entradas quiser mostra-lo (antes a dona o escondia sozinha)
            if entry.showCounter ~= false then other.enabled = true end
            pcall(timeSpellConfigSave)
            return nil
        end
        return "Ja existe um contador do Time Spell para esse jutsu: mantido como estava."
    end
    local total, active = math.floor(entry.total * 1000 + 0.5), math.floor((entry.active or 0) * 1000 + 0.5)
    if mine then
        if mine.spell ~= entry.spell then
            all[mine.spell] = nil
            tsDrop(mine.spell)
            all[entry.spell] = mine
        end
        mine.spell, mine.onScreen, mine.activeTime, mine.totalTime = entry.spell, entry.onScreen, active, total
        mine.enabled = entry.showCounter ~= false   -- mostrar ou esconder o contador na tela
        if recenter then   -- ligado agora: volta para o centro da tela (nao se perde fora da area visivel)
            mine.x, mine.y = screenCenter()
            local widget = TimeSpellWidgets and TimeSpellWidgets[mine.spell]
            if widget then pcall(function() widget:setPosition({ x = mine.x, y = mine.y }) end) end
        end
    else
        local count = 0
        for _ in pairs(all) do count = count + 1 end
        local x, y = screenCenter()
        all[entry.spell] = { index = count + 1, spell = entry.spell, onScreen = entry.onScreen, activeTime = active, activeCd = 0,
            totalTime = total, totalCd = 0, x = x, y = y, enabled = entry.showCounter ~= false, especialId = entry.id }
    end
    pcall(timeSpellConfigSave)
    return nil
end

local function removeTimeSpell(entry)
    local all = tsAll()
    if not all then return end
    local names = {}
    for name, value in pairs(all) do
        if value.especialId == entry.id then
            local successor = otherEntryWithSpell(name, entry.id)
            if successor then
                value.especialId = successor.id   -- o contador continua, agora do outro jutsu repetido
            else
                names[#names + 1] = name
            end
        end
    end
    for _, name in ipairs(names) do
        all[name] = nil
        tsDrop(name)
    end
    if #names > 0 then
        local ordered = {}
        for _, value in pairs(all) do ordered[#ordered + 1] = value end
        table.sort(ordered, function(a, b) return (a.index or 0) < (b.index or 0) end)
        for position, value in ipairs(ordered) do value.index = position end
        pcall(timeSpellConfigSave)
    end
end

-- ---------------------------------------------------------------- linhas
local ROW = [[
UIWidget
  height: 44
  background-color: #FFFFFF12
  focusable: true
  draggable: true
  UIWidget
    id: badge
    phantom: true
    anchors.top: parent.top
    anchors.bottom: parent.bottom
    anchors.left: parent.left
    width: 96
    background-color: #00000066
  Label
    id: caption
    phantom: true
    anchors.top: parent.top
    anchors.left: parent.left
    margin-top: 5
    width: 96
    font: verdana-11px-rounded
    text-align: center
    color: #9A9A9A
  Label
    id: key
    phantom: true
    anchors.top: parent.top
    anchors.left: parent.left
    margin-top: 22
    width: 96
    font: verdana-11px-rounded
    text-align: center
    color: #F072DC
  Label
    id: name
    phantom: true
    anchors.top: parent.top
    anchors.left: badge.right
    anchors.right: parent.right
    margin-top: 6
    margin-left: 8
    margin-right: 66
    font: verdana-11px-rounded
    text-align: left
    color: #FFFFFF
  Label
    id: tags
    phantom: true
    anchors.top: name.bottom
    anchors.left: badge.right
    anchors.right: parent.right
    margin-top: 4
    margin-left: 8
    font: verdana-11px-rounded
    text-align: left
    color: #9A9A9A
  Button
    id: rm
    text: X
    anchors.top: parent.top
    anchors.right: parent.right
    margin-top: 6
    margin-right: 6
    size: 20 18
    color: #FF5555
    font: verdana-11px-rounded
  Button
    id: en
    text: ON
    anchors.top: parent.top
    anchors.right: rm.left
    margin-top: 6
    margin-right: 3
    size: 32 18
    font: verdana-11px-rounded
]]

local KINDS = { "none", "reta", "mundo", "item", "itemAlvo" }
local KIND_TEXT = { none = "Sem Jutsu 2", reta = "Reta", mundo = "Mundo", item = "Item (em mim)", itemAlvo = "Item (no alvo)" }
local KIND_LABEL = { reta = "Nome do jutsu da reta", mundo = "Nome do jutsu do mundo", item = "ID do item (em voce)",
    itemAlvo = "ID do item (no alvo)" }
local kindByText = {}
for kind, text in pairs(KIND_TEXT) do kindByText[text] = kind end

local function paintRow(row)
    local entry = row.entry
    local tags = {}
    row.name:setText(firstLetterUpper(tostring(entry.spell or "")))
    if category == "trap" or category == "stack" then
        local mk = keyOf(entry)
        row.caption:setText("TECLA")
        row.key:setText(mk and ("[ " .. tostring(mk.keyPress) .. " ]") or "sem tecla")
        tags[#tags + 1] = "ate " .. tostring(entry.dist or 7) .. " sqm"
        if entry.onlyTarget then tags[#tags + 1] = "so alvo" end
        if category == "trap" then
            local spoken = entry.speeches or ((entry.speech and entry.speech ~= "") and { entry.speech }) or {}
            if #spoken > 0 then tags[#tags + 1] = "fala: " .. table.concat(spoken, ", ") end
        end
        if category == "stack" and entry.second and entry.second ~= "none" then
            local second = (entry.second == "item" or entry.second == "itemAlvo") and ("item " .. tostring(entry.itemId))
                or (entry.second .. " " .. tostring(entry.secondSpell or ""))
            tags[#tags + 1] = "+ " .. second
        end
    elseif category == "reta" then
        row.caption:setText("ALVO COM")
        row.key:setText("HP <= " .. tostring(entry.hp or 100) .. "%")
        tags[#tags + 1] = entry.move and ((entry.moveWho == "ambos") and "anda (players e mobs)" or "anda (so players)") or "so vira"
        if (tonumber(entry.outfit) or 0) > 0 then tags[#tags + 1] = "outfit " .. tostring(entry.outfit) end
    else
        row.caption:setText("MEU HP")
        row.key:setText("<= " .. tostring(entry.hp or 30) .. "%")
        tags[#tags + 1] = "alvo ate " .. tostring(entry.dist or 7) .. " sqm"
        tags[#tags + 1] = "recarga " .. tostring(entry.total or "?") .. "s"
        if entry.multi then tags[#tags + 1] = "multi x" .. tostring(entry.uses or 2) end
    end
    row.tags:setText(table.concat(tags, " | "))
    row.en:setText(entry.enabled and "ON" or "OFF")
    row.en:setColor(entry.enabled and GREEN or GRAY)
    row.widget:setBackgroundColor(entry == selected and "#FFFFFF38" or "#FFFFFF12")
end

-- ---------------------------------------------------------------- formulario
-- "comando | fala laranja": o que vem depois do "|" e a mensagem laranja que confirma o jutsu (quando e diferente do comando)
local function splitSpell(text)
    text = trim(text):lower()
    local cast, orange = text:match("^(.-)%s*|%s*(.-)$")
    if cast then return trim(cast), trim(orange) ~= "" and trim(orange) or nil end
    return text, nil
end

local function spellText(entry)
    if entry.orange and entry.orange ~= "" then return tostring(entry.spell or "") .. " | " .. entry.orange end
    return tostring(entry.spell or "")
end

local capturing = false
local capturedKey = ""

-- ---------------------------------------------------------------- falas do trap (mini lista)
local speechItems = {}   -- falas do trap em edicao
local SPEECH_ROW = [[
UIWidget
  height: 18
  background-color: #FFFFFF12
  Label
    id: text
    phantom: true
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.verticalCenter: parent.verticalCenter
    margin-left: 6
    margin-right: 24
    font: verdana-11px-rounded
    text-align: left
    color: #FFFFFF
  Button
    id: rm
    text: X
    anchors.right: parent.right
    anchors.verticalCenter: parent.verticalCenter
    margin-right: 2
    size: 18 14
    color: #FF5555
    font: verdana-11px-rounded
]]

local function rebuildSpeech()
    for _, child in ipairs(F.tSpeechRows:getChildren()) do child:destroy() end
    if #speechItems == 0 then
        PanelKit.emptyLabel(F.tSpeechRows, "Nenhuma fala. Digite acima e clique em Adicionar.")
        return
    end
    for position, speech in ipairs(speechItems) do
        local row = setupUI(SPEECH_ROW, F.tSpeechRows)
        row.text:setText(speech)
        row.rm.onClick = function()
            table.remove(speechItems, position)
            rebuildSpeech()
        end
    end
end

local function addSpeech()   -- passa o que esta digitado para a lista (sem repetir)
    local speech = trim(F.tSpeech:getText()):lower()
    if speech == "" then return false end
    for _, existing in ipairs(speechItems) do
        if existing == speech then F.tSpeech:setText("") return false end
    end
    speechItems[#speechItems + 1] = speech
    F.tSpeech:setText("")
    rebuildSpeech()
    return true
end

local function setCapturing(on)
    capturing = on
    for _, id in ipairs({ "tCapture", "sCapture" }) do
        F[id]:setText(on and "Aperte a tecla... (Esc)" or "Capturar")
        F[id]:setColor(on and accent or "#FFCA70")
    end
end

local function setKey(text)
    capturedKey = text or ""
    F.tKey:setText(capturedKey)
    F.sKey:setText(capturedKey)
end

local function setFlag(widget, value)
    widget.flag = value and true or false
    widget:setOn(widget.flag)
end

local function setWho(value)   -- "players" | "ambos"
    F.rWho.who = value
    F.rWho:setText(value == "ambos" and "Players e mobs" or "So players")
end

local settingKind = false
local SYNC_MODES = { "meio", "fim", "livre" }
local SYNC_TEXT = { meio = "Meio do combo", fim = "Fim do combo", livre = "Sem sincronia (sai na hora)" }
local syncByText = {}
for mode, text in pairs(SYNC_TEXT) do syncByText[text] = mode end
for _, mode in ipairs(SYNC_MODES) do F.rSync:addOption(SYNC_TEXT[mode]) end
local settingSync = false
local function setSync(mode)
    mode = SYNC_TEXT[mode] and mode or "meio"
    F.rSync.mode = mode
    settingSync = true
    F.rSync:setCurrentOption(SYNC_TEXT[mode], true)
    settingSync = false
end
F.rSync.onOptionChange = function(widget, text)
    if settingSync then return end
    F.rSync.mode = syncByText[text] or "meio"
end
F.rSync:setTooltip("Meio do combo (padrao): a reta sai depois de metade dos jutsus do combo e segura o combo por um instante, em vez de brigar com ele pelo exhaust."
    .. NL .. "Fim do combo: sai depois do ultimo jutsu da lista. Sem sincronia: sai assim que as condicoes batem (pode falhar por exhaust com o combo ligado)."
    .. NL .. "Sem o botao COMBO ligado ela sai na hora. Se o combo nao chegar na posicao em 3 s, ela sai mesmo assim.")

local function setMulti(on)   -- Outros: multi uso mostra o campo "usos ate a recarga"
    setFlag(F.oMulti, on)
    F.oUses:setVisible(on)
    F.oUsesLabel:setVisible(on)
end

local function setKind(value)   -- escolhe o tipo do Jutsu 2 e mostra/esconde as opcoes dele
    value = KIND_TEXT[value] and value or "none"
    F.sKind.kind = value
    settingKind = true
    F.sKind:setCurrentOption(KIND_TEXT[value], true)
    settingKind = false
    F.sSecondBox:setVisible(value ~= "none")
    local isItem = value == "item" or value == "itemAlvo"
    F.sConfirm:setVisible(isItem)
    F.sConfirmLabel:setVisible(isItem)
    F.sShowItem:setVisible(isItem)
    F.sShowSecond:setVisible(value == "reta" or value == "mundo")
    if value ~= "none" then F.sSecondLabel:setText(KIND_LABEL[value]) end
end

local function showCategory()
    for _, key in ipairs(ORDER) do
        F[CATS[key].form]:setVisible(key == category)
        F[CATS[key].tab]:setOn(key == category)
    end
    F.help:setText(cat().help)
end

local function clearForm()
    selected = nil
    setCapturing(false)
    setKey("")
    for _, id in ipairs({ "tSpell", "tName", "tTotal", "tActive", "tSpeech", "sSpell", "sName", "sTotal", "sActive", "sSecond",
        "rSpell", "oSpell", "oName", "oTotal", "oActive" }) do F[id]:setText("") end
    speechItems = {}
    rebuildSpeech()
    F.tDist:setText("7")
    F.sDist:setText("7")
    F.sSwitch:setText("2")
    F.sSecondCd:setText("2")
    F.sConfirm:setText("")
    F.oUses:setText("3")
    setFlag(F.tShow, true)
    setFlag(F.sShow, true)
    setFlag(F.sShowItem, true)
    setFlag(F.sShowSecond, false)
    setFlag(F.rShow, false)
    setFlag(F.oShow, true)
    setMulti(false)
    F.rDist:setText("2")
    F.rHp:setText("50")
    F.rTotal:setText("2")
    F.rOutfit:setText("0")
    F.oHp:setText("30")
    F.oDist:setText("7")
    setFlag(F.tOnlyTarget, false)
    setFlag(F.rMove, false)
    setWho("players")
    setSync("meio")
    setKind("none")
    F.formTitle:setText("NOVO: " .. cat().title)
    F.save:setText(cat().add)
    F.cancel:setVisible(false)
end

local function loadForm(entry)
    setCapturing(false)
    if category == "trap" then
        F.tSpell:setText(spellText(entry))
        F.tName:setText(tostring(entry.onScreen or ""))
        F.tTotal:setText(tostring(entry.total or ""))
        F.tActive:setText(tostring(entry.active or 0))
        F.tDist:setText(tostring(entry.dist or 7))
        setFlag(F.tShow, entry.showCounter ~= false)
        F.tSpeech:setText("")
        speechItems = {}
        for _, speech in ipairs(entry.speeches or ((entry.speech and entry.speech ~= "") and { entry.speech }) or {}) do
            speechItems[#speechItems + 1] = speech
        end
        rebuildSpeech()
        setFlag(F.tOnlyTarget, entry.onlyTarget)
        local mk = keyOf(entry)
        setKey(mk and tostring(mk.keyPress or "") or "")
    elseif category == "stack" then
        F.sSpell:setText(spellText(entry))
        setFlag(F.sShow, entry.showCounter ~= false)
        setFlag(F.sShowItem, entry.showItem ~= false)
        setFlag(F.sShowSecond, entry.showSecond == true)
        F.sName:setText(tostring(entry.onScreen or ""))
        F.sTotal:setText(tostring(entry.total or ""))
        F.sActive:setText(tostring(entry.active or 0))
        F.sDist:setText(tostring(entry.dist or 7))
        F.sSwitch:setText(tostring(entry.switch or 2))
        F.sSecondCd:setText(tostring(entry.secondCd or 2))
        F.sConfirm:setText(tostring(entry.confirmText or ""))
        setKind(entry.second or "none")
        local isItem = entry.second == "item" or entry.second == "itemAlvo"
        F.sSecond:setText(tostring(isItem and (entry.itemId or "") or (entry.secondSpell or "")))
        local mk = keyOf(entry)
        setKey(mk and tostring(mk.keyPress or "") or "")
    elseif category == "reta" then
        F.rSpell:setText(spellText(entry))
        F.rTotal:setText(tostring(entry.total or ""))
        F.rHp:setText(tostring(entry.hp or 100))
        F.rDist:setText(tostring(entry.dist or 2))
        F.rOutfit:setText(tostring(entry.outfit or 0))
        setFlag(F.rMove, entry.move)
        setFlag(F.rShow, entry.showCounter == true)
        setWho(entry.moveWho == "ambos" and "ambos" or "players")
        setSync(entry.sync)
    else
        F.oSpell:setText(spellText(entry))
        setFlag(F.oShow, entry.showCounter ~= false)
        F.oUses:setText(tostring(entry.uses or 3))
        setMulti(entry.multi == true)
        F.oName:setText(tostring(entry.onScreen or ""))
        F.oTotal:setText(tostring(entry.total or ""))
        F.oActive:setText(tostring(entry.active or 0))
        F.oHp:setText(tostring(entry.hp or 30))
        F.oDist:setText(tostring(entry.dist or 7))
    end
    F.formTitle:setText("EDITANDO: " .. cat().title)
    F.save:setText("Salvar alteracoes")
    F.cancel:setVisible(true)
end

local function choose(entry)
    selected = entry
    for _, row in ipairs(rows) do paintRow(row) end
    loadForm(entry)
    note("")
end

onKeyPress(function(keys)
    if not capturing then return end
    local name = tostring(keys or "")
    if name == "Escape" then
        setCapturing(false)
        return note("Captura cancelada.")
    end
    if name == "" or name == "Ctrl" or name == "Shift" or name == "Alt" then return end
    setKey(name)
    setCapturing(false)
    note("Tecla capturada: " .. name, GREEN)
end)

macro(20, function()   -- botoes do mouse (3 em diante; esquerdo/direito ficam livres para clicar na interface)
    if not capturing then return end
    for n = 3, 12 do
        local ok, held = pcall(function() return g_mouse and g_mouse.isPressed(n) end)
        if ok and held then
            local prefix = ""
            for _, mod in ipairs({ "Ctrl", "Shift", "Alt" }) do
                local okm, down = pcall(function() return isKeyPressed and isKeyPressed(mod) end)
                if okm and down then prefix = prefix .. mod .. "+" end
            end
            local name = prefix .. "Mouse" .. n
            setKey(name)
            setCapturing(false)
            note("Botao do mouse capturado: " .. name, GREEN)
            return
        end
    end
end)

for _, id in ipairs({ "tCapture", "sCapture" }) do
    F[id].onClick = function()
        setCapturing(not capturing)
        if capturing then note("Aperte a tecla (ou combinacao) que quer usar.", CYAN) else note("") end
    end
end
for _, id in ipairs({ "tKeyClear", "sKeyClear" }) do
    F[id].onClick = function()
        setCapturing(false)
        setKey("")
    end
end
F.tOnlyTarget.onClick = function() setFlag(F.tOnlyTarget, not F.tOnlyTarget.flag) end
for _, id in ipairs({ "tShow", "sShow", "sShowItem", "sShowSecond", "rShow", "oShow" }) do
    F[id].onClick = function() setFlag(F[id], not F[id].flag) end
end
F.oMulti.onClick = function() setMulti(not F.oMulti.flag) end
F.tShow:setTooltip("Mostra ou esconde o contador de recarga deste jutsu na tela (o Time Spell). A contagem continua por dentro.")
F.sShow:setTooltip("Mostra ou esconde o contador de recarga do stack na tela. Esconda se ele carrega rapido e nao precisa aparecer.")
F.sShowItem:setTooltip("Mostra ou esconde o contador do item (ex.: Nuibari) na tela. Esconda se o jogo ja mostra a recarga dele.")
F.rShow:setTooltip("Mostra na tela o contador de recarga desta reta (Time Spell). Desligado por padrao.")
F.sShowSecond:setTooltip("Mostra na tela o contador de recarga do Jutsu 2 (reta ou mundo) do stack. Desligado por padrao.")
F.oShow:setTooltip("Mostra ou esconde o contador de recarga deste jutsu na tela.")
F.oMulti:setTooltip("Jutsu de varios usos: a recarga base so comeca a contar depois do jutsu ser usado X vezes." .. NL
    .. "Se ele ficar mais de 5 s sem ser usado antes de completar os usos, a recarga ja comeca a contar (e assim que o jogo funciona).")
F.oUses:setTooltip("Quantos usos o jutsu tem antes da recarga base comecar (2 a 30).")
F.tSpeechAdd.onClick = function()
    if addSpeech() then
        note("Fala adicionada (" .. #speechItems .. " na lista). Clique em Adicionar trap / Salvar para gravar o jutsu.", GREEN)
    else
        note("Digite a mensagem laranja antes de clicar em Adicionar (ou ela ja esta na lista).")
    end
end
F.rMove.onClick = function() setFlag(F.rMove, not F.rMove.flag) end
F.rWho.onClick = function() setWho(F.rWho.who == "ambos" and "players" or "ambos") end
for _, kind in ipairs(KINDS) do F.sKind:addOption(KIND_TEXT[kind]) end
F.sKind.onOptionChange = function(widget, text)
    if settingKind then return end
    setKind(kindByText[text] or "none")
end
F.sKind:setTooltip("Jutsu usado logo depois do stack, quando o alvo estiver perto." .. NL
    .. "Reta: vira/anda e usa. Mundo: fala o jutsu. Item: usa o item (por ID) em voce ou no alvo." .. NL
    .. "Escolha um tipo para ver as opcoes (nome/ID, distancia e recarga).")
-- "Atual": o cliente guarda mais de um numero para a outfit (type e auxType). Cada clique pega o proximo numero (diferente de 0)
-- e o aviso mostra todos, para escolher o certo. A reta vale se qualquer um dos dois (type ou auxType) bater.
local outfitPick = 0
F.rOutfitNow.onClick = function()
    local info = Especiais.outfitInfo()
    local usable, all = {}, {}
    for _, field in ipairs(info) do
        all[#all + 1] = field.key .. "=" .. field.value
        if field.value >= 100 then usable[#usable + 1] = field end
    end
    F.help:setText("CAMPOS DA OUTFIT ATUAL (a reta vale se o ID bater com qualquer um):" .. NL .. (#all > 0 and table.concat(all, NL) or "(nao consegui ler)"))
    -- a caixa e pequena: a lista completa tambem vai para storage/outfit_atual.txt (acumula as ultimas leituras)
    pcall(function()
        local path = configDir .. "/storage/outfit_atual.txt"
        local previous = g_resources.fileExists(path) and g_resources.readFileContents(path) or ""
        local blocks = {}
        for block in (previous .. "\n"):gmatch("(.-)\n==========\n") do blocks[#blocks + 1] = block end
        local ok, raw = pcall(function() return g_game.getLocalPlayer():getOutfit() end)
        local lines = { os.date("%d/%m %H:%M:%S") .. "  jogador: " .. tostring(player:getName()) }
        if ok and type(raw) == "table" then
            local keys = {}
            for key in pairs(raw) do keys[#keys + 1] = tostring(key) end
            table.sort(keys)
            for _, key in ipairs(keys) do lines[#lines + 1] = "  " .. key .. " = " .. tostring(raw[key]) end
        else
            lines[#lines + 1] = "  (nao consegui ler a outfit)"
        end
        blocks[#blocks + 1] = table.concat(lines, "\n")
        while #blocks > 12 do table.remove(blocks, 1) end
        g_resources.writeFileContents(path, table.concat(blocks, "\n==========\n") .. "\n==========\n")
    end)
    if #usable == 0 then return note("Nao achei um ID de outfit acima de 100 (veja a caixa de ajuda).") end
    outfitPick = outfitPick % #usable + 1
    local chosen = usable[outfitPick]
    F.rOutfit:setText(tostring(chosen.value))
    note("Campo " .. chosen.key .. " = " .. chosen.value .. (#usable > 1 and "  (clique de novo para o proximo campo)" or ""), GREEN)
end

local function number(widget, default, low, high)
    local value = tonumber((trim(widget:getText()):gsub(",", ".")))
    if value == nil then value = default end
    return math.max(low, math.min(high, value))
end

-- Repetido = mesmo jutsu E (nas abas com tecla: Traps e Stack) a mesma tecla. O mesmo jutsu com outra tecla pode entrar de novo.
local function duplicateSpell(spell, ignore, key)
    for _, entry in ipairs(listOf()) do
        if entry ~= ignore and entry.spell == spell then
            if key == nil then return true end   -- aba sem tecla: so o jutsu conta
            local linked = keyOf(entry)
            if (linked and linked.keyPress or "") == key then return true end
        end
    end
    return false
end

-- leitura comum de jutsu/nome/recarga/dura (Traps, Stack e Outros)
local function readCounter(p, spellLabel)
    local spell, orange = splitSpell(F[p .. "Spell"]:getText())
    if spell == "" then return nil, "Digite " .. spellLabel .. "." end
    local total = tonumber((trim(F[p .. "Total"]:getText()):gsub(",", ".")))
    if not total or total <= 0 then return nil, "Informe a recarga em segundos (maior que 0)." end
    local name = trim(F[p .. "Name"]:getText())
    if name == "" then name = firstLetterUpper(spell) end
    return { spell = spell, orange = orange, onScreen = name, total = total, active = math.max(0, number(F[p .. "Active"], 0, 0, 3600)) }
end

local READ = {}
function READ.trap()
    local data, problem = readCounter("t", "o jutsu")
    if not data then return nil, problem end
    data.showCounter = F.tShow.flag == true
    data.dist = math.floor(number(F.tDist, 7, 1, 10))
    data.onlyTarget = F.tOnlyTarget.flag == true
    addSpeech()   -- o que ficou digitado e nao foi adicionado tambem entra
    data.speeches = {}
    for _, speech in ipairs(speechItems) do data.speeches[#data.speeches + 1] = speech end
    return data
end

function READ.stack()
    local data, problem = readCounter("s", "o jutsu do stack")
    if not data then return nil, problem end
    data.dist = math.floor(number(F.sDist, 7, 1, 10))
    data.showCounter = F.sShow.flag == true
    data.showItem = F.sShowItem.flag == true
    data.showSecond = F.sShowSecond.flag == true
    data.second = F.sKind.kind or "none"
    if data.second == "none" then return data end
    data.switch = math.floor(number(F.sSwitch, 2, 1, 10))
    data.secondCd = math.max(0, number(F.sSecondCd, 2, 0, 3600))
    local second = trim(F.sSecond:getText())
    if data.second == "item" or data.second == "itemAlvo" then
        local id = tonumber(second)
        if not id or id < 100 then return nil, "Informe o ID do item do Jutsu 2 (numero)." end
        data.itemId = math.floor(id)
        data.confirmText = trim(F.sConfirm:getText()):lower()
    else
        if second == "" then return nil, "Digite o nome do Jutsu 2." end
        data.secondSpell = second:lower()
    end
    return data
end

function READ.reta()
    local spell, orange = splitSpell(F.rSpell:getText())
    if spell == "" then return nil, "Digite o jutsu da reta." end
    return { spell = spell, orange = orange, total = math.max(0, number(F.rTotal, 2, 0, 3600)), hp = math.floor(number(F.rHp, 50, 1, 100)),
        dist = math.floor(number(F.rDist, 2, 1, 10)), outfit = math.max(0, math.floor(number(F.rOutfit, 0, 0, 100000))),
        move = F.rMove.flag == true, moveWho = F.rWho.who == "ambos" and "ambos" or "players", sync = F.rSync.mode or "meio",
        showCounter = F.rShow.flag == true }
end

function READ.outros()
    local data, problem = readCounter("o", "o jutsu")
    if not data then return nil, problem end
    data.hp = math.floor(number(F.oHp, 30, 1, 100))
    data.dist = math.floor(number(F.oDist, 7, 1, 10))
    data.showCounter = F.oShow.flag == true
    data.multi = F.oMulti.flag == true
    data.uses = math.floor(number(F.oUses, 3, 2, 30))
    return data
end

F.save.onClick = function()
    local data, problem = READ[category]()
    if not data then return note(problem) end
    if duplicateSpell(data.spell, selected, cat().key and capturedKey or nil) then
        return note(cat().key and "Esse jutsu ja esta na lista com essa mesma tecla (use outra tecla para repetir o jutsu)."
            or "Esse jutsu ja esta na lista. Selecione-o para editar.")
    end
    local entry = selected
    local oldSpell = entry and entry.spell
    local oldSecond = entry and entry.secondSpell
    local wasShown = entry ~= nil and (category == "reta" and entry.showCounter == true or (category ~= "reta" and entry.showCounter ~= false))
    local wasShownSecond = entry ~= nil and entry.showSecond == true
    local current = cat()
    if current.key then
        local conflict = capturedKey ~= "" and keyConflict(capturedKey, entry or { id = -1 })
        if conflict then
            local other = trim(conflict.spellCast)
            return note("A tecla " .. capturedKey .. " ja esta em uso" .. (other ~= "" and (" por " .. other) or "") .. " (Manual Keys).")
        end
    end
    if not entry then
        entry = { id = Especiais.newId(), enabled = true }
        local list = listOf()
        list[#list + 1] = entry
    end
    for k, v in pairs(data) do entry[k] = v end
    if category == "trap" then entry.speech = nil end   -- formato antigo (uma fala so): agora e a lista
    if category == "stack" then   -- o 2o passo e jutsu OU item: limpa o que nao vale mais
        if entry.second ~= "item" and entry.second ~= "itemAlvo" then entry.confirmText = nil end
        if entry.second == "none" then entry.secondSpell, entry.itemId = nil, nil
        elseif entry.second == "item" or entry.second == "itemAlvo" then entry.secondSpell = nil else entry.itemId = nil end
    end
    local warning
    if current.key then applyKey(entry, capturedKey, category == "stack") end
    if current.counter then warning = applyTimeSpell(entry, oldSpell, not wasShown and entry.showCounter ~= false) end
    if category == "reta" then   -- contador da reta (so existe se o botao estiver ligado)
        if entry.showCounter then
            warning = applyTimeSpell({ id = entry.id, spell = entry.spell, onScreen = firstLetterUpper(entry.spell), total = math.max(entry.total, 1),
                active = 0, showCounter = true }, oldSpell, not wasShown) or warning
    else
        removeTimeSpell(entry)
    end
    elseif category == "stack" then   -- contador do Jutsu 2 (reta ou mundo)
        local second = { id = tostring(entry.id) .. "b" }
        local kind = entry.second
        if entry.showSecond and (kind == "reta" or kind == "mundo") and entry.secondSpell then
            warning = applyTimeSpell({ id = second.id, spell = entry.secondSpell, onScreen = "J2 " .. firstLetterUpper(entry.secondSpell),
                total = math.max(entry.secondCd or 1, 1), active = 0, showCounter = true }, oldSecond, not wasShownSecond) or warning
        else
            removeTimeSpell(second)
        end
    end
    if selected then
        for _, row in ipairs(rows) do paintRow(row) end
        return note(warning or "Alteracoes salvas.", warning and RED or GREEN)
    end
    build()
    clearForm()
    note(warning or "Adicionado.", warning and RED or GREEN)
end

-- diagnostico da reta: com o alvo atacado, mostra qual condicao esta impedindo a reta de sair (usa a reta selecionada ou o formulario)
F.rDiag:setTooltip("Ataque um alvo e clique: mostra, uma a uma, as condicoes da reta (botao ligado, alvo, HP, outfit, recarga, alcance, alinhamento).")
F.rDiag.onClick = function()
    local reta = selected
    if not reta then
        local data, problem = READ.reta()
        if not data then return note(problem) end
        reta = data
        reta.enabled, reta.id = true, -1
    end
    F.help:setText("DIAGNOSTICO DA RETA:" .. NL .. Especiais.explainReta(reta))
end

F.cancel.onClick = function()
    clearForm()
    for _, row in ipairs(rows) do paintRow(row) end
    note("")
end

F.test.onClick = function()
    local spell = splitSpell(F[cat().spell]:getText())
    if spell == "" then return note("Digite o jutsu para testar.") end
    say(spell)
    note("Testando: " .. spell, GREEN)
end

-- ---------------------------------------------------------------- lista
local function makeRow(entry)
    local widget = setupUI(ROW, rowsPanel)
    local row = { widget = widget, entry = entry }
    for _, id in ipairs({ "caption", "key", "name", "tags", "rm", "en" }) do row[id] = widget:recursiveGetChildById(id) end
    widget.row = row
    rows[#rows + 1] = row

    widget.onClick = function() choose(entry) end
    row.en.onClick = function()
        entry.enabled = not entry.enabled
        paintRow(row)
    end
    row.en:setTooltip("Ligar/desligar")
    row.rm:setTooltip("Remover (clique duas vezes)")
    PanelKit.confirmClick(row.rm, function()
        local list = listOf()
        for position, value in ipairs(list) do
            if value == entry then table.remove(list, position) break end
        end
        local current = cat()
        if current.key then applyKey(entry, "", category == "stack") end
        if current.counter or category == "reta" then removeTimeSpell(entry) end
        if category == "stack" then removeTimeSpell({ id = tostring(entry.id) .. "b" }) end
        if selected == entry then clearForm() end
        build()
    end)

    PanelKit.enableReorder(widget, rowsPanel, {
        onDrop = function(ordered) PanelKit.replaceOrder(listOf(), ordered) end,
    })

    paintRow(row)
    return row
end

build = function()
    for _, widget in ipairs(rowsPanel:getChildren()) do widget:destroy() end
    rows = {}
    local list = listOf()
    for _, entry in ipairs(list) do makeRow(entry) end
    if #list == 0 then PanelKit.emptyLabel(rowsPanel, "Nada aqui ainda. Use o formulario ao lado.") end
end

local function setCategory(value)
    category = value
    showCategory()
    clearForm()
    build()
    note("")
end
for _, key in ipairs(ORDER) do
    F[CATS[key].tab].onClick = function() setCategory(key) end
end

local function updateHint()
    local on = db.on == true
    hint:setText((on and "JUTSUS ESPECIAIS ligado." or "JUTSUS ESPECIAIS DESLIGADO (ligue no botao da aba).") .. NL
        .. "ON/OFF liga a linha | X remove | arraste para ordenar")
    hint:setColor(on and GREEN or RED)
end

local function close()
    setCapturing(false)
    window:hide()
end
child("closeButton").onClick = close
child("closeX").onClick = close

local function open()
    showCategory()
    clearForm()
    build()
    note("")
    updateHint()
    window:show()
    window:raise()
    window:focus()
end

-- botao direito em JUTSUS ESPECIAIS abre este painel; clique normal fecha
especiaisIcon.onMouseRelease = function(widget, mousePos, mouseButton)
    if mouseButton == 2 then
        local ok, err = pcall(open)
        if not ok then warn("[Jutsus Especiais] erro ao abrir o painel: " .. tostring(err)) end
    else
        window:hide()
    end
end

macro(500, function()
    if window:isVisible() then updateHint() end
end)
