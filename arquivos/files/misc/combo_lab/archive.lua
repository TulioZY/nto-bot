-- Arquivo unico do Combo Lab: storage/combo_lab.json guarda tudo o que o laboratorio grava (resultados, rotacoes, backups,
-- cache de calibragem, historico), em vez de uma dezena de arquivos soltos que se acumulavam a cada teste.
--   ComboLabArchive.read(nome)         conteudo (texto) ou nil; se ainda nao esta no arquivo unico, le o arquivo solto antigo
--   ComboLabArchive.write(nome, texto) grava (em memoria; vai para o disco em poucos segundos e antes de reiniciar o bot)
-- Rotacoes, backups e medicoes antigas sao descartadas: ficam so as mais recentes de cada tipo (KEEP).
ComboLabArchive = ComboLabArchive or {}
local A = ComboLabArchive

local KEEP = {
    combo_lab_rotation_v1_ = 2,
    combo_lab_backup_ = 2,
    combo_lab_raw_v2_ = 2,
    combo_lab_measurements_v1_ = 2,
    combo_lab_v2_ = 2,
    combo_lab_automatic_ = 2,
}
local SAVE_DELAY_MS = 3000

local dir = MAIN_DIRECTORY or ("/bot/" .. modules.game_bot.contentsPanel.config:getCurrentOption().text .. "/storage/")
local FILE = dir .. "combo_lab.json"
local doc, pending

local function load()
    if doc then return doc end
    doc = { files = {}, order = {} }
    if g_resources.fileExists(FILE) then
        local ok, data = pcall(function() return json.decode(g_resources.readFileContents(FILE)) end)
        if ok and type(data) == "table" and type(data.files) == "table" then
            doc.files = data.files
            doc.order = type(data.order) == "table" and data.order or {}
        end
    end
    return doc
end

local function persist()
    pending = false
    local ok, text = pcall(json.encode, doc)
    if ok then g_resources.writeFileContents(FILE, text) end
end

local function schedulePersist()
    if pending then return end
    pending = true
    schedule(SAVE_DELAY_MS, persist)
end

function A.read(name)
    local value = load().files[name]
    if value ~= nil then return value end
    local legacy = dir .. name -- arquivo solto das versoes anteriores (so leitura)
    if g_resources.fileExists(legacy) then return g_resources.readFileContents(legacy) end
    return nil
end

local function forget(order, files, name)
    for index, item in ipairs(order) do
        if item == name then table.remove(order, index) break end
    end
    files[name] = nil
end

function A.write(name, data)
    local state = load()
    local order = state.order
    for index, item in ipairs(order) do
        if item == name then table.remove(order, index) break end
    end
    order[#order + 1] = name
    state.files[name] = data
    for prefix, keep in pairs(KEEP) do -- descarta o excedente do mesmo tipo (os mais antigos primeiro)
        if name:sub(1, #prefix) == prefix then
            local same = {}
            for _, item in ipairs(order) do
                if item:sub(1, #prefix) == prefix then same[#same + 1] = item end
            end
            for index = 1, #same - keep do forget(order, state.files, same[index]) end
    end
    end
    schedulePersist()
    return true
end

-- grava o que estiver pendente (o storage chama antes de reiniciar o bot)
function A.flush()
    if pending then persist() end
end
if Bot and Bot.onFlush then Bot.onFlush(A.flush) end
