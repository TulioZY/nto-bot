-- Configurações iniciais
local link = "https://www.gunzodus.net/character/show/"
local spacing = "_"

setDefaultTab("MACROS")
local panelName = "playerList"
local color = "#03C04A"

if not storage[panelName] then
    storage[panelName] = {
        friendList = {}
    }
end

local config = storage[panelName]

-- Função de limpeza
local function clearCachedPlayers()
    CachedFriends = {}
end

-- Interface principal
rootWidget = g_ui.getRootWidget()
if rootWidget then
    local ListWindow = UI.createWindow('PlayerListWindow', rootWidget)
    ListWindow:hide()

    -- botao no painel EXTRAS (se nao existir, fica na aba Macros)
    UI.Button("Player List", function()
        ListWindow:show()
        ListWindow:raise()
        ListWindow:focus()
    end, extrasWindow and extrasWindow.content and extrasWindow.content.left)

    -- Criar aba Friends
    local TabBar = ListWindow.tmpTabBar
    TabBar:setContentWidget(ListWindow.tmpTabContent)

    local listPanel = g_ui.createWidget("tPanel")
    listPanel:setId("FriendsTab")
    TabBar:addTab("Friends", listPanel)

    local playerList = config.friendList
    local addButton = listPanel.add
    local nameTab = listPanel.name
    local list = listPanel.list

    for i, name in ipairs(playerList) do
        local label = UI.createWidget("PlayerLabel", list)
        label:setText(name)
        label.remove.onClick = function()
            table.remove(playerList, table.find(playerList, name))
            label:destroy()
            clearCachedPlayers()
        end
        label.onMouseRelease = function(widget, mousePos, mouseButton)
            if mouseButton == 2 then
                local menu = g_ui.createWidget('PopupMenu')
                menu:setGameMenu(true)
                menu:addOption('Check Player', function()
                    local pname = widget:getText():gsub(" ", spacing)
                    g_platform.openUrl(link .. pname)
                end, "")
                menu:addOption('Copy Name', function()
                    g_window.setClipboardText(widget:getText())
                end, "")
                menu:display(mousePos)
                return true
            end
        end
    end

    TabBar.buttonsPanel:getChildren()[1].onStyleApply = function(widget)
        if TabBar:getCurrentTab() == widget then
            widget:setColor(color)
        end
    end

    addButton.onClick = function()
        local names = string.split(nameTab:getText(), ",")
        if #names == 0 then
            warn("vBot[PlayerList]: Name is missing!")
            return
        end

        for i = 1, #names do
            local name = names[i]:trim()
            if name:len() > 0 and not table.find(playerList, name) then
                table.insert(playerList, name)
                local label = UI.createWidget("PlayerLabel", list)
                label:setText(name)
                label.remove.onClick = function()
                    table.remove(playerList, table.find(playerList, name))
                    label:destroy()
                    clearCachedPlayers()
                end
                label.onMouseRelease = function(widget, mousePos, mouseButton)
                    if mouseButton == 2 then
                        local menu = g_ui.createWidget('PopupMenu')
                        menu:setGameMenu(true)
                        menu:addOption('Check Player', function()
                            local pname = widget:getText():gsub(" ", "_")
                            g_platform.openUrl(link .. pname)
                        end, "")
                        menu:addOption('Copy Name', function()
                            g_window.setClipboardText(widget:getText())
                        end, "")
                        menu:display(mousePos)
                        return true
                    end
                end
                nameTab:setText("")
                clearCachedPlayers()
            end
        end
    end

    nameTab.onKeyPress = function(widget, keyCode, keyboardModifiers)
        if keyCode == 5 then -- Enter
            addButton.onClick()
            return true
        end
        return false
    end
end
