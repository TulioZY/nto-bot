-- (parte do antigo c_loader) Botao ATACAR TIME (o combo ataca players de time).
-- Configura��o da UI para ativar/desativar o ataque a times
local atacarTimeButton = createLoaderWidget([[
Panel
  height: 20
  BotSwitch
    id: title
    anchors.centerIn: parent
    text-align: center
    width: 130
    text: ATACAR TIME
    $on:
      color: ]] .. corText .. [[

    $!on:
      color: #FFFFFF
    image-source:
    font: verdana-11px-rounded
]])

storage.atacarTime = storage.atacarTime == true
atacarTimeButton.title:setOn(storage.atacarTime)

atacarTimeButton.title.onClick = function(widget)
    storage.atacarTime = not storage.atacarTime
    widget:setOn(storage.atacarTime)
end

----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------

