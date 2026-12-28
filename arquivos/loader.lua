-- Loader unico do bot (e o UNICO .lua na raiz da pasta: o cliente so carrega este).
-- A ordem de carga fica toda aqui, entao os arquivos nao precisam de letras/prefixos no nome.
--   files/main : base do bot (modo, skin, storage/combos/fugas, libs do cavebot, design, widgets)
--   files/misc : sistemas extras (macros, sense, time spell, jump, farm, paineis...)
--   files/cavebot e files/targetbot : motor de rotas e de alvos (carregados por main/cavebot_loader.lua)
-- Cada arquivo roda isolado: se um falhar, aparece o aviso e os outros continuam.

local function unit(path)
    panel = mainTab   -- cada arquivo comeca na aba Main
    local ok, err = pcall(dofile, "files/" .. path .. ".lua")
    if not ok then pcall(error, "Erro ao carregar " .. path .. ": " .. tostring(err)) end
end

-- partes que o painel CONFIGS (misc/configs.lua) reune: ConfigsParts.add(aba, ordem, widget)
ConfigsParts = { items = {} }
function ConfigsParts.add(tab, order, widget)
    table.insert(ConfigsParts.items, { tab = tab, order = order, widget = widget, seq = #ConfigsParts.items })
end

-- botao de atalho dentro do painel CONFIGS: abre um painel que ja existe (fn = a funcao que abre)
function ConfigsParts.launcher(tab, order, text, fn, tip)
    table.insert(ConfigsParts.items, { tab = tab, order = order, launcher = true, text = text, fn = fn, tip = tip, seq = #ConfigsParts.items })
end

-- grupos: os arquivos de um grupo compartilham a aba padrao
local function group(dir, names, tabAtStart, tabAtEnd)
    panel = mainTab
    if tabAtStart then setDefaultTab(tabAtStart) end
    for _, name in ipairs(names) do
        local ok, err = pcall(dofile, "files/" .. dir .. "/" .. name .. ".lua")
        if not ok then warn("[" .. dir .. "] erro em " .. name .. ": " .. tostring(err)) end
    end
    if tabAtEnd then setDefaultTab(tabAtEnd) end
end

-- carrega arquivos de farm com as macros ligadas ao pause do modo PVP
local function farmLoad(fn)
    if ModoBot and ModoBot.farmLoad then ModoBot.farmLoad(fn) else fn() end
end

local function pvp()
    return ModoBot and ModoBot.pvp
end

-- farm 1/2: antes do design (o design pinta os botoes que ja existem). Nao carrega no modo PVP.
local function farmA()
    if pvp() then
        panel = mainTab
        setDefaultTab("Macros")
        return
    end
    group("misc/farm", { "combo_lab_boot" })   -- o Combo Lab continua ativo mesmo com o PVP esperando para reiniciar
    farmLoad(function() group("misc/farm", {
        "automacoes", "loot", "loot_categorias", "auto_cavebot", "auto_hagoromo", "auto_sagas", "auto_dungeon", "battlepass_blocos",
        "battlepass_task", "cave_hagoromo", "cave_zoltan", "fila_diaria", "multi_cliente", "multi_controle", "mortes",
    }, nil, "Macros") end)
end

-- paineis: a ordem importa
local function paineis()
    group("misc/paineis", {
        "kit", "buffs", "combo", "fugas", "keys", "especiais", "main_hover", "player_list", "sense_efeito", "time_enemy", "time_spell", "importar",
    }, "User")
end

-- dos nomes dados, so os que existem na pasta do bot (arquivo que o personagem nao tem e pulado sem aviso)
local function existing(dir, names)
    local okName, configName = pcall(function()
        return modules.game_bot.contentsPanel.config:getCurrentOption().text
    end)
    local present = {}
    for _, name in ipairs(names) do
        local ok, found = pcall(g_resources.fileExists, "/bot/" .. tostring(configName) .. "/files/" .. dir .. "/" .. name .. ".lua")
        if not okName or not (ok and found == false) then present[#present + 1] = name end
    end
    return present
end

-- farm 2/2: depois do design e dos paineis. Nao carrega no modo PVP.
local function farmB()
    if pvp() then return end
    local present = existing("misc/farm", { "hunt_resumo", "limpar_bags", "rota_farm", "rota_gravada", "bijuu_selo" })
    farmLoad(function() group("misc/farm", present) end)
end

-- arquivos pessoais de cada personagem (files/misc/extras/<nome>.lua): so carregam se existirem.
-- Cada grupo fica na mesma posicao em que o arquivo carregava antes da reorganizacao (ordem alfabetica da raiz).
local function extras(names)
    local present = existing("misc/extras", names)
    if #present > 0 then group("misc/extras", present) end   -- a aba padrao fica como o ultimo arquivo deixou, como antes
end

-- a ordem abaixo e a mesma que o bot tinha antes da reorganizacao (ordem alfabetica dos arquivos da raiz)
unit("main/storage")   -- storage novo: um arquivo por personagem (storage/<personagem>.json)
unit("main/icones_hub")   -- registro dos icones da tela (ocultar/trocar imagem e texto): antes de qualquer addIcon
unit("main/spells_core")   -- nucleo dos jutsus: falas, atacantes, teclado/mouse, prioridade da Manual Key
unit("main/modo")
unit("main/panel_skin")
unit("main/jutsu_base")   -- base dos jutsus: criador de widgets, dados salvos, listas
unit("misc/combo_janela")   -- botao e janela do COMBO
unit("misc/cd_finder")   -- medidor de recarga do combo
unit("misc/keys_janela")   -- botao e janela das MANUAL KEYS
unit("misc/fugas_janela")   -- botao, janela e contadores das FUGAS
unit("misc/combo_lab_ponte")   -- ligacao com o Combo Lab (comboLabFront)
unit("misc/atacar_time")   -- botao ATACAR TIME
unit("misc/buffs_janela")   -- botao e janela dos BUFFS
unit("misc/user_macros")   -- aba User: delay, hotkeys, PT, WASD virar, jump scroll, icones Cave/Target
unit("misc/stack_shift")   -- Stack Shift (Shift + W/A/S/D); padrao Kosoku ido para quem nao configurou
unit("misc/regen_bijuu")   -- regeneracao e formas bijuu
unit("misc/buffs_motor")   -- buffs: uso, recarga e contador na tela
unit("misc/combo_motor")   -- combo nativo
unit("misc/keys_motor")   -- Manual Keys
unit("misc/fugas_motor")   -- fugas
unit("misc/especiais_motor")   -- JUTSUS ESPECIAIS: botao, traps e retas
extras({ "contador_invi", "contador_trap", "containers", "counter_spell", "face_target" })
unit("misc/follow_target")
unit("misc/hp")
extras({ "kunai_tobirama_minato" })
unit("misc/macros")
extras({ "madara_forms" })   -- Madara: formas Normal/Rikkudou (fugas por forma, buffs, atalhos do mouse)
unit("misc/pk_time")
unit("misc/sense")
extras({ "stack_mundo", "stack_nuibari", "stack_reta", "sunshin_mundo", "sunshin_dash_mouse" })
unit("misc/time_spell")
unit("misc/time_spell_enemys")
unit("misc/time_enemy_sync")   -- Time Spell Enemy: sincroniza com fugas/time spell e envia jutsus para os outros bots
unit("misc/bolsa")
unit("main/estrutura")   -- libs (main, vlib, cavebot, targetbot, playerlist, barra_de_vida, spyy_level)
unit("misc/bug_map")
unit("misc/auto_jump")
unit("misc/target_hud")
unit("misc/summons")
extras({ "anti_trap_summon", "bunshin", "doar_guild" })
unit("misc/auto_escadas")
farmA()
unit("main/color_picker")
unit("main/design")
paineis()
farmB()
unit("misc/reset_sense")
unit("misc/icones_macros")   -- icones liga/desliga das macros (CONFIGS > VISUAL)
unit("misc/configs")   -- painel CONFIGS: Locomocao e Itens

-- O REGISTRO DE MORTE fica sempre por ultimo na aba Macros, mesmo que outros arquivos adicionem macros depois dele.
-- Roda ao fim da carga e de novo logo depois, para pegar o que for criado com atraso.
local function mortesLast()
    local button = MortesButton
    local parent = button and button:getParent()
    if not parent then return end
    local count = parent:getChildCount()
    if parent:getChildIndex(button) < count then parent:moveChildToIndex(button, count) end
end
pcall(mortesLast)
schedule(3000, function() pcall(mortesLast) end)

-- espacos entre grupos de macros no lugar das linhas pretas (os arquivos de farm carregam depois do design)
local function relayout()
    if DesignRelayout then pcall(DesignRelayout) end
end
relayout()
schedule(3000, relayout)
