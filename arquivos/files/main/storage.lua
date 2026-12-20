-- Storage do bot: um arquivo por personagem (storage/<personagem>.json), com gravacao automatica.
-- Substitui o storage nativo do cliente (profile_N.json, por pasta) e os arquivos por mundo (<mundo>.json).
--
--   Bot.storage                 dados do personagem (tabela). O global `storage` aponta para ela (com gravacao automatica)
--   Bot.getStorage(k, padrao)   le uma chave
--   Bot.setStorage(k, valor)    grava uma chave (nil remove) e salva
--   Bot.doSaveFile()            salva agora (so escreve se algo mudou)
--   Bot.readData / writeData    arquivos de dados antigos (storage/<arquivo>.json) guardados dentro do JSON do personagem
--   Bot.listCharacters()        personagens que ja tem arquivo nesta pasta
--   Bot.importFrom(arquivo, chaves)  copia configuracoes de outro personagem
--   Bot.dev                     true so na maquina de desenvolvimento (dev.txt): logs e relatorios de diagnostico
--   Bot.onFlush(fn)             fn roda antes de reiniciar o bot (grava o que estiver pendente)
--   Bot.touch()                 avisa que mudou algo dentro dos saltos (jumps/jumpLearn): grava storage/jumps.json em instantes
--
-- Primeiro login de um personagem: importa a configuracao antiga da pasta (storage nativo e arquivos por mundo).
-- O arquivo antigo nunca e apagado: fica como backup.
Bot = Bot or {}
Bot.storage = {}
Bot.native = storage -- tabela nativa do cliente: so lida na migracao

local SAVE_DEBOUNCE_MS = 2000 -- junta varias alteracoes seguidas numa gravacao so
local NESTED_CHECK_MS = 20000 -- confere alteracoes dentro de tabelas (storage.a.b = x) a cada 20 s
local FORMAT_VERSION = 1

local configName = modules.game_bot.contentsPanel.config:getCurrentOption().text
Bot.dir = "/bot/" .. configName .. "/storage/"
local worldFile = Bot.dir .. "world.txt"

-- Modo desenvolvimento: existe so na maquina de quem desenvolve (arquivo dev.txt na raiz da pasta do bot; nao e publicado).
-- Relatorios e logs de diagnostico so sao gravados em disco com Bot.dev ligado.
Bot.dev = g_resources.fileExists("/bot/" .. configName .. "/dev.txt")

-- Funcoes que gravam coisas pendentes antes do bot reiniciar (Bot.onFlush(fn)).
local flushers = {}
Bot.onFlush = function(fn)
    flushers[#flushers + 1] = fn
end

if not g_resources.directoryExists(Bot.dir) then
    g_resources.makeDir(Bot.dir)
end

local function safeName(text)
    return (tostring(text):gsub('[\\/:*?"<>|]', "_"))
end

Bot.characterName = name()
Bot.file = Bot.dir .. safeName(Bot.characterName) .. ".json"

-- Nome do mundo travado no primeiro uso: se o servidor mudar o nome, a configuracao nao se perde.
Bot.getWorldName = function()
    if g_resources.fileExists(worldFile) then
        local saved = (g_resources.readFileContents(worldFile) or ""):match("^%s*(.-)%s*$")
        if saved ~= "" then return saved end
    end
    local current = g_game.getWorldName()
    g_resources.writeFileContents(worldFile, current)
    return current
end
Bot.worldName = Bot.getWorldName()

local function deepCopy(value)
    if type(value) ~= "table" then return value end
    local copy = {}
    for key, item in pairs(value) do copy[key] = deepCopy(item) end
    return copy
end

-- (o sandbox do bot nao tem `next`)
local function hasKeys(tableValue)
    for _ in pairs(tableValue) do return true end
    return false
end

-- Os saltos aprendidos (jumps, jumpLearn) sao a maior parte dos dados e quase nunca mudam: ficam em storage/jumps.json
-- (formato compacto), fora do JSON do personagem. O codigo continua usando storage.jumps / storage.jumpLearn normalmente.
local SPLIT_FILE = Bot.dir .. "jumps.json"
local SPLIT_KEYS = { "jumps", "jumpLearn" }
local SPLIT_SET = { jumps = true, jumpLearn = true }
local SPLIT_DEBOUNCE_MS = 5000
local SPLIT_CHECK_MS = 120000 -- rede de seguranca: confere de tempos em tempos se algum salto mudou sem aviso
local splitReady = false -- o arquivo separado existe: as chaves saem do JSON do personagem
local splitPending = false
local lastSplit = nil

local function encode()
    local data = Bot.storage
    if splitReady then
        data = {}
        for key, value in pairs(Bot.storage) do data[key] = value end
        for _, key in ipairs(SPLIT_KEYS) do data[key] = nil end
    end
    local ok, text = pcall(json.encode, data, 4)
    if ok then return text end
    warn("[Storage] erro ao converter para JSON: " .. tostring(text))
    return nil
end

-- ---------------------------------------------------------------- gravar
local lastSaved = nil
local pending = false
local loaded = false -- so grava depois de carregar/migrar tudo (um erro no meio nao pode sobrescrever o arquivo)

Bot.doSaveFile = function()
    if not loaded then return false end
    local text = encode()
    if not text or text == lastSaved then return false end
    if #text > 100 * 1024 * 1024 then
        warn("[Storage] arquivo acima de 100 MB: nao foi salvo.")
        return false
    end
    g_resources.writeFileContents(Bot.file, text)
    lastSaved = text
    return true
end

local function requestSave()
    if pending then return end
    pending = true
    schedule(SAVE_DEBOUNCE_MS, function()
        pending = false
        Bot.doSaveFile()
    end)
end
Bot.requestSave = requestSave

Bot.setStorage = function(key, value)
    Bot.storage[key] = value
    requestSave()
end

Bot.getStorage = function(key, default)
    local value = Bot.storage[key]
    if value == nil then return default end
    return value
end

-- ---------------------------------------------------------------- carregar / migrar
local function readJson(path)
    if not g_resources.fileExists(path) then return nil end
    local ok, result = pcall(function() return json.decode(g_resources.readFileContents(path)) end)
    if ok and type(result) == "table" then return result end
    warn("[Storage] nao consegui ler " .. path .. " (arquivo ignorado, o original foi mantido).")
    return nil
end

local function migrateFromNative()
    -- guarda uma copia do storage nativo antes de importar (uma vez por pasta)
    local backup = Bot.dir .. "backup_storage_nativo.json"
    if hasKeys(Bot.native) and not g_resources.fileExists(backup) then
        local ok, text = pcall(json.encode, Bot.native, 2)
        if ok then g_resources.writeFileContents(backup, text) end
    end
    for key, value in pairs(Bot.native) do
        Bot.storage[key] = deepCopy(value)
    end
end

-- O storage nativo e os arquivos antigos (por mundo / por pasta) eram da PASTA, nao do personagem. Eles vao so para o PRIMEIRO
-- personagem que entra depois da atualizacao; os personagens seguintes da mesma pasta comecam limpos (com os padroes do bot)
-- e podem copiar de outro personagem em IMPORTAR CONFIG. Bot.legacyBlocked = true neste caso.
Bot.legacyBlocked = false

local function otherCharacterExists()
    local ok, files = pcall(g_resources.listDirectoryFiles, Bot.dir, false, false)
    if not ok or type(files) ~= "table" then return false end
    for _, file in ipairs(files) do
        local name = tostring(file):match("([^/\\]+)$") or ""
        local path = Bot.dir .. name
        if name:match("%.json$") and path ~= Bot.file and not name:match("^backup_") and not name:match("^combo_lab") then
            local good, data = pcall(function() return json.decode(g_resources.readFileContents(path)) end)
            if good and type(data) == "table" and type(data.__meta) == "table" and data.__meta.personagem then return true end
        end
    end
    return false
end

Bot.doLoadFile = function()
    local data = readJson(Bot.file)
    if data then
        Bot.storage = data
    else
        local existed = g_resources.fileExists(Bot.file)
        if existed then -- arquivo existe mas nao le: guarda uma copia antes de recriar
            g_resources.writeFileContents(Bot.dir .. "backup_corrompido_" .. os.date("%Y%m%d_%H%M%S") .. ".json", g_resources.readFileContents(Bot.file))
        end
        local origin
        if not existed and otherCharacterExists() then
            Bot.legacyBlocked = true
            origin = "novo (outro personagem desta pasta ja usa o bot)"
        else
            migrateFromNative()
            origin = hasKeys(Bot.native) and "storage nativo" or "novo"
        end
        Bot.storage.__meta = {
            versao = FORMAT_VERSION,
            personagem = Bot.characterName,
            criado = os.date("%d/%m/%Y %H:%M:%S"),
            origem = origin,
        }
    end
    -- o cliente espera que isto exista (liga/desliga das macros)
    if type(Bot.storage._macros) ~= "table" then Bot.storage._macros = {} end
    Bot.storage.__meta = Bot.storage.__meta or { versao = FORMAT_VERSION, personagem = Bot.characterName }
    loaded = true
    Bot.doSaveFile()
end

-- ---------------------------------------------------------------- arquivos de dados antigos (storage/<arquivo>.json)
-- Ficam dentro do JSON do personagem, em Bot.storage.arquivos[<nome do arquivo>].
local function dataKey(path)
    if type(path) ~= "string" or path:sub(1, #Bot.dir) ~= Bot.dir then return nil end
    local rest = path:sub(#Bot.dir + 1)
    if rest:find("/", 1, true) or not rest:match("%.json$") then return nil end
    if path == Bot.file or rest:match("^combo_lab_") or rest:match("^backup_") or rest:match("^legacy_") then return nil end
    return rest
end

Bot.readData = function(path)
    local key = dataKey(path)
    if not key or not loaded then return nil end
    Bot.storage.arquivos = Bot.storage.arquivos or {}
    if Bot.storage.arquivos[key] == nil then
        if Bot.legacyBlocked then return nil end -- personagem novo numa pasta que ja foi migrada: comeca limpo
        local legacy = readJson(path) -- primeira vez deste personagem: importa o arquivo antigo (que continua no disco)
        if legacy == nil then return nil end
        Bot.storage.arquivos[key] = legacy
        requestSave()
    end
    return Bot.storage.arquivos[key]
end

Bot.writeData = function(path, content)
    local key = dataKey(path)
    if not key or not loaded then return false end
    Bot.storage.arquivos = Bot.storage.arquivos or {}
    Bot.storage.arquivos[key] = content
    requestSave()
    return true
end

-- ---------------------------------------------------------------- documentos (arquivos de dados de um sistema)
-- loadDoc("TimeSpell.json", { caminhoAntigo1, caminhoAntigo2 }): devolve a tabela guardada no JSON do personagem; na 1a vez
-- importa o primeiro arquivo antigo que existir (o arquivo antigo fica no disco).
Bot.loadDoc = function(key, legacyPaths)
    if not loaded then return nil end
    Bot.storage.arquivos = Bot.storage.arquivos or {}
    if Bot.storage.arquivos[key] == nil and not Bot.legacyBlocked then
        for _, path in ipairs(legacyPaths or {}) do
            local legacy = readJson(path)
            if legacy then
                Bot.storage.arquivos[key] = legacy
                requestSave()
                break
            end
        end
    end
    return Bot.storage.arquivos[key]
end

Bot.saveDoc = function(key, content)
    if not loaded then return false end
    Bot.storage.arquivos = Bot.storage.arquivos or {}
    Bot.storage.arquivos[key] = content
    requestSave()
    return true
end

-- ---------------------------------------------------------------- importar de outro personagem
-- Lista os personagens que ja tem arquivo, nesta pasta e nas outras pastas de bot: { nome =, pasta =, arquivo =, atual = }
Bot.listCharacters = function()
    local out = {}
    local function scan(folder)
        local dir = "/bot/" .. folder .. "/storage/"
        for _, file in ipairs(g_resources.listDirectoryFiles(dir, false, false)) do
            if file:match("%.json$") then
                local path = dir .. file
                local data = path ~= Bot.file and readJson(path)
                if data and type(data.__meta) == "table" and data.__meta.personagem then
                    out[#out + 1] = { nome = data.__meta.personagem, pasta = folder, arquivo = path, atual = folder == configName }
                end
            end
        end
    end
    scan(configName)
    for _, folder in ipairs(g_resources.listDirectoryFiles("/bot/", false, false)) do
        if folder ~= configName and not folder:find("%.") then scan(folder) end
    end
    table.sort(out, function(a, b)
        if a.atual ~= b.atual then return a.atual end
        return a.nome:lower() < b.nome:lower()
    end)
    return out
end

-- documento de jutsus (combo, fugas e manual keys) dentro de um storage: devolve a chave e a tabela
local function findProfile(data)
    for key, doc in pairs(data.arquivos or {}) do
        if type(doc) == "table" and (doc.comboSpells or doc.fugaSpells or doc.keySpells) then return key, doc end
    end
    return nil
end

local function backupCurrent()
    local path = Bot.dir .. "backup_" .. safeName(Bot.characterName) .. "_" .. os.date("%Y%m%d_%H%M%S") .. ".json"
    local ok, text = pcall(json.encode, Bot.storage, 2)
    if ok then g_resources.writeFileContents(path, text) end
    return path
end

-- tudo: copia todas as configuracoes e a posicao dos icones (menos o que e so deste personagem: macros ligadas e o liga/desliga dos icones)
-- so jutsus: copia apenas combo, fugas e manual keys
-- Depois de importar, recarregue o bot para os paineis lerem os dados novos.
Bot.importFrom = function(path, onlySpells)
    local source = readJson(path)
    if not source then return false, "arquivo nao encontrado" end
    backupCurrent()
    local count = 0
    if onlySpells then
        local _, from = findProfile(source)
        if not from then return false, "esse personagem nao tem combo, fugas ou manual keys salvos" end
        local key, to = findProfile(Bot.storage)
        if not key then
            key = Bot.worldName .. ".json"
            Bot.storage.arquivos = Bot.storage.arquivos or {}
            Bot.storage.arquivos[key] = { comboSpells = {}, fugaSpells = {}, keySpells = {} }
            to = Bot.storage.arquivos[key]
        end
        for _, field in ipairs({ "comboSpells", "fugaSpells", "keySpells" }) do
            if from[field] ~= nil then
                to[field] = deepCopy(from[field])
                count = count + 1
            end
        end
    else
        local skip = { __meta = true, _macros = true, _icons = true, jumps = true, jumpLearn = true }
        for key, value in pairs(source) do
            if not skip[key] then
                Bot.storage[key] = deepCopy(value)
                count = count + 1
            end
        end
        -- posicao dos icones na tela: copia so o lugar (x, y); o liga/desliga de cada icone continua o deste personagem
        if type(source._icons) == "table" then
            Bot.storage._icons = type(Bot.storage._icons) == "table" and Bot.storage._icons or {}
            local moved = false
            for id, icon in pairs(source._icons) do
                if type(icon) == "table" and type(icon.x) == "number" and type(icon.y) == "number" then
                    local mine = type(Bot.storage._icons[id]) == "table" and Bot.storage._icons[id] or {}
                    mine.x, mine.y = icon.x, icon.y
                    Bot.storage._icons[id] = mine
                    moved = true
                end
            end
            if moved then count = count + 1 end
        end
    end
    Bot.doSaveFile()
    return true, count
end

-- ---------------------------------------------------------------- saltos em arquivo proprio
Bot.saveSplit = function()
    if not loaded then return false end
    local doc, any = {}, false
    for _, key in ipairs(SPLIT_KEYS) do
        doc[key] = Bot.storage[key]
        if doc[key] ~= nil then any = true end
    end
    if not any then return false end
    local ok, text = pcall(json.encode, doc)
    if not ok then
        warn("[Storage] erro ao converter os saltos para JSON: " .. tostring(text))
        return false
    end
    if text == lastSplit then return false end
    g_resources.writeFileContents(SPLIT_FILE, text)
    if not g_resources.fileExists(SPLIT_FILE) then return false end
    lastSplit = text
    splitReady = true
    return true
end

-- mudou algo dentro de storage.jumps / storage.jumpLearn: grava o arquivo dos saltos daqui a pouco (sem aviso na tela)
Bot.touch = function()
    if splitPending then return end
    splitPending = true
    schedule(SPLIT_DEBOUNCE_MS, function()
        splitPending = false
        Bot.saveSplit()
    end)
end

local function loadSplit()
    local doc = readJson(SPLIT_FILE)
    if doc then
        for _, key in ipairs(SPLIT_KEYS) do
            if doc[key] ~= nil then Bot.storage[key] = doc[key] end
        end
        splitReady = true
    else
        if g_resources.fileExists(SPLIT_FILE) then -- existe mas nao le: guarda uma copia antes de qualquer gravacao nova
            g_resources.writeFileContents(Bot.dir .. "backup_jumps_corrompido_" .. os.date("%Y%m%d_%H%M%S") .. ".json",
                g_resources.readFileContents(SPLIT_FILE))
        end
        Bot.saveSplit() -- 1a vez: o que estava no JSON do personagem passa para o arquivo novo
    end
end

-- ---------------------------------------------------------------- o global `storage`
-- Todo codigo antigo (`storage.x = valor`) continua igual: agora grava no arquivo do personagem sozinho.
Bot.doLoadFile()
loadSplit()
Bot.doSaveFile() -- ja sem os saltos (se o arquivo deles foi gravado)

-- chaves do proprio cliente (liga/desliga das macros, posicao dos icones, config escolhida): sao alteradas por dentro
-- (storage._macros[x] = true), entao ler a chave ja pede uma gravacao (rara: so ao ligar macro, criar icone, trocar config)
local internalKeys = { _macros = true, _icons = true, _configs = true }

storage = setmetatable({}, {
    __index = function(_, key)
        if internalKeys[key] then requestSave() end
        return Bot.storage[key]
    end,
    __newindex = function(_, key, value)
        Bot.storage[key] = value
        if SPLIT_SET[key] then Bot.touch() else requestSave() end
    end,
})

-- alteracoes dentro de tabelas (storage.a.b = x) nao passam pelo __newindex: confere de tempos em tempos
macro(NESTED_CHECK_MS, function()
    Bot.doSaveFile()
end)
macro(SPLIT_CHECK_MS, Bot.saveSplit)

-- reload() reinicia o bot na hora: grava antes, senao as alteracoes dentro de tabelas feitas ha menos de 20 s se perdem
-- (ex.: o botao MODO FARM muda storage.modoBot.mode e reinicia em seguida)
local nativeReload = reload
if nativeReload then
    reload = function(...)
        pcall(Bot.doSaveFile)
        pcall(Bot.saveSplit)
        for _, flush in ipairs(flushers) do pcall(flush) end
        return nativeReload(...)
    end
end
