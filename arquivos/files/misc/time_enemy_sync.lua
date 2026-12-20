-- Time Spell Enemy: mantem a lista de jutsus dos inimigos em dia e leva jutsus novos para os outros bots.
--
-- 1) Sincronizacao automatica: os jutsus que o jogador configura em FUGAS e em TIME SPELL (mensagem laranja, texto na
--    tela, tempo ativo e recarga) entram sozinhos no Time Spell Enemy. Se o jutsu ja esta la, uma alteracao feita depois
--    e aplicada tambem. Nada e removido por aqui: apagar uma fuga ou um time spell nao apaga o jutsu do inimigo.
-- 2) Sincronizar com os outros bots (botao do painel):
--    * traz para este personagem os jutsus que outros bots ja tem e este nao (so le os arquivos deles; nao altera nada la);
--    * envia os jutsus novos (ou alterados) deste personagem: ficam numa "caixa de entrada" na pasta de cada bot que ja tem
--      este recurso; cada bot recebe quando estiver ligado e so adiciona o que ainda nao tem.
--
-- Identidade de um jutsu = mensagem laranja (spellName, minuscula, sem espacos nas pontas). Nunca ha dois iguais.
TimeEnemySync = {}
local Sync = TimeEnemySync

local CHECK_MS = 2000 -- confere fugas e time spell de tempos em tempos
local INBOX_MS = 5000 -- confere a caixa de entrada de tempos em tempos
local INBOX_PATTERN = "(time_enemy_entrada_[%w_]+%.json)$"
local FEATURE_FILE = "/files/misc/time_enemy_sync.lua" -- o bot de destino so recebe se tiver este arquivo

local function clean(text)
    return (tostring(text or ""):lower():gsub("^%s+", ""):gsub("%s+$", ""))
end

local function ready()
    return enemy_data and type(enemy_data.spells) == "table" and timeEnemy and timeEnemy.save
end

local function find(name)
    for _, entry in ipairs(enemy_data.spells) do
        if clean(entry.spellName) == name then return entry end
    end
    return nil
end

local function positive(value)
    return type(value) == "number" and value == value and value > 0 and value < math.huge
end

local function signature(spell)
    return spell.onScreen .. "|" .. spell.cooldownActive .. "|" .. spell.cooldownTotal
end

-- {spellName, onScreen, cooldownActive, cooldownTotal} valido (segundos), ou nil
local function normalize(name, onScreen, active, total)
    name, onScreen = clean(name), tostring(onScreen or ""):match("^%s*(.-)%s*$")
    if name == "" or onScreen == "" or not positive(active) or not positive(total) then return nil end
    return { spellName = name, onScreen = onScreen, cooldownActive = active, cooldownTotal = total }
end

-- Coloca o jutsu na lista. overwrite = true troca os dados de um jutsu que ja existe. Devolve "added", "updated" ou nil.
local function put(spell, overwrite)
    local entry = find(spell.spellName)
    if not entry then
        enemy_data.spells[#enemy_data.spells + 1] = {
            enabled = true, spellName = spell.spellName, onScreen = spell.onScreen,
            cooldownActive = spell.cooldownActive, cooldownTotal = spell.cooldownTotal,
        }
        return "added"
    end
    if overwrite and signature(entry) ~= signature(spell) then
        entry.onScreen, entry.cooldownActive, entry.cooldownTotal = spell.onScreen, spell.cooldownActive, spell.cooldownTotal
        return "updated"
    end
    return nil
end

local function changed()
    timeEnemy.save()
    pcall(timeEnemy.refreshList)
    if timeEnemy.afterSync then pcall(timeEnemy.afterSync) end
end

-- ---------------------------------------------------------------- 1) sincronizacao automatica
local function sources()
    local out = {}
    for _, fuga in ipairs((storageProfiles and storageProfiles.fugaSpells) or {}) do
        local spell = normalize(fuga.orangeSpell, fuga.onScreen, fuga.cooldownActive, fuga.cooldownTotal)
        if spell then out["fuga:" .. spell.spellName] = spell end
    end
    local timeSpells = TimeSpellConfig and TimeSpellConfig.spells
    if type(timeSpells) == "table" then
        for _, item in pairs(timeSpells) do
            if type(item) == "table" then
                local spell = normalize(item.spell, item.onScreen, (tonumber(item.activeTime) or 0) / 1000, (tonumber(item.totalTime) or 0) / 1000)
                if spell then out["time:" .. spell.spellName] = spell end
            end
        end
    end
    return out
end

local seen, booted = {}, false
local sendCount = 0

-- confere o que mudou desde a ultima vez; na 1a conferencia do bot so entra o que falta (nao sobrescreve nada)
function Sync.reconcile()
    if not ready() then return end
    local any = false
    for key, spell in pairs(sources()) do
        local sig = signature(spell)
        if seen[key] ~= sig then
            local first = seen[key] == nil
            seen[key] = sig
            if put(spell, booted or not first) then any = true end
        end
    end
    booted = true
    if any then changed() end
end

-- ---------------------------------------------------------------- 2) enviar para os outros bots
local function ownFolder()
    return modules.game_bot.contentsPanel.config:getCurrentOption().text
end

local function sent()
    storage.timeEnemySent = type(storage.timeEnemySent) == "table" and storage.timeEnemySent or {}
    return storage.timeEnemySent
end

-- jutsus que ainda nao foram enviados (ou mudaram depois do ultimo envio)
function Sync.pending()
    local out = {}
    if not ready() then return out end
    local done = sent()
    for _, entry in ipairs(enemy_data.spells) do
        local spell = normalize(entry.spellName, entry.onScreen, entry.cooldownActive, entry.cooldownTotal)
        if spell and done[spell.spellName] ~= signature(spell) then out[#out + 1] = spell end
    end
    return out
end

-- pastas de outros bots que ja usam este recurso, e quantas nao usam (ainda nao atualizadas)
local function targets()
    local folders, unsupported, seenFolder = {}, 0, { [ownFolder()] = true }
    for _, character in ipairs(Bot.listCharacters()) do
        local folder = character.pasta
        if not seenFolder[folder] then
            seenFolder[folder] = true
            if g_resources.fileExists("/bot/" .. folder .. FEATURE_FILE) then
                folders[#folders + 1] = folder
            else
                unsupported = unsupported + 1
            end
        end
    end
    return folders, unsupported
end

-- ---------------------------------------------------------------- 3) trazer dos outros bots
local function readJson(path)
    local ok, data = pcall(function() return json.decode(g_resources.readFileContents(path)) end)
    return ok and type(data) == "table" and data or nil
end

-- listas de jutsus de inimigos de outros bots: formato novo (dentro do JSON de cada personagem) e formato antigo
-- (arquivo time_enemy_<mundo>.json na pasta storage). So leitura. Devolve as listas e quantos bots foram lidos.
local function listsFromOthers()
    local own = ownFolder()
    local lists, folders = {}, {}
    for _, character in ipairs(Bot.listCharacters()) do
        if character.pasta ~= own then
            local data = readJson(character.arquivo)
            local doc = data and type(data.arquivos) == "table" and data.arquivos["time_enemy.json"]
            if type(doc) == "table" and type(doc.spells) == "table" then
                lists[#lists + 1] = doc.spells
                folders[character.pasta] = true
            end
        end
    end
    local ok, names = pcall(g_resources.listDirectoryFiles, "/bot/", false, false)
    if ok and type(names) == "table" then
        for _, folder in ipairs(names) do
            folder = tostring(folder):match("([^/\\]+)[/\\]?$") or ""
            if folder ~= own and folder ~= "" and not folder:find(".", 1, true) and not folders[folder] then
                local dir = "/bot/" .. folder .. "/storage"
                local listed, files = pcall(g_resources.listDirectoryFiles, dir, false, false)
                for _, file in ipairs(listed and type(files) == "table" and files or {}) do
                    local name = tostring(file):match("(time_enemy_[^/\\]+%.json)$")
                    if name and not name:find("^time_enemy_entrada_") then
                        local data = readJson(dir .. "/" .. name)
                        if data and type(data.spells) == "table" then
                            lists[#lists + 1] = data.spells
                            folders[folder] = true
                        end
                    end
                end
            end
        end
    end
    local count = 0
    for _ in pairs(folders) do count = count + 1 end
    return lists, count
end

-- Adiciona a este personagem os jutsus dos outros bots que ele ainda nao tem (nunca troca nem remove). Devolve quantos entraram.
function Sync.pullFromOthers()
    if not ready() then return 0, 0 end
    local lists, bots = listsFromOthers()
    local added = 0
    for _, spells in ipairs(lists) do
        for _, item in ipairs(spells) do
            local spell = type(item) == "table" and normalize(item.spellName, item.onScreen, item.cooldownActive, item.cooldownTotal)
            if spell and put(spell, false) == "added" then added = added + 1 end
        end
    end
    if added > 0 then changed() end
    return added, bots
end

-- ---------------------------------------------------------------- 4) botao: trazer e enviar
-- Devolve (true|false, texto para mostrar)
function Sync.sendToOthers()
    local list = Sync.pending()
    if #list == 0 then return false, "Nenhum jutsu novo para enviar." end
    local folders, unsupported = targets()
    if #folders == 0 then
        return false, "Nenhum outro bot com este recurso foi encontrado." .. (unsupported > 0 and (" (" .. unsupported .. " ainda sem atualizar)") or "")
    end
    local payload = json.encode({ from = Bot.characterName, at = os.time(), spells = list })
    local delivered = 0
    sendCount = sendCount + 1 -- nome unico por envio: dois envios no mesmo segundo nao se sobrescrevem
    for index, folder in ipairs(folders) do
        local file = "/bot/" .. folder .. "/storage/time_enemy_entrada_" .. os.time() .. "_" .. sendCount .. "_" .. index .. ".json"
        g_resources.writeFileContents(file, payload)
        if g_resources.fileExists(file) then delivered = delivered + 1 end
    end
    if delivered == 0 then return false, "Nao consegui gravar nos outros bots." end
    local done = sent()
    for _, spell in ipairs(list) do done[spell.spellName] = signature(spell) end
    return true, "Enviado: " .. #list .. " jutsu(s) para " .. delivered .. " bot(s)." ..
        (unsupported > 0 and (" " .. unsupported .. " bot(s) ainda sem atualizar.") or "")
end

-- recebe o que outro bot enviou: so adiciona o que ainda nao existe, nunca troca nem remove
function Sync.receive()
    if not ready() then return end
    local ok, files = pcall(g_resources.listDirectoryFiles, "/bot/" .. ownFolder() .. "/storage", false, false)
    if not ok or type(files) ~= "table" then return end
    local any = false
    for _, file in ipairs(files) do
        local name = tostring(file):match(INBOX_PATTERN)
        if name then
            local path = "/bot/" .. ownFolder() .. "/storage/" .. name
            local good, data = pcall(function() return json.decode(g_resources.readFileContents(path)) end)
            pcall(g_resources.deleteFile, path)
            if good and type(data) == "table" and type(data.spells) == "table" then
                for _, item in ipairs(data.spells) do
                    local spell = type(item) == "table" and normalize(item.spellName, item.onScreen, item.cooldownActive, item.cooldownTotal)
                    if spell and put(spell, false) == "added" then any = true end
                end
            end
        end
    end
    if any then changed() end
end

macro(CHECK_MS, Sync.reconcile)
macro(INBOX_MS, Sync.receive)

-- Botao do painel: primeiro traz o que falta aqui, depois envia o que os outros ainda nao tem.
function Sync.syncWithOthers()
    local added, bots = Sync.pullFromOthers()
    local sentOk, sentText = Sync.sendToOthers()
    local parts = {}
    if added > 0 then
        parts[#parts + 1] = "Recebido: " .. added .. " jutsu(s) novo(s) de " .. bots .. " bot(s)."
    elseif bots > 0 then
        parts[#parts + 1] = "Nada novo nos outros bots (" .. bots .. " conferido(s))."
    end
    parts[#parts + 1] = sentText
    return added > 0 or sentOk, table.concat(parts, " ")
end
