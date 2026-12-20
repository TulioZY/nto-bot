-- Botao MANUAL KEYS (aba Main). O painel de edicao esta em paineis/keys.lua; as regras em keys_motor.lua.
local isOn = storage['iconScripts']

keyIcon = createLoaderWidget([[
Panel
  height: 20
  BotSwitch
    id: title
    anchors.centerIn: parent
    text-align: center
    width: 130
    text: MANUAL KEYS
    $on:
      color: ]] .. corText .. [[

    $!on:
      color: #FFFFFF
    image-source:
    font: verdana-11px-rounded
]])

keyIcon.title:setOn(isOn.keyMacro)
keyIcon.title.onClick = function(widget)
    isOn.keyMacro = not isOn.keyMacro
    widget:setOn(isOn.keyMacro)
    Jutsus.save()
end
