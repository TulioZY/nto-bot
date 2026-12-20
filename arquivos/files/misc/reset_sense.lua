-- Botao RESET SENSE na aba Main, sempre no FIM da lista.
-- Este e o ULTIMO arquivo a carregar (zz_Z_) e o botao nasce no primeiro ciclo de macros, depois do COMBO LAB (que
-- cria o dele no primeiro ciclo tambem). O Sense.lua guarda a logica (SenseResetUI.create) e, se algo for criado depois,
-- o proprio botao volta para o fim da aba. Funciona nos dois modos (PVP e Farm).
local created = false
macro(100, function()
    if created then return end
    created = true
    if SenseResetUI then pcall(SenseResetUI.create) end
end)
