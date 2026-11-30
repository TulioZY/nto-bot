---------------- BUNSHIN --------------

setDefaultTab("Macros")

local clones = UI.Label()
clones:setColor(corText)
clones:setText(" ~~ Clones ~~")

local healingSpell = 'taju kagebunshin no jutsu' 
local hpPercent = 99

macro(2500, "Bunshin", function() 
  if (hppercent() <= hpPercent) then say(healingSpell) 
  end 
end)