setDefaultTab("User")

local virar = UI.Label()
virar:setColor(corText)
virar:setText("~~ Vira Target ~~")


macro(1, 'Face Target V1', function()
    if not g_game.isAttacking() then return end
    local tt = g_game.getAttackingCreature()
    local tx, ty = tt:getPosition().x, tt:getPosition().y
    local px, py = pos().x, pos().y
    local dir = player:getDirection()
    local tdx, tdy = math.abs(tx - px), math.abs(ty - py)
  
    -- Verifica distância máxima
    if (tdy >= 2 and tdx >= 2) or tdx > 7 or tdy > 7 then return end
  
    -- Determina direção baseada na posição relativa
    local targetDir = (tdy >= tdx) and ((ty > py) and 2 or 0) or ((tx > px) and 1 or 3)
  
    -- Muda de direção apenas se necessário
    if dir ~= targetDir then
      turn(targetDir)
    end
  end)

macro(200,"Face Target V2",function()
  if not g_game.isAttacking() then return end
  local cpos = g_game.getAttackingCreature():getPosition()
  local pos = player:getPosition()
  local diffx = cpos.x - pos.x
  local diffy = cpos.y - pos.y
  local candidates = {}
  if diffx == 1 and diffy == 1 then
    candidates = {{x=pos.x+1, y=pos.y, z=pos.z}, {x=pos.x, y=pos.y-1, z=pos.z}}
  elseif diffx == -1 and diffy == 1 then
    candidates = {{x=pos.x-1, y=pos.y, z=pos.z}, {x=pos.x, y=pos.y-1, z=pos.z}}
  elseif diffx == -1 and diffy == -1 then
    candidates = {{x=pos.x, y=pos.y-1, z=pos.z}, {x=pos.x-1, y=pos.y, z=pos.z}} 
  elseif diffx == 1 and diffy == -1 then
    candidates = {{x=pos.x, y=pos.y-1, z=pos.z}, {x=pos.x+1, y=pos.y, z=pos.z}}       
  else
    local dir = player:getDirection()
    if diffx == 1 and dir ~= 1 then turn(1)
    elseif diffx == -1 and dir ~= 3 then turn(3)
    elseif diffy == 1 and dir ~= 2 then turn(2)
    elseif diffy == -1 and dir ~= 0 then turn(0)
    end
  end
  for _, candidate in ipairs(candidates) do
    local tile = g_map.getTile(candidate)
    if tile and tile:isWalkable() then
      autoWalk(candidate, 10, {precision = 0, ignoreNonPathable=true})
      delay(350)
      return
    end
  end
end)