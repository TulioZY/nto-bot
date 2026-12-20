-- Pure command producer: caller sends returned command, never this module.
local E={}
local function finite(n) return type(n)=='number' and n==n and n>=0 and n<math.huge end
local function copy(v) if type(v)~='table' then return v end local r={} for k,x in pairs(v) do r[k]=copy(x) end return r end
function E.new(core,spells,order,options)
    options=options or {};local map=core.validate(spells)
    if not map or type(order)~='table' or #order==0 then return nil,'invalid_data' end
    local count=0;local seen={};for k,id in pairs(order) do
        if type(k)~='number' or k%1~=0 or k<1 or k>#order or not map[id] or seen[id] then return nil,'invalid_order' end
        seen[id]=true;count=count+1
    end
    if count~=#order then return nil,'invalid_order' end
    if not finite(options.timeoutMs) or options.timeoutMs==0 then return nil,'timeout' end
    map=copy(map);order=copy(order)
    local state=core.newState();local armed=false;local last=0;local sequence=0;local session;local target;local used={}
    local api={}
    function api.stop(reason) armed=false;state.pending=nil;return nil,reason or 'stopped' end
    local function guard(now,g)
        if not armed then return nil,'not_armed' end
        if not finite(now) or now<last then return api.stop('clock') end
        last=now
        if type(g)~='table' then return api.stop('guards_missing') end
        -- Fail closed: host must positively establish all safety predicates.
        for _,key in ipairs({'comboEnabled','fugaClear','stopComboClear','manualClear','emblemAllowed','targetAlive','targetVisible','sameFloor','lineOfSight','resourcesSafe','contextUnchanged','metadataValid'}) do
            if g[key]~=true then return api.stop(key) end
        end
        if g.targetId~=target or not finite(g.targetDistance) then return api.stop('target') end
        if state.pending and now>=state.pending.deadline then return api.stop('timeout') end
        return true
    end
    function api.arm(meta,explicit,nonce)
        if armed then return nil,'already_armed' end
        if explicit~=true or type(nonce)~='string' or nonce=='' or used[nonce] then return nil,'confirmation' end
        if type(meta)~='table' or meta.mode~='executor' or meta.policy~='combo-lab-v1' or meta.evidenceValidated~=true or meta.configMatches~=true or meta.confirmationValidated~=true or meta.targetId==nil then return nil,'metadata' end
        used[nonce]=true;session=nonce;target=meta.targetId;armed=true
        -- Preserve confirmed cooldowns across stop/rearm; no free cooldown reset.
        return true
    end
    function api.tick(now,g)
        local ok,why=guard(now,g);if not ok then return nil,why end
        if state.pending then return nil,'pending' end
        local id,_,index=core.nextSpell(map,order,state,now,{targetDistance=g.targetDistance,eligible=g.eligible})
        if not id then return nil,'not_ready' end
        sequence=sequence+1
        local token=session..':'..sequence
        state.pending={id=id,index=index,token=token,sentAt=now,deadline=now+options.timeoutMs}
        return {id=id,spellCast=map[id].spellCast,token=token,targetId=target}
    end
    function api.confirm(event,now,g)
        local ok,why=guard(now,g);if not ok then return nil,why end
        local p=state.pending
        if type(event)~='table' or not p or event.token~=p.token or event.id~=p.id or event.targetId~=target or event.localPlayer~=true or event.accepted~=true then return nil,'uncorrelated' end
        core.confirm(map,order,state,p.id,now,p.index)
        return true
    end
    function api.reject(token) if state.pending and state.pending.token==token then return api.stop('rejected') end return nil,'uncorrelated' end
    function api.status() return {armed=armed,state=copy(state)} end
    return api
end
ComboLabExecutor=E
return E
