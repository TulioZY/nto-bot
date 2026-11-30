setDefaultTab("User")
UI.Label("~~ Contador de Invi ~~"):setColor(corText)
local liga = macro(1000, "Contador Invi", function() end)
-- ligado por padrao, como antes de ter o botao; depois vale o que o jogador deixar
if storage._macros["Contador Invi"] == nil then liga.setOn() end

storage.widgetPos = storage.widgetPos or {}
storage.jutsuCooldown = storage.jutsuCooldown or {}

local triggerMessage = "Hiraishingiri" -- Mensagem laranja
local cooldownTotal = 10000 -- Cooldown em milissegundos

local jutsuWidget = setupUI([[  
UIWidget
  background-color: black
  opacity: 0.8
  padding: 0 5
  focusable: true
  phantom: false
  draggable: true
]], g_ui.getRootWidget())

jutsuWidget.onDragEnter = function(widget, mousePos)
  if not modules.corelib.g_keyboard.isCtrlPressed() then return false end
  widget:breakAnchors()
  widget.movingReference = {
    x = mousePos.x - widget:getX(),
    y = mousePos.y - widget:getY()
  }
  return true
end

jutsuWidget.onDragMove = function(widget, mousePos, moved)
  local parent = widget:getParent():getRect()
  local x = math.min(math.max(parent.x, mousePos.x - widget.movingReference.x), parent.x + parent.width - widget:getWidth())
  local y = math.min(math.max(parent.y, mousePos.y - widget.movingReference.y), parent.y + parent.height - widget:getHeight())
  widget:move(x, y)
  storage.widgetPos["jutsuWidget"] = {x = x, y = y}
  return true
end

storage.widgetPos["jutsuWidget"] = storage.widgetPos["jutsuWidget"] or {}
jutsuWidget:setPosition({
  x = storage.widgetPos["jutsuWidget"].x or 100,
  y = storage.widgetPos["jutsuWidget"].y or 100
})

macro(100, function()
  -- desligado: some da tela, mas o tempo continua sendo contado
  if liga.isOff() then return jutsuWidget:hide() end
  jutsuWidget:show()
  local jutsu = storage.jutsuCooldown
  local now = os.time()

  if jutsu.cooldownUntil and now < jutsu.cooldownUntil then
    local restante = math.max(0, jutsu.cooldownUntil - now)
    jutsuWidget:setColor("red")
    jutsuWidget:setText("Invi: " .. restante .. "s")
  else
    jutsuWidget:setColor("green")
    jutsuWidget:setText("Invi: OK!")
  end
end)

onTalk(function(name, level, mode, text, channelId, pos)
  if name ~= player:getName() then return end
  
  local jutsu = storage.jutsuCooldown
  local now = os.time()

  if text:lower():find(triggerMessage:lower()) then
    if not jutsu.cooldownUntil or now >= jutsu.cooldownUntil then
      jutsu.cooldownUntil = now + math.ceil(cooldownTotal / 1000)
    end
  end
end)
