TargetBot.Creature.calculatePriority = function(creature, config, path)
    -- config is based on creature_editor
    local priority = 0
    local currentTarget = g_game.getAttackingCreature()

    -- extra priority if it's current target
    if currentTarget == creature then
        priority = priority + 1
    end

    -- check if distance is ok
    if #path > config.maxDistance then
        if config.rpSafe then
            if currentTarget == creature then
                g_game.cancelAttackAndFollow()  -- if not, stop attack (pvp safe)
            end
        end
        return priority
    end

    -- Foco no alvo: nivel da lista > vida baixa > alvo atual > distancia.
    local health = creature:getHealthPercent()
    -- prioridade 0 na lista: como antes, so entra se estiver perto, ferido ou ja atacado
    if config.priority <= 0 and #path > 3 and health >= 80 and currentTarget ~= creature then
        return 0
    end
    priority = 100 + config.priority * 1000   -- niveis da lista nunca se misturam
    priority = priority + (100 - health)      -- menos vida, mais pontos
    if currentTarget == creature then
        priority = priority + 30                -- so troca por alvo bem mais ferido
    end
    priority = priority - #path * 2           -- desempate por distancia

    -- extra priority for paladin diamond arrows
    if config.diamondArrows then
        local mobCount = getCreaturesInArea(creature:getPosition(), diamondArrowArea, 2)
        priority = priority + (mobCount * 4)

        if config.rpSafe then
            if getCreaturesInArea(creature:getPosition(), largeRuneArea, 3) > 0 then
                if currentTarget == creature then
                    g_game.cancelAttackAndFollow()
                end
                return 0 -- pvp safe
            end
        end
    end

    return priority
end
