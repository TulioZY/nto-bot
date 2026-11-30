---------------- ANTI-TRAP KAI ----------------

setDefaultTab("Macros")

UI.Label('~~ Anti-Trap Kai ~~'):setColor(corText)

UI.Separator()

storage.mobAlvo = storage.mobAlvo or "Gama Bunta"

addTextEdit("mobAlvo", storage.mobAlvo, function(widget, text)
    storage.mobAlvo = text
end):setTooltip("Nome do mob que ativa a spell Kai ao ser atacado.")

-- Variáveis de controle
local ultimaPosicao = pos()
local inicioParado = nil
local ultimaFala = 0
local COOLDOWN_FALA = 300
local TEMPO_SEM_ATACAR = 5000

macro(1000, "Anti-Trap Kai", function()
    local agora = os.time() * 1000
    local posAtual = pos()

    -- Checagem 1: atacando mob específico
    if g_game.isAttacking() then
        local alvo = g_game.getAttackingCreature()
        if alvo and alvo:getName() == storage.mobAlvo then
            if (agora - ultimaFala) >= COOLDOWN_FALA then
                say("Kai")
                ultimaFala = agora
            end
        end
        -- Está atacando (qualquer mob): reseta contagem e sai
        inicioParado = nil
        ultimaPosicao = posAtual
        return
    end

    -- Não está atacando: checa se está parado
    local parado = (posAtual.x == ultimaPosicao.x and
                    posAtual.y == ultimaPosicao.y and
                    posAtual.z == ultimaPosicao.z)

    ultimaPosicao = posAtual

    if parado then
        -- Inicia contagem se ainda não começou
        if inicioParado == nil then
            inicioParado = agora
        end

        -- Verifica se já passou o tempo necessário
        if (agora - inicioParado) >= TEMPO_SEM_ATACAR then
            if (agora - ultimaFala) >= COOLDOWN_FALA then
                say("Kai")
                ultimaFala = agora
            end
        end
    else
        -- Se moveu: reseta contagem
        inicioParado = nil
    end
end)