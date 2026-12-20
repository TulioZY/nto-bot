-- Fail-closed equipment transactions. See ../../EQUIPMENT.md for adapter contract.
ComboLabEquipment = {}
local E = ComboLabEquipment
local roles = {'weapon', 'shield'}
local function copy(v)
    if type(v) ~= 'table' then return v end
    local r = {}; for k,x in pairs(v) do r[k] = copy(x) end; return r
end
local function key(v) return type(v)=='string' and #v>0 end
local function check(s)
    assert(type(s)=='table' and s.verified==true, 'Inventário não comprovado; intervenção manual necessária')
    local b=s.bag
    assert(type(b)=='table' and key(b.key) and b.equipped==true and b.open==true, 'Abra a backpack equipada e comprove sua identidade')
    assert(type(b.free)=='number' and b.free>=0 and b.free%1==0, 'Espaço da backpack não comprovado')
    assert(type(s.slots)=='table' and type(s.items)=='table', 'Snapshot incompleto')
    local seen={}
    local function item(i)
        if i==nil then return end
        assert(type(i)=='table' and key(i.key) and i.exact==true and i.count==1, 'Identidade exata não comprovada; ID de tipo não basta')
        assert(not seen[i.key], 'Identidade ambígua/duplicada; restaure manualmente'); seen[i.key]=true
    end
    for _,r in ipairs(roles) do
        local slot=s.slots[r]
        assert(type(slot)=='table' and slot.proven==true and type(slot.slot)=='number' and slot.slot%1==0 and slot.slot>0, 'Slot sem evidência; remova equipamento manualmente')
        item(slot.item)
    end
    assert(s.slots.weapon.slot~=s.slots.shield.slot, 'Slots coincidentes')
    for _,i in pairs(s.items) do item(i) end
    return s
end
local function journalValid(j)
    assert(type(j)=='table' and j.version==1 and key(j.bag) and type(j.entries)=='table', 'Journal inválido; recuperação manual')
    assert(j.phase=='preparing' or j.phase=='ready' or j.phase=='restoring' or j.phase=='restored', 'Fase inválida')
    local seen,slots={},{}
    for _,r in ipairs(roles) do
        local e=j.entries[r]
        assert(type(e)=='table' and type(e.slot)=='number' and e.slot>0 and e.slot%1==0 and not slots[e.slot], 'Slots inválidos no journal')
        slots[e.slot]=true
        assert(e.key==false or key(e.key), 'Identidade inválida no journal')
        if e.key then assert(not seen[e.key], 'Journal ambíguo'); seen[e.key]=true end
    end
    if j.pending then
        local p=j.pending
        assert(type(p)=='table' and (p.direction=='store' or p.direction=='restore') and (p.role=='weapon' or p.role=='shield') and j.entries[p.role].key, 'Movimento pendente inválido')
    end
end
function E.new(adapter)
    local a=adapter or {}; local c={state='idle',message='',j=nil,waits=0,broken=false}
    function c:status() return {state=self.state,ready=self.state=='ready',message=self.message,journal=copy(self.j)} end
    local function block(msg) c.state='blocked'; c.message=tostring(msg); return c:status() end
    local function save()
        local ok,result=pcall(a.saveJournal,copy(c.j))
        if not ok or result~=true then c.broken=true; error('Persistência não confirmada; journal preservado, recuperação manual') end
    end
    local function observe() return check(a.observe()) end
    local function compatible(s)
        assert(s.bag.key==c.j.bag,'Backpack mudou; restaure manualmente')
        for _,r in ipairs(roles) do assert(s.slots[r].slot==c.j.entries[r].slot,'Mapeamento dos slots mudou') end
    end
    local function locate(s,r)
        local e=c.j.entries[r]; local it=s.slots[r].item
        if not e.key then assert(it==nil,'Slot originalmente vazio foi ocupado manualmente'); return 'empty' end
        if it then assert(it.key==e.key,'Slot ocupado manualmente; não será substituído'); return 'slot' end
        for _,v in pairs(s.items) do if v.key==e.key then return 'bag' end end
        error('Item exato ausente/transformado; restaure manualmente')
    end
    local function step()
        assert(not c.broken,'Persistência indisponível; reinicie após recuperação manual')
        if c.state=='recovering' then
            c.j.phase='restoring'; save(); c.state='restoring'
        end
        local s=observe(); compatible(s)
        -- Validate BOTH slots before issuing any move.
        local loc={}; for _,r in ipairs(roles) do loc[r]=locate(s,r) end
        if c.j.pending then
            local p=c.j.pending; local expected=p.direction=='store' and 'bag' or 'slot'
            if loc[p.role]~=expected then
                c.waits=c.waits+1
                assert(c.waits<=20,'Transferência sem confirmação; não repetir movimento; recuperação manual')
                return c:status()
            end
            c.j.pending=nil; c.waits=0; save()
        end
        local restoring=c.state=='restoring' or c.state=='recovering'
        if c.state=='ready' then
            for _,r in ipairs(roles) do assert(loc[r]=='bag' or loc[r]=='empty','Equipamento alterado durante teste') end
            return c:status()
        end
        for _,r in ipairs(roles) do
            local need=restoring and 'bag' or 'slot'
            if loc[r]==need then
                if not restoring then assert(s.bag.free>=1,'Backpack sem espaço; recuperação necessária') end
                c.j.pending={role=r,direction=restoring and 'restore' or 'store'}; save()
                local e=c.j.entries[r]
                -- Write-ahead record is durable BEFORE any potentially asynchronous move.
                local ok,result=pcall(a.move,{direction=c.j.pending.direction,bag=c.j.bag,slot=e.slot,key=e.key})
                assert(ok and result==true,'Movimento falhou/incerto; journal mantido, confirme manualmente')
                return c:status()
            end
        end
        c.j.phase=restoring and 'restored' or 'ready'; save()
        c.state=c.j.phase
        c.message=restoring and 'Equipamentos originais restaurados e confirmados' or 'Slots vazios e transferência confirmados'
        return c:status()
    end
    local function guarded(fn)
        local ok,result=pcall(fn); if not ok then return block(result) end; return result
    end
    function c:begin()
        return guarded(function()
            assert(self.state=='idle' or self.state=='restored','Equipamento ocupado/bloqueado; restaure antes')
            assert(not self.broken,'Persistência indisponível')
            local s=observe(); local n=0; local entries={}
            for _,r in ipairs(roles) do local v=s.slots[r]; entries[r]={slot=v.slot,key=v.item and v.item.key or false}; if v.item then n=n+1 end end
            assert(s.bag.free>=n,'Backpack equipada sem espaço para arma e escudo')
            self.j={version=1,phase='preparing',bag=s.bag.key,entries=entries}
            save(); self.state='preparing'; self.message='Guardando equipamentos; testes bloqueados'
            return self:status()
        end)
    end
    function c:restore(reason)
        return guarded(function()
            assert(not self.broken,'Persistência indisponível; recuperação manual')
            if not self.j then return self:status() end
            self.state='restoring'; self.message=reason or 'Restaurando equipamentos'
            self.j.phase='restoring'; save(); return step()
        end)
    end
    function c:tick(targetAlive)
        if targetAlive==false and self.j and self.state~='restored' and self.state~='blocked' then return self:restore('Alvo perdido') end
        if self.state=='idle' or self.state=='restored' or self.state=='blocked' then return self:status() end
        local result=guarded(step)
        -- Observable failures stop readiness immediately. Never guess after uncertain moves.
        return result
    end
    local ok,err=pcall(function()
        for _,name in ipairs({'loadJournal','saveJournal','observe','move'}) do assert(type(a[name])=='function','Adapter incompleto: '..name) end
        local j=a.loadJournal()
        if j~=nil then journalValid(j); c.j=copy(j); if j.phase~='restored' then c.state='recovering'; c.message='Recuperando journal pendente' end end
    end)
    if not ok then c.broken=true; block(err) end
    return c
end
function E.runtimeAdapter(callbacks)
    local p=callbacks or {}
    return {
        loadJournal=p.loadJournal, saveJournal=p.saveJournal,
        observe=function() error('Teste bloqueado: identidade física persistente, slot de escudo e vínculo da backpack não comprovados. Remova/restaure manualmente; não iniciar teste automático.') end,
        move=function() return false end
    }
end
return E
