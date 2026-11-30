setDefaultTab("User")
UI.Label("~~ Contador de Trap ~~"):setColor(corText)
local liga = macro(1000, "Contador Trap", function() end)
-- ligado por padrao, como antes de ter o botao; depois vale o que o jogador deixar
if storage._macros["Contador Trap"] == nil then liga.setOn() end

storage.widgetPos = storage.widgetPos or {}
storage.specialCooldown = storage.specialCooldown or {}

local specialTriggerMessage = "Suiton Bakusui Shouha" -- Mensagem laranja
local specialCooldownTotal = 15000 -- Cooldown em milissegundos

local specialWidget = setupUI([[  
UIWidget
  background-color: black
  opacity: 0.8
  padding: 0 5
  focusable: true
  phantom: false
  draggable: true
]], g_ui.getRootWidget())

specialWidget.onDragEnter = function(widget, mousePos)
  if not modules.corelib.g_keyboard.isCtrlPressed() then return false end
  widget:breakAnchors()
  widget.movingReference = {
    x = mousePos.x - widget:getX(),
    y = mousePos.y - widget:getY()
  }
  return true
end

specialWidget.onDragMove = function(widget, mousePos, moved)
  local parent = widget:getParent():getRect()
  local x = math.min(math.max(parent.x, mousePos.x - widget.movingReference.x), parent.x + parent.width - widget:getWidth())
  local y = math.min(math.max(parent.y, mousePos.y - widget.movingReference.y), parent.y + parent.height - widget:getHeight())
  widget:move(x, y)
  storage.widgetPos["specialWidget"] = {x = x, y = y}
  return true
end

storage.widgetPos["specialWidget"] = storage.widgetPos["specialWidget"] or {}
specialWidget:setPosition({
  x = storage.widgetPos["specialWidget"].x or 200,
  y = storage.widgetPos["specialWidget"].y or 100
})

macro(100, function()
  -- desligado: some da tela, mas o tempo continua sendo contado
  if liga.isOff() then return specialWidget:hide() end
  specialWidget:show()
  local sp = storage.specialCooldown
  local now = os.time()

  if sp.cooldownUntil and now < sp.cooldownUntil then
    local restante = math.max(0, sp.cooldownUntil - now)
    specialWidget:setColor("red")
    specialWidget:setText("Trap: " .. restante .. "s")
  else
    specialWidget:setColor("green")
    specialWidget:setText("Trap: OK!")
  end
end)

onTalk(function(name, level, mode, text, channelId, pos)
  if name ~= player:getName() then return end

  local sp = storage.specialCooldown
  local now = os.time()

  if text:lower():find(specialTriggerMessage:lower()) then
    if not sp.cooldownUntil or now >= sp.cooldownUntil then
      sp.cooldownUntil = now + math.ceil(specialCooldownTotal / 1000)
    end
  end
end)
