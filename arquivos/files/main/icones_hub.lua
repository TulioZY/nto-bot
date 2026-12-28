-- Base dos icones da tela: registra TODOS os icones criados com addIcon (os nativos do bot e os criados pelo painel ICONES DAS
-- MACROS) e aplica, na hora em que cada icone nasce, o que o usuario escolheu para ele: ocultar, trocar a imagem (ID de item)
-- ou o texto. Carrega bem cedo (antes de qualquer arquivo que use addIcon); sem este arquivo o painel de icones continua
-- funcionando so para os icones criados por ele.
-- Dados: storage.macroIcons = { list = icones criados pelo painel, hidden = { [id] = true }, overrides = { [id] = { item =, text = } } }
IconHub = IconHub or {}

storage.macroIcons = storage.macroIcons or {}
local db = storage.macroIcons
if type(db.list) ~= "table" then db.list = {} end
if type(db.next) ~= "number" then db.next = 1 end
if type(db.hidden) ~= "table" then db.hidden = {} end
if type(db.overrides) ~= "table" then db.overrides = {} end
if type(db.placed) ~= "table" then db.placed = {} end   -- [id] = { x =, y = } (fracao 0 a 1): posicao escolhida pelo painel (ex.: centralizar)

IconHub.list = {}   -- na ordem de criacao: { id =, widget =, options =, callback =, custom = (entrada do painel ou nil) }
IconHub.byId = {}

local original = addIcon

local function copy(source)
    local out = {}
    for key, value in pairs(source or {}) do out[key] = value end
    return out
end

addIcon = function(id, options, callback)
    local used = options
    local over = type(id) == "string" and db.overrides[id]
    if type(over) == "table" then
        used = copy(options)
        if over.item then used.item = over.item > 0 and over.item or nil end   -- 0 = sem imagem (so texto)
        if over.text then used.text = over.text end
    end
    local widget = original(id, used, callback)
    if widget and type(id) == "string" then
        local record = IconHub.byId[id]
        if not record then
            record = { id = id }
            IconHub.list[#IconHub.list + 1] = record
            IconHub.byId[id] = record
        end
        record.widget, record.options, record.callback = widget, options, callback
        if db.hidden[id] then pcall(function() widget:setVisible(false) end) end
        -- arrastar o icone (Ctrl) cancela a posicao escolhida pelo painel
        record.drag = widget.onDragLeave
        if record.drag then
            widget.onDragLeave = function(w, pos)
                db.placed[id] = nil
                return record.drag(w, pos)
            end
        end
        -- alguns icones nativos se posicionam sozinhos logo depois de criados: a posicao escolhida volta um instante depois
        local placed = db.placed[id]
        if type(placed) == "table" then schedule(1500, function() IconHub.moveToFraction(record, placed.x, placed.y) end) end
    end
    return widget
end

-- id do item mostrado no icone (0 = sem imagem de item) e texto, considerando o que o usuario trocou
function IconHub.itemOf(record)
    local over = db.overrides[record.id]
    if over and over.item then return over.item end
    local item = record.options and record.options.item
    if type(item) == "table" then return item.id or 0 end
    return tonumber(item) or 0
end

function IconHub.textOf(record)
    local over = db.overrides[record.id]
    if over and over.text then return over.text end
    return record.options and record.options.text or ""
end

-- aplica na tela agora
function IconHub.restyle(record, item, text)
    pcall(function()
        if item then record.widget.item:setItemId(item >= 100 and item or 0) end   -- 0 = sem imagem
        if text and text ~= "" then record.widget.text:setText(text) end
    end)
end

function IconHub.isHidden(record)
    return db.hidden[record.id] == true
end

function IconHub.setHidden(record, hidden)
    db.hidden[record.id] = hidden and true or nil
    pcall(function() record.widget:setVisible(not hidden) end)
end

-- leva o icone para uma posicao (fracao da area livre da tela) e grava, igual a soltar depois de arrastar
function IconHub.moveToFraction(record, fx, fy)
    pcall(function()
        local widget = record.widget
        local rect = widget:getParent():getRect()
        local x = rect.x + fx * (rect.width - widget:getWidth())
        local y = rect.y + fy * (rect.height - widget:getHeight())
        widget:breakAnchors()
        widget:move(x, y)
        if record.drag then record.drag(widget) end   -- grava x/y e volta as ancoras do icone
    end)
end

function IconHub.center(record)
    db.placed[record.id] = { x = 0.5, y = 0.5 }
    IconHub.moveToFraction(record, 0.5, 0.5)
end

function IconHub.forget(record)   -- icone destruido: tira do registro
    IconHub.byId[record.id] = nil
    for position, value in ipairs(IconHub.list) do
        if value == record then table.remove(IconHub.list, position) break end
    end
end
