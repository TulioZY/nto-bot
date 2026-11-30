setDefaultTab("User")

UI.Label('~~ STACK+STUN ~~'):setColor(corText)

addTextEdit("Spell Stack, Spell Mundo, Key", storage.stackConfig or "Stack, Mundo, Key", function(widget, text)
    storage.stackConfig = text;
end):setTooltip("Exemplo: Shunshin no Shisui, Kotoamatsukami no Jutsu, G")

local isKeyPressed = modules.corelib.g_keyboard.isKeyPressed;
macro(100, function()
    local stackConfig = storage.stackConfig:split(',');
    local target = g_game.getAttackingCreature();
    local playerPos = pos();
    if isKeyPressed(stackConfig[3]) then
        if not g_game.isAttacking() then return; end
        local targetPos = target:getPosition();
        if not targetPos then return; end
        local distanceToTarget = getDistanceBetween(playerPos, targetPos);
        if distanceToTarget > 2 then
	    stopCombo = now + 350;
            say(stackConfig[1])
        end
            if distanceToTarget <= 2 then
		stopCombo = now + 350;
                say(stackConfig[2])
            end
        end

end)