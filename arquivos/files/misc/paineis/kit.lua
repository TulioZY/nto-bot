-- Pecas comuns dos paineis de edicao (combo, fugas, keys): texto, remover com confirmacao, reordenar por arraste.
PanelKit = {}

function PanelKit.trim(text)
    return (tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

-- Botao "X" que pede confirmacao: o primeiro clique vira "?", o segundo (em ate 3 s) executa `onConfirm`.
function PanelKit.confirmClick(button, onConfirm)
    local armed = 0
    button.onClick = function()
        if now - armed > 3000 then
            armed = now
            button:setText("?")
            schedule(3100, function() pcall(function() button:setText("X") end) end)
            return
        end
        onConfirm()
    end
end

-- Arrastar uma linha para reordenar: ela troca de lugar com a que estiver sob o mouse.
--   hooks.onStart()          ao comecar a arrastar (opcional)
--   hooks.onDrop(ordered)    ao soltar; `ordered` = os dados (entry) na nova ordem
-- As linhas guardam o dado em `widget.row.entry`.
function PanelKit.enableReorder(widget, rowsPanel, hooks)
    widget.onDragEnter = function(self)
        self:setOpacity(0.6)
        if hooks.onStart then hooks.onStart() end
        return true
    end
    widget.onDragMove = function(self, mousePos)
        for _, other in ipairs(rowsPanel:getChildren()) do
            if other ~= self and mousePos.y >= other:getY() and mousePos.y < other:getY() + other:getHeight() then
                rowsPanel:moveChildToIndex(self, rowsPanel:getChildIndex(other))
                break
            end
        end
        return true
    end
    widget.onDragLeave = function(self)
        self:setOpacity(1)
        local ordered = {}
        for _, other in ipairs(rowsPanel:getChildren()) do
            if other.row then ordered[#ordered + 1] = other.row.entry end
        end
        hooks.onDrop(ordered)
        return true
    end
end

-- Troca o conteudo de `list` (no proprio lugar) pela ordem nova. Devolve false se faltou ou sobrou linha.
function PanelKit.replaceOrder(list, ordered)
    if #ordered ~= #list then return false end
    for position = 1, #list do list[position] = nil end
    for position, value in ipairs(ordered) do list[position] = value end
    return true
end

-- Aviso "lista vazia" dentro do painel de linhas.
function PanelKit.emptyLabel(parent, text)
    local label = setupUI("Label\n  height: 30\n  font: verdana-11px-rounded\n  text-align: left\n  color: #9A9A9A\n", parent)
    label:setText(text)
    return label
end

-- Numera as linhas (1, 2, 3...) na ordem atual, sem recriar nada. Cada linha guarda o rotulo em `row.num`.
function PanelKit.numberRows(rowsPanel)
    local position = 0
    for _, widget in ipairs(rowsPanel:getChildren()) do
        position = position + 1
        if widget.row then widget.row.num:setText(tostring(position)) end
    end
end

-- Mensagem de status do formulario: note("texto", cor) (vermelho por padrao).
function PanelKit.noteFor(statusLabel, defaultColor)
    return function(text, color)
        statusLabel:setText(text or "")
        statusLabel:setColor(color or defaultColor)
    end
end

-- Os textos de recarga na tela (`widgets`) sao indexados pela posicao do jutsu na lista. Ao mudar a ordem, cada
-- texto acompanha o seu jutsu (nada e destruido nem recriado).
--   getList()   lista viva    refresh(list) recria os textos    save() grava
-- Devolve { apply, snapshot, renumberAndRemap }.
function PanelKit.counterSync(widgets, getList, refresh, save)
    local sync = {}

    -- renumera a lista, recria os textos e grava (depois de adicionar/editar)
    function sync.apply()
        local items = getList()
        for position, entry in ipairs(items) do entry.index = position end
        refresh(items)
        save()
    end

    -- guarda qual texto pertence a qual jutsu antes de mexer na ordem
    function sync.snapshot()
        local map = {}
        for _, entry in ipairs(getList()) do map[entry] = widgets[entry.index] end
        return map
    end

    -- depois de mexer na ordem: renumera e reposiciona cada texto no jutsu certo
    function sync.renumberAndRemap(map)
        local items = getList()
        for position, entry in ipairs(items) do entry.index = position end
        for key in pairs(widgets) do widgets[key] = nil end
        for position, entry in ipairs(items) do
            local widget = map[entry]
            if widget then
                widgets[position] = widget
                if attachSpellWidgetCallbacks then attachSpellWidgetCallbacks(widget, position, items) end
            end
        end
        save()
    end

    return sync
end
