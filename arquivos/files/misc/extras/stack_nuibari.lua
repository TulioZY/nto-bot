setDefaultTab("User")

UI.Label('~~ STACK+NUIBARI ~~'):setColor(corText)
local liga = macro(1000, "Stack+Nuibari", function() end)
-- ligado por padrao, como antes de ter o botao; depois vale o que o jogador deixar
if storage._macros["Stack+Nuibari"] == nil then liga.setOn() end

addTextEdit("Tecla, Stack", storage.nuibaristack or "Tecla, Stack", function(widget, text)
    storage.nuibaristack = text;
end):setTooltip("Defina uma Tecla e adicione a Magia de Stack. Exemplo: G, Hiraishin ninodan")

local isKeyPressed = modules.corelib.g_keyboard.isKeyPressed;
macro(100, function()
    if liga.isOff() then return end
    local nuibaristack = storage.nuibaristack:split(',');
    local target = g_game.getAttackingCreature();
    local playerPos = pos();
    
    if isKeyPressed(nuibaristack[1]) then
        if not g_game.isAttacking() or not target then return; end

        local targetPos = target:getPosition();
        if not targetPos then return; end

        local distanceToTarget = getDistanceBetween(playerPos, targetPos);
        g_game.setChaseMode(1);
        if distanceToTarget > 2 then
            stopCombo = now + 350;
            say(nuibaristack[2]); -- Usa a spell "stack"
        elseif distanceToTarget <= 2 then
            stopCombo = now + 350;
            g_game.useInventoryItemWith(3072, target); -- Usa o item "Nuibari" no alvo
        end
    end
end);