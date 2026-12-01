---------------- BUNSHIN --------------

setDefaultTab("User")

local clones = UI.Label()
clones:setColor(corText)
clones:setText("~~ Clones ~~")

UI.Separator()

-- Define o valor padrão da magia se ainda não estiver no storage
storage.bunshinSpell = storage.bunshinSpell or "bunshin no jutsu"

-- Cria o TextEdit com o valor padrão
addTextEdit("bunshinSpell", storage.bunshinSpell, function(widget, text)
  storage.bunshinSpell = text
end):setTooltip("Digite o nome da magia que voce usa para criar clones.")

local hpPercent = 99

macro(2500, "Bunshin", function() 
  if hppercent() <= hpPercent then
    say(storage.bunshinSpell)
  end
end)
