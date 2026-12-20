-- Botao COMBO (aba Main), icone na tela e texto de recarga de cada jutsu.
-- O painel de edicao esta em paineis/combo.lua; a medicao de recarga em cd_finder.lua.
local isOn = storage['iconScripts']

comboIcon = createLoaderWidget([[
Panel
  height: 20
  BotSwitch
    id: title
    anchors.centerIn: parent
    text-align: center
    width: 130
    text: COMBO
    $on:
      color: ]] .. corText .. [[

    $!on:
      color: #FFFFFF
    image-source:
    font: verdana-11px-rounded
]])

-- Cria��o do �cone do combo com item visual
comboIconWidget = addIcon("ComboIcon", {
    item = 3570,           -- ID do item (voc� pode alterar)
    moveable = true,
    switchable = false,    -- Desativa o switch padr�o para evitar o "ON"/"OFF"
}, function(widget)
    -- Alterna o estado
    storage['iconScripts'].comboMacro = not storage['iconScripts'].comboMacro

    -- Atualiza a apar�ncia baseada no estado
    updateComboIconAppearance(widget)

    -- Mant�m sincronia com outros elementos
    if comboIcon and comboIcon.title then
        comboIcon.title:setOn(storage['iconScripts'].comboMacro)
    end

    -- Salva as configura��es
    Jutsus.save()
end)

-- Fun��o para atualizar a apar�ncia do �cone
function updateComboIconAppearance(widget)
    local isActive = storage['iconScripts'].comboMacro
    widget:setColor(isActive and "#00FF00" or "#FFF000")

    -- Texto colorido din�mico
    if isActive then
        widget.text:setColoredText({"Combo","green"})
    else
        widget.text:setColoredText({"Combo","red"})
    end

    -- Voc� pode adicionar aqui outras altera��es visuais
end

-- Configura��o inicial
storage['iconScripts'].comboMacro = storage['iconScripts'].comboMacro
updateComboIconAppearance(comboIconWidget)

comboIcon.title:setOn(isOn.comboMacro)
comboIcon.title.onClick = function(widget)
    isOn.comboMacro = not isOn.comboMacro
    widget:setOn(isOn.comboMacro)
    Jutsus.save()
end

-- ---------------------------------------------------------------- texto de recarga na tela
Combo = Combo or {}

-- recria os textos (um por jutsu); chamado depois de qualquer alteracao da lista
function Combo.refreshCounters(list)
    Jutsus.rebuildCounters(comboSpellsWidget, list or storageProfiles.comboSpells)
end
Combo.refreshCounters()

macro(100, function()
    if not (comboSpellsWidget or storageProfiles.comboSpells) then return; end
    for index, spellConfig in ipairs(storageProfiles.comboSpells) do
        local widget = comboSpellsWidget[spellConfig.index];
        if widget then
            if (not spellConfig.cooldownSpells or spellConfig.cooldownSpells < now) then
                widget:setColor('green')
                widget:setText(firstLetterUpper(spellConfig.onScreen) .. ' |  0s')
            else
                widget:setColor('red')
                widget:setText(firstLetterUpper(spellConfig.onScreen) .. ' | ' .. formatRemainingTime(spellConfig.cooldownSpells))
            end
        end
    end
end);
