-- Persistent configuration; all execution state is session-local. Only hook dispatches.
local A={VERSION=1}
local function copy(v) if type(v)~='table' then return v end local r={} for k,x in pairs(v) do r[k]=copy(x) end return r end
local function equal(a,b) if type(a)~=type(b) then return false end;if type(a)~='table' then return a==b end;for k,v in pairs(a) do if not equal(v,b[k]) then return false end end;for k in pairs(b) do if a[k]==nil then return false end end;return true end
local function norm(s) return type(s)=='string' and s:lower():match('^%s*(.-)%s*$') or '' end
local function finite(n) return type(n)=='number' and n==n and n>=0 and n<math.huge end
local function dense(t) if type(t)~='table' then return false end local n=0;for k in pairs(t) do if type(k)~='number' or k%1~=0 or k<1 or k>#t then return false end;n=n+1 end;return n==#t end
local function projection(p) local rows=copy(p.comboSpells);if type(rows)=='table' then for _,r in pairs(rows) do if type(r)=='table' then r.widgetPos=nil;r.cooldownSpells=nil end end end;return {comboSpells=rows,comboLabRotation=copy(p.comboLabRotation)} end
function A.validate(core,p,scope)
    local m=p.comboLabRotation
    local canonical=ComboLabBridge and ComboLabBridge.canonicalScope
    local current=canonical and canonical(scope)
    local saved=canonical and type(m)=='table' and canonical(m.scope)
    if not current or not saved then return nil,'scope' end
    if type(m)~='table' or m.version~=1 or m.engine~='core-v1' or m.optIn~=true or m.tickMs~=100 or not equal(saved,current) then return nil,'metadata_scope' end
    for _,k in ipairs({'character','world','config','clientVersion'}) do if not scope or scope[k]==nil or scope[k]=='' then return nil,'scope' end end
    if not dense(m.order) or not dense(m.spells) or not dense(p.comboSpells) or #m.order==0 or #m.order~=#m.spells or #m.order~=#p.comboSpells then return nil,'shape' end
    local map=core.validate(m.spells);if not map then return nil,'model' end
    local seen,aliases,casts={},{},{};local wait=0
    for i,id in ipairs(m.order) do
        local s,row=map[id],p.comboSpells[i]
        if not s or type(row)~='table' or seen[id] or row.index~=i or type(row.enabled)~='boolean' or row.spellCast~=s.spellCast or row.orangeSpell~=s.orangeSpell or row.distance~=s.distance or row.cooldown~=s.cooldownMs then return nil,'mapping' end
        seen[id]=true;local alias,cast=norm(s.orangeSpell),norm(s.spellCast)
        if alias=='' or aliases[alias] or casts[cast] then return nil,'alias' end;aliases[alias]=id;casts[cast]=true
        wait=math.max(wait,s.cooldownMs,s.lockMs,s.groupCooldownMs or 0)
        for _,ms in pairs(s.pairLocks or {}) do wait=math.max(wait,ms) end
    end
    return map,aliases,wait
end
function A.new(core)
    local e={};local snapshot,map,aliases,order,state,native,scope,last,untilAt,maxWait,blocked,lastTalk
    local function stop(reason,latch)
        if state then state.pending=nil end
        if native then native.release() end
        e.reason=reason;if latch then blocked=true end
        return true
    end
    function e.invalidate(reason) snapshot=nil;return stop(reason or 'configuration_changed') end
    function e.status() return {owned=snapshot~=nil,blocked=blocked==true,reason=e.reason,waitUntil=untilAt,state=copy(state)} end
    local function check(now,p,s)
        if not finite(now) or (last and now<last) then stop('clock',true);return false end;last=now
        if not equal(scope,ComboLabBridge.canonicalScope(s)) or not equal(snapshot,projection(p)) then stop('configuration_changed',true);return false end
        if state and state.pending and now>=state.pending.deadline then stop('timeout',true);return false end
        return not blocked
    end
    local function guards(id)
        local ok,g=pcall(native.guards,id and map[id] or nil)
        if not ok or type(g)~='table' or g.allowed~=true or g.targetId==nil or not finite(g.targetDistance) then return nil end
        return g
    end
    function e.hook(n,p,s)
        native=n
        if p.comboLabRotation==nil then if snapshot then stop('restored') end;snapshot=nil;return false end
        local now=n.clock()
        if not snapshot or not equal(snapshot,projection(p)) then
            snapshot=projection(p);scope=ComboLabBridge and ComboLabBridge.canonicalScope(s);state=core.newState();last=now;lastTalk=nil;blocked=false
            local a,b,c=A.validate(core,p,s);map,aliases,maxWait=a,b,c;order=type(p.comboLabRotation)=='table' and copy(p.comboLabRotation.order) or nil
            if not a or not finite(now) then stop('invalid_metadata',true);return true end
            untilAt=now+maxWait;stop('baseline_wait');return true
        end
        if not check(now,p,s) then n.release();return true end
        if n.experimentSelected() then untilAt=math.max(untilAt,now+maxWait);stop('experiment');return true end
        if now<untilAt then n.release();return true end
        local g=guards()
        now=n.clock();if not check(now,p,s) then return true end
        if not g then if state.pending then stop('interrupted',true) end;return true end
        if state.pending then if g.targetId~=state.pending.targetId then stop('target_changed',true) end;return true end
        local eligible={};for i,id in ipairs(order) do local q=guards(id);now=n.clock();if not check(now,p,s) then return true end;eligible[id]=p.comboSpells[i].enabled==true and q~=nil and q.targetId==g.targetId end
        local id,_,index=core.nextSpell(map,order,state,now,{targetDistance=g.targetDistance,eligible=eligible})
        if not id then return true end
        local q=guards(id)
        now=n.clock();if not check(now,p,s) then return true end
        if not q or q.targetId~=g.targetId then return true end
        -- Reselect after native getters, using final time and distance.
        local selected,_,selectedIndex=core.nextSpell(map,order,state,now,{targetDistance=q.targetDistance,eligible=eligible})
        if selected~=id then return true end;index=selectedIndex
        state.pending={id=id,index=index,targetId=q.targetId,sentAt=now,deadline=now+1000}
        local ok,result=pcall(n.send,map[id].spellCast)
        if not ok or result==false then stop('send_uncertain',true) end
        return true
    end
    function e.event(n,p,s,name,mode,text)
        native=n
        if not snapshot or type(s)~='table' or name~=s.character or mode~=44 then return end
        local now=n.clock();if not check(now,p,s) then return end
        if n.experimentSelected() then stop('experiment');untilAt=now+maxWait;return end
        if now<untilAt then untilAt=now+maxWait;stop('baseline_talk');return end
        if lastTalk==now then stop('duplicate_talk',true);return end;lastTalk=now
        local pending=state.pending;local id=aliases[norm(text)]
        if not pending or id~=pending.id or now<pending.sentAt then stop('ambiguous_talk',true);return end
        local g=guards(id)
        -- Preserve reception time for Core, reject expiry/regression during getters.
        if not check(n.clock(),p,s) then return end
        if not g or g.targetId~=pending.targetId then stop('confirmation_guards',true);return end
        core.confirm(map,order,state,id,now,pending.index);e.reason='confirmed'
    end
    return e
end
-- Global hook lazily creates a single session authority, independent of entry/UI.
local singleton
function A.hook(native,profile,scope)
    if not singleton then singleton=A.new(assert(ComboLabCore)) end
    return singleton.hook(native,profile,scope)
end
function A.event(...) if singleton then return singleton.event(...) end end
function A.invalidate(reason) if singleton then return singleton.invalidate(reason) end end
function A.status() return singleton and singleton.status() or {owned=false,reason='not_hydrated'} end
ComboLabAppliedCombo=A
return A
