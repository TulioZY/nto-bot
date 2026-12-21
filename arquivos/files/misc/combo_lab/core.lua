-- Combo Lab: pure Lua 5.1+, no game/API/clock dependencies.
local C = { VERSION = '2.1.0' }
local huge = math.huge
local function number(x) return type(x)=='number' and x==x and x>=0 and x<huge end
local function copy(t) local r={} for k,v in pairs(t or {}) do r[k]=type(v)=='table' and copy(v) or v end return r end
local function fail(code, detail) return {code=code, detail=detail} end
function C.validate(spells)
    local errors, map = {}, {}
    if type(spells)~='table' or #spells==0 then return nil,{fail('no_spells')} end
    for i,s in ipairs(spells) do
        if type(s)~='table' then return nil,{fail('invalid_spell',i)} end
        local id=s.id
        if (type(id)~='string' and type(id)~='number') or id=='' or (type(id)=='number' and not number(id)) then
            errors[#errors+1]=fail('invalid_id',i)
        elseif map[id] then errors[#errors+1]=fail('duplicate_id',id) else map[id]=s end
        for _,k in ipairs({'damageMean','cooldownMs','lockMs','damageDelayMs','distance'}) do
            if not number(s[k]) then errors[#errors+1]=fail('missing_or_invalid_'..k,id) end
        end
        for _,k in ipairs({'spellCast','orangeSpell'}) do
            if type(s[k])~='string' or s[k]=='' then errors[#errors+1]=fail('missing_or_invalid_'..k,id) end
        end
        if s.effectDamageSchedule~=nil then
            if s.multiHit~=true or type(s.effectDamageSchedule)~='table' or #s.effectDamageSchedule<1 or #s.effectDamageSchedule>36 then errors[#errors+1]=fail('invalid_damage_schedule',id)
            else
                local sum,last=0,-1
                for _,part in ipairs(s.effectDamageSchedule) do
                    if type(part)~='table' or not number(part.offsetMs) or not number(part.damage) or part.damage<=0 or part.offsetMs<=last or part.offsetMs>35000 then errors[#errors+1]=fail('invalid_damage_schedule_part',id);break end
                    sum=sum+part.damage;last=part.offsetMs
                end
                if number(s.damageMean) and math.abs(sum-s.damageMean)>math.max(0.01,s.damageMean*0.000001) then errors[#errors+1]=fail('damage_schedule_sum_mismatch',id) end
            end
        end
        if s.group~=nil and (type(s.group)~='string' or not number(s.groupCooldownMs)) then errors[#errors+1]=fail('invalid_group',id) end
        if s.pairLocks~=nil and type(s.pairLocks)~='table' then errors[#errors+1]=fail('invalid_pair_locks',id) end
        if number(s.cooldownMs) and number(s.lockMs) and s.cooldownMs==0 and s.lockMs==0 then errors[#errors+1]=fail('zero_time_cycle',id) end
    end
    for _,s in ipairs(spells) do
        if type(s.pairLocks)=='table' then for id,ms in pairs(s.pairLocks) do
            if not map[id] or not number(ms) then errors[#errors+1]=fail('invalid_pair_lock',s.id) end
        end end
    end
    if #errors>0 then return nil,errors end
    return map,errors
end
function C.newState() return {cursor=1,readyAt={},groupReadyAt={},pairReadyAt={},lockUntil=0} end
local function ready(s,st,options)
    if options.targetDistance and s.distance<options.targetDistance then return huge end
    if options.eligible and options.eligible[s.id]==false then return huge end
    return math.max(st.lockUntil,st.readyAt[s.id] or 0,st.pairReadyAt[s.id] or 0,s.group and st.groupReadyAt[s.group] or 0)
end
-- Pure selector: never advances cursor or assumes a sent cast succeeded.
function C.nextSpell(map,order,state,nowMs,options)
    options=options or {}
    if state.pending then return nil,nil,'awaiting_confirmation' end
    local earliest=huge
    -- Regra do combo nativo (C_Loader/painel de Combo): o primeiro jutsu pronto da lista, de cima para baixo.
    -- options.policy=='cursor' mantem o rodizio antigo.
    local startAt=options.policy=='cursor' and state.cursor or 1
    for offset=0,#order-1 do
        local i=((startAt-1+offset)%#order)+1
        local s=map[order[i]]
        local at=ready(s,state,options)
        if at<=nowMs then return s.id,nowMs,i end
        earliest=math.min(earliest,at)
    end
    return nil,earliest,'not_ready'
end
-- Only call on confirmed success, using confirmation timestamp; updates in place.
function C.confirm(map,order,state,id,confirmedAt,index)
    local s=assert(map[id],'unknown spell')
    assert(order[index]==id,'confirmation index mismatch')
    state.readyAt[id]=math.max(state.readyAt[id] or 0,confirmedAt+s.cooldownMs)
    local scale=state.lockScale or 1
    state.lockUntil=math.max(state.lockUntil,confirmedAt+math.max(s.lockMs,state.minLockMs or 0)*scale)
    if s.group then state.groupReadyAt[s.group]=math.max(state.groupReadyAt[s.group] or 0,confirmedAt+s.groupCooldownMs) end
    for other,ms in pairs(s.pairLocks or {}) do state.pairReadyAt[other]=math.max(state.pairReadyAt[other] or 0,confirmedAt+ms*scale) end
    state.cursor=index%#order+1
    state.pending=nil
end
local function simulate(spells,order,horizon,options,incremental)
    options=options or {}
    local map,errors=C.validate(spells)
    if not map then return {ok=false,errors=errors} end
    if not number(horizon) or horizon<=0 then return {ok=false,errors={fail('invalid_horizon')}} end
    if options.targetDistance~=nil and not number(options.targetDistance) then return {ok=false,errors={fail('invalid_target_distance')}} end
    if type(order)~='table' or #order==0 then return {ok=false,errors={fail('empty_order')}} end
    local seen={}
    for _,id in ipairs(order) do
        if not map[id] or seen[id] then return {ok=false,errors={fail('invalid_order',id)}} end
        seen[id]=true
    end
    for _,k in ipairs({'tickMs','confirmationLatencyMs'}) do
        if options[k]~=nil and not number(options[k]) then return {ok=false,errors={fail('invalid_'..k)}} end
    end
    local interval=options.tickMs or 0
    local latency=options.confirmationLatencyMs or 0
    -- Time above a normal shared exhaust (roughly 0.5s) is the actionable gap.
    -- This is a heuristic threshold, not a promise of uninterrupted damage.
    local gapBudget=options.continuityGapMs or 700
    if not number(gapBudget) then return {ok=false,errors={fail('invalid_continuity_gap')}} end
    local function nextTick(t) if interval==0 then return t end return math.ceil(t/interval)*interval end
    local st=C.newState()
    -- Exhaust minimo entre dois jutsus (~500 ms no jogo): o modelo mede 100 ms, o que deixava a simulacao otimista demais.
    st.minLockMs=options.exhaustMs or 500
    st.lockScale=options.lockScale or 1
    local result={ok=true,order=copy(order),horizonMs=horizon,casts={},timeline={},idleMs=0,avoidableIdleMs=0,unavoidableIdleMs=0,busyLockMs=0,globalBlockedMs=0,confirmationWaitMs=0,tickWaitMs=0,assumptions={'successful_confirmation','constant_damage_mean','all_initially_ready'}}
    result.timingIdealized=options.tickMs==nil or options.confirmationLatencyMs==nil
    result.tickMs=interval;result.confirmationLatencyMs=latency
    if options.tickMs==nil then result.assumptions[#result.assumptions+1]='ideal_event_driven_ticks' end
    if options.confirmationLatencyMs==nil then result.assumptions[#result.assumptions+1]='instant_success_confirmation' end
    local function pause(a,b,pending)
        if b<=a then return end
        local duration=b-a
        result.idleMs=result.idleMs+duration
        if pending then
            result.confirmationWaitMs=result.confirmationWaitMs+duration
            result.unavoidableIdleMs=result.unavoidableIdleMs+duration
            return
        end
        local locked=math.max(0,math.min(b,st.lockUntil)-a)
        result.busyLockMs=result.busyLockMs+locked
        result.globalBlockedMs=result.globalBlockedMs+locked
        local available=huge
        for _,s in ipairs(spells) do available=math.min(available,ready(s,st,options)) end
        local avoid=math.max(0,b-math.max(a,available))
        result.avoidableIdleMs=result.avoidableIdleMs+avoid
        result.unavoidableIdleMs=result.unavoidableIdleMs+duration-avoid
    end
    local now,count=0,0
    local function advanceCast()
        if now>=horizon then return false end
        local id,at,index=C.nextSpell(map,order,st,now,options)
        if not id then
            local stop=math.min(nextTick(at),horizon)
            pause(now,stop,false)
            if at<horizon then result.tickWaitMs=result.tickWaitMs+math.max(0,stop-math.max(now,at)) end
            now=stop
        else
            count=count+1
            if count>(options.maxCasts or 100000) then return {ok=false,errors={fail('cast_limit',count)},partial=result} end
            local s=map[id]
            local confirmed=now+latency
            st.pending={id=id}
            local cast={id=id,atMs=now}
            result.casts[#result.casts+1]=cast
            pause(now,math.min(confirmed,horizon),true)
            if confirmed>=horizon then now=horizon
            else
                C.confirm(map,order,st,id,confirmed,index)
                cast.confirmedAtMs=confirmed
                if type(s.effectDamageSchedule)=='table' then
                    -- Extended multi-hit effects may continue well past personal cooldown.
                    -- Only hits that occur inside the chosen time horizon count as damage.
                    for _,part in ipairs(s.effectDamageSchedule) do
                        local hit=confirmed+part.offsetMs
                        if hit<horizon then result.timeline[#result.timeline+1]={id=id,atMs=hit,damage=part.damage} end
                    end
                else
                    local hit=confirmed+s.damageDelayMs
                    if hit<horizon then result.timeline[#result.timeline+1]={id=id,atMs=hit,damage=s.damageMean} end
                end
                local resume=interval>0 and math.max(nextTick(confirmed),now+interval) or confirmed
                resume=math.min(resume,horizon)
                pause(confirmed,resume,false)
                local _,readyAt=C.nextSpell(map,order,st,confirmed,options)
                result.tickWaitMs=result.tickWaitMs+math.max(0,resume-math.max(confirmed,readyAt))
                now=resume
            end
        end
    end
    -- Explicit continuations, using only public sandbox primitives.
    local width,start,i,j,leftEnd,rightEnd,out=1,1,nil,nil,nil,nil,{}
    local function advanceSort()
        if width>=#result.timeline then return false end
        if start>#result.timeline then
            result.timeline=out;out={};width=width*2;start=1;i=nil
            return true
        end
        if not i then
            i=start;j=start+width
            leftEnd=math.min(start+width-1,#result.timeline)
            rightEnd=math.min(start+2*width-1,#result.timeline)
        end
        if i<=leftEnd or j<=rightEnd then
            if i<=leftEnd and (j>rightEnd or result.timeline[i].atMs<=result.timeline[j].atMs) then
                out[#out+1]=result.timeline[i];i=i+1
            else out[#out+1]=result.timeline[j];j=j+1 end
        else start=start+2*width;i=nil end
        return true
    end
    local total,d10,d60,first3,last,gap=0,0,0,0,0,0
    local opening=options.openingMs or 10000
    if not number(opening) then return {ok=false,errors={fail('invalid_opening')}} end
    local post=0
    local hitIndex=0
    local function advanceDamage()
        hitIndex=hitIndex+1
        local e=result.timeline[hitIndex]
        if not e then return false end
        total=total+e.damage
        if e.atMs<10000 then d10=d10+e.damage end
        if e.atMs<3000 then first3=first3+e.damage end
        if e.atMs<60000 then d60=d60+e.damage end
        if e.atMs>=opening then post=post+e.damage end
        if e.damage>0 then
            if result.firstDamageMs==nil then result.firstDamageMs=e.atMs end
            gap=math.max(gap,e.atMs-last); last=e.atMs
        end
    end
    local lastCast,castGap,castIndex=0,0,0
    local longCastGapMs,longCastGapCount=0,0
    local burstLastCast,burstGap,burstLongGapMs=0,0,0
    local openingIDs={}
    local function advanceGap()
        castIndex=castIndex+1
        local e=result.casts[castIndex]
        if not e then return false end
        if #openingIDs<4 then openingIDs[#openingIDs+1]=tostring(e.id) end
        local intervalMs=e.atMs-lastCast
        castGap=math.max(castGap,intervalMs)
        local excess=math.max(0,intervalMs-gapBudget)
        longCastGapMs=longCastGapMs+excess
        if excess>0 then longCastGapCount=longCastGapCount+1 end
        lastCast=e.atMs
        if e.atMs<math.min(10000,horizon) then
            local burstInterval=e.atMs-burstLastCast
            burstGap=math.max(burstGap,burstInterval)
            burstLongGapMs=burstLongGapMs+math.max(0,burstInterval-gapBudget)
            burstLastCast=e.atMs
        end
    end
    local function finalize()
        result.totalDamage=total; result.dps=total/(horizon/1000)
        -- Unobserved complete windows stay absent, not extrapolated.
        if horizon>=10000 then result.damage10=d10 end
        if horizon>=60000 then result.damage60=d60 end
        result.maxDamageGapMs=math.max(gap,horizon-last)
        result.maxGapMs=result.maxDamageGapMs -- legacy damage-gap alias
        local tail=horizon-lastCast
        result.maxCastGapMs=math.max(castGap,tail)
        longCastGapMs=longCastGapMs+math.max(0,tail-gapBudget)
        if tail>gapBudget then longCastGapCount=longCastGapCount+1 end
        result.longCastGapMs=longCastGapMs
        result.longCastGapCount=longCastGapCount
        local burstHorizon=math.min(10000,horizon)
        result.burst10MaxCastGapMs=math.max(burstGap,burstHorizon-burstLastCast)
        result.burst10LongCastGapMs=burstLongGapMs+math.max(0,burstHorizon-burstLastCast-gapBudget)
        result.first3sDamage=first3
        result.openingSignature=table.concat(openingIDs,'|')
        result.continuityGapMs=gapBudget
        result.cooldownBlockedMs=math.max(0,result.unavoidableIdleMs-result.globalBlockedMs-result.confirmationWaitMs)
        result.postOpeningDamage=post
        if horizon>opening then result.postOpeningDps=post/((horizon-opening)/1000) end
        result.noActionAvailableMs=result.unavoidableIdleMs
        result.availableOpportunityMs=result.avoidableIdleMs
        return result
    end
    local phases={advanceCast,advanceSort,advanceDamage,advanceGap,finalize}
    local phase=1
    local function advance()
        local value=phases[phase]()
        if type(value)=='table' then return value end
        if value==false then phase=phase+1 end
    end
    if incremental then return {advance=advance} end
    while true do local r=advance();if r then return r end end
end
function C.simulate(spells,order,horizonMs,options) return simulate(spells,order,horizonMs,options) end
-- Complete enumeration through seven skills. Above seven the factorial growth
-- requires a bounded heuristic search, whose budget still increases with the
-- size of the submitted catalogue. Numbers describe simulations, NOT real casts.
function C.searchPlan(count)
    if type(count)~='number' or count%1~=0 or count<1 then return nil end
    local exact=math.min(count,7)
    local total,part=0,1
    for size=1,exact do part=part*(count-size+1);total=total+part end
    if count<=7 then
        return {skillCount=count,totalCandidates=total,candidateLimit=total,
            exhaustive=true,searchMethod='exhaustive_permutations',deadlineMs=count==7 and 240000 or 45000,
            longSearch=count>=7}
    end
    -- The factorial total remains available as context (up to 12 skills);
    -- the adaptive cap prevents minutes of UI work for millions of orders.
    local allTotal=total
    if count<=12 then
        for size=8,count do part=part*(count-size+1);allTotal=allTotal+part end
    else allTotal=nil end
    local cap=math.min(50000,20000+6000*(count-8))
    return {skillCount=count,totalCandidates=allTotal,candidateLimit=cap,
        exhaustive=false,searchMethod='incremental_neighborhood_heuristic',deadlineMs=math.min(300000,270000+30000*(count-8)),longSearch=true}
end
function C.optimize(spells,mode,options)
    options=copy(options or {}); spells=copy(spells)
    -- Mesma lista de jutsus => mesma busca => mesmo resultado (a ordem em que foram marcados nao importa).
    do
        local plain=type(spells)=='table'
        if plain then for _,s in ipairs(spells) do if type(s)~='table' or s.id==nil then plain=false end end end
        if plain then table.sort(spells,function(x,y) return tostring(x.spellCast or x.id)<tostring(y.spellCast or y.id) end) end
    end
    local job={done=false,cancelled=false,evaluated=0,top={},discards={},discardCount=0,truncated=false}
    local map,errors=C.validate(spells)
    if not map or (mode~='Burst10' and mode~='DPS60') then job.done=true; job.errors=errors; if map then job.errors={fail('invalid_mode')} end; return job end
    local function integer(x) return number(x) and x>=1 and x%1==0 end
    for _,k in ipairs({'maxCandidates','topK','maxSubsetSize','maxCasts','maxDiscards'}) do
        if options[k]~=nil and not integer(options[k]) then job.done=true;job.errors={fail('invalid_'..k)};return job end
    end
    for _,k in ipairs({'maxIdleMs','maxAvoidableIdleMs','maxNoActionAvailableMs','maxGapMs','maxCastGapMs','maxDamageGapMs','minDamage60','minPostOpeningDps','openingMs','targetDistance','tickMs','confirmationLatencyMs','damageTolerance','continuityGapMs'}) do
        if options[k]~=nil and not number(options[k]) then job.done=true;job.errors={fail('invalid_'..k)};return job end
    end
    local plan=C.searchPlan(#spells)
    local limit=options.maxCandidates or plan.candidateLimit
    local maxSize=math.min(#spells,options.maxSubsetSize or #spells)
    local total,permutations=0,1
    if #spells<=7 then for length=1,maxSize do
        permutations=permutations*(#spells-length+1);total=total+permutations
    end end
    job.candidateLimit=#spells<=7 and math.min(limit,total) or limit
    job.totalCandidates=#spells<=7 and total or plan.totalCandidates
    job.searchPlan=copy(plan)
    local function discard(order,reasons,metrics)
        job.discardCount=job.discardCount+1
        if #job.discards<(options.maxDiscards or 200) then job.discards[#job.discards+1]={order=copy(order),reasons=reasons,metrics=metrics} end
    end
    -- Damage remains the main objective. A *soft* penalty prices the time
    -- above the expected shared-exhaust window; it never rejects short lists.
    -- Both burst (10s) and DPS (60s) use the relevant horizon for their gaps.
    local function score(r)
        local burst=mode=='Burst10'
        local damage=(burst and r.damage10 or r.damage60) or 0
        local horizon=burst and 10000 or 60000
        local longest=(burst and r.burst10MaxCastGapMs or r.maxCastGapMs) or horizon
        local excessive=(burst and r.burst10LongCastGapMs or r.longCastGapMs) or 0
        local budget=options.continuityGapMs or 700
        local penalty=(damage/horizon)*(0.55*excessive+1.80*math.max(0,longest-budget))
        -- Front-loaded burst damage is a mild preference, not a hard constraint.
        local openingBonus=burst and 0.04*(r.first3sDamage or 0) or 0
        -- Cada jutsu a mais custa um pouco: so entra se acrescentar de verdade (evita jutsu "enfeite" no fim do combo).
        local complexity=damage*0.0015*#(r.order or {})
        return damage-penalty+openingBonus-complexity
    end
    local function better(a,b)
        local ax,bx=score(a),score(b)
        if math.abs(ax-bx)>0.000001 then return ax>bx end
        local gapKey=mode=='Burst10' and 'burst10MaxCastGapMs' or 'maxCastGapMs'
        if a[gapKey]~=b[gapKey] then return a[gapKey]<b[gapKey] end
        local fields=mode=='Burst10' and {'damage10','first3sDamage','damage60'} or {'damage60','postOpeningDps','damage10'}
        for _,k in ipairs(fields) do if a[k]~=b[k] then return (a[k] or -huge)>(b[k] or -huge) end end
        if #a.order~=#b.order then return #a.order<#b.order end
        local ka,kb={},{}
        for i,id in ipairs(a.order) do ka[i]=tostring(map[id] and map[id].spellCast or id) end
        for i,id in ipairs(b.order) do kb[i]=tostring(map[id] and map[id].spellCast or id) end
        local sa,sb=table.concat(ka,'|'),table.concat(kb,'|')
        if sa~=sb then return sa<sb end
        return a.candidateIndex<b.candidateIndex
    end
    -- Jutsus OBRIGATORIOS (options.requiredIds, marcados pelo usuario): toda ordem candidata precisa te-los.
    local required,requiredCount={},0
    for _,id in ipairs(options.requiredIds or {}) do
        if map[id] and not required[id] then required[id]=true;requiredCount=requiredCount+1 end
    end
    local function evaluate(order,r)
        job.evaluated=job.evaluated+1
        if not r.ok then discard(order,r.errors);return end
        if requiredCount>0 then
            local have={};for _,id in ipairs(order) do have[id]=true end
            for id in pairs(required) do if not have[id] then discard(order,{{code='required_missing',spell=id}},nil);return end end
        end
        r.candidateIndex=job.evaluated
        r.order=copy(order)
        -- Jutsu que nunca sai nos primeiros 15 s (o cooldown dos de cima volta antes) so atrapalha: descarta e testa a lista sem ele.
        do
            local used,unused={},{}
            for _,c in ipairs(r.casts or {}) do if c.atMs<15000 then used[c.id]=true end end
            for _,id in ipairs(order) do if not used[id] and not required[id] then unused[#unused+1]=id end end
            if #unused>0 and #unused<#order then
                local pruned={};for _,id in ipairs(order) do if used[id] or required[id] then pruned[#pruned+1]=id end end
                job.prunedCount=(job.prunedCount or 0)+1
                if job.queuePruned then job.queuePruned(pruned) end
                discard(order,{{code='unused_spells',spells=unused}},nil)
                return
            end
        end
        r.continuityCertified=options.maxCastGapMs~=nil and r.maxCastGapMs<=options.maxCastGapMs
        r.certification=r.continuityCertified and 'model_cast_continuity' or 'not_certified'
        if not r.continuityCertified then r.certificationReason='maxCastGapMs_required_or_exceeded' end
        local reasons={}
        for _,rule in ipairs({{'maxIdleMs','idleMs','max'},{'maxAvoidableIdleMs','avoidableIdleMs','max'},{'maxNoActionAvailableMs','noActionAvailableMs','max'},{'maxGapMs','maxDamageGapMs','max'},{'maxCastGapMs','maxCastGapMs','max'},{'maxDamageGapMs','maxDamageGapMs','max'},{'minDamage60','damage60','min'},{'minPostOpeningDps','postOpeningDps','min'}}) do
            local threshold=options[rule[1]]; local actual=r[rule[2]]
            if threshold and (actual==nil or (rule[3]=='max' and actual>threshold) or (rule[3]=='min' and actual<threshold)) then
                reasons[#reasons+1]={code=rule[1],actual=actual,limit=threshold}
            end
        end
        -- Retain metrics, not potentially huge per-candidate event logs.
        r.casts=nil;r.timeline=nil
        r.continuityScore=score(r)
        -- Best possible coverage observed in the explored search, regardless of
        -- whether that order wins the damage/continuity trade-off.
        local gapKey=mode=='Burst10' and 'burst10MaxCastGapMs' or 'maxCastGapMs'
        local function improved(old)
            return not old or r[gapKey]<old.maxCastGapMs or
                (r[gapKey]==old.maxCastGapMs and r.continuityScore>old.continuityScore)
        end
        if improved(job.bestCoverage) then job.bestCoverage={order=copy(order),maxCastGapMs=r[gapKey],continuityScore=r.continuityScore} end
        if #order==#spells and improved(job.bestFullCoverage) then job.bestFullCoverage={order=copy(order),maxCastGapMs=r[gapKey],continuityScore=r.continuityScore} end
        if #reasons>0 then discard(order,reasons,r); return r end
        -- insercao ordenada (busca binaria): o top agora guarda centenas de ordens sem custo de reordenar tudo
        do
            local lo,hi=1,#job.top+1
            while lo<hi do local mid=math.floor((lo+hi)/2);if better(r,job.top[mid]) then hi=mid else lo=mid+1 end end
            table.insert(job.top,lo,r)
        end
        if #job.top>(options.topK or 10) then
            local dropped=table.remove(job.top)
            discard(dropped.order,{{code='outside_top_k',rankCutoff=options.topK or 10}},dropped)
        end
        return r
    end
    -- Candidate generator and simulation are independently resumable.
    local active,activeOrder,activeKind,best
    local visited={}
    local all={};for _,s in ipairs(spells) do all[#all+1]=s.id end
    local small=#spells<=7
    job.searchMethod=small and 'exhaustive_permutations' or 'incremental_neighborhood_heuristic'
    job.scheduler='explicit_continuations'
    if not small then job.truncated=true;job.searchComplete=false end
    local extra={}
    job.queuePruned=function(v) extra[#extra+1]=v end
    local size,depth,indices,used,order=maxSize,1,{},{},{}
    local restarts,lcg,climbBest=0,12345,nil
    local stage,offset,base,previous,ri,ai,pos,si,sj='seed',1,nil,nil,1,1,1,1,2
    local function generate()
        if small then
            if size<1 then return nil,nil,true end
            local old=indices[depth]
            if old then used[old]=nil end
            local idx=(old or 0)+1
            while idx<=#spells and used[idx] do idx=idx+1 end
            if idx>#spells then
                indices[depth]=nil;order[depth]=nil;depth=depth-1
                if depth==0 then size=size-1;depth=1;indices={};used={};order={} end
                return
            end
            indices[depth]=idx;used[idx]=true;order[depth]=all[idx]
            if depth==size then return copy(order),'enumeration' end
            depth=depth+1;return
        end
        if #extra>0 then return table.remove(extra,1),'pruned' end
        if stage=='seed' then
            stage='rotation';local v={};for i=1,maxSize do v[i]=all[i] end;return v,'full_seed'
        elseif stage=='rotation' then
            if offset<#all then
                local v={};for i=1,maxSize do v[i]=all[(i+offset-1)%#all+1] end
                offset=offset+1;return v,'rotation'
            end
            stage='reverse';return
        elseif stage=='reverse' then
            stage='start';local v={};for i=maxSize,1,-1 do v[#v+1]=all[i] end;return v,'reverse'
        elseif stage=='restart' then
            -- Subida terminou: recomeca de um ponto variado (sequencia fixa, sempre a mesma) ate esgotar o limite de candidatos.
            restarts=restarts+1
            job.restarts=restarts
            if restarts>60000 then job.stopReason='restart_cap';return nil,nil,true end
            local function rnd(n) lcg=(lcg*16807)%2147483647;return lcg%n+1 end
            local v={};for i=1,#all do v[i]=all[i] end
            for i=#v,2,-1 do local j=rnd(i);v[i],v[j]=v[j],v[i] end
            local keep=math.min(maxSize,math.max(math.min(3,#all),rnd(maxSize)))
            while #v>keep do table.remove(v) end
            climbBest=nil;stage='start'
            return v,'restart'
        elseif stage=='start' then
            local from=climbBest or best
            if not from then job.stopReason='no_start';return nil,nil,true end
            base=copy(from.order);previous=from.candidateIndex
            ri=1;ai=1;pos=1;si=1;sj=2;stage='remove';return
        elseif stage=='remove' then
            if ri<=#base then local v=copy(base);table.remove(v,ri);ri=ri+1;return v,'removal' end
            stage='insert';return
        elseif stage=='insert' then
            if ai>#all or #base>=maxSize then stage='swap';return end
            local present=false;for _,id in ipairs(base) do if id==all[ai] then present=true end end
            if present then ai=ai+1;pos=1;return end
            local v=copy(base);table.insert(v,pos,all[ai]);pos=pos+1
            if pos>#base+1 then ai=ai+1;pos=1 end
            return v,'insertion'
        elseif stage=='swap' then
            if si>=#base then
                if (climbBest or best).candidateIndex==previous then stage='restart';return end
                stage='start';return
            end
            local v=copy(base);v[si],v[sj]=v[sj],v[si];sj=sj+1
            if sj>#base then si=si+1;sj=si+1 end
            return v,'swap'
        end
    end
    local function advance()
        if active then
            local r
            if active.advance then r=active.advance() else r=active end
            if r then
                local scored=evaluate(activeOrder,r)
                if scored and (not best or better(scored,best)) then best=scored;job.lastImprove=job.evaluated end
                if scored and (not climbBest or better(scored,climbBest)) then climbBest=scored end
                active=nil
            end
            return
        end
        -- sem nenhuma melhora do melhor candidato nas ultimas 3000 avaliacoes: o espaco util ja foi coberto
        if not small and job.evaluated>=4000 and job.evaluated-(job.lastImprove or 0)>=3000 then job.done=true;job.truncated=false;job.searchComplete=false;job.stopReason='sem_melhora';return end
        local candidate,kind,complete=generate()
        if complete then
            job.done=true;job.searchComplete=small and not job.truncated and maxSize==#spells
            if maxSize<#spells then job.truncated=true end
            return
        end
        if not candidate or #candidate==0 then return end
        local parts={};for _,id in ipairs(candidate) do local v=tostring(id);parts[#parts+1]=type(id)..#v..':'..v end
        local key=table.concat(parts,'|')
        if visited[key] then job.visitedHits=(job.visitedHits or 0)+1;return end
        if job.evaluated>=limit then job.done=true;job.truncated=true;job.searchComplete=false;job.stopReason='candidate_limit';return end
        visited[key]=true
        job.searchOperations=job.searchOperations or {}
        job.searchOperations[kind]=(job.searchOperations[kind] or 0)+1
        activeOrder=candidate;activeKind=kind
        active=simulate(spells,candidate,mode=='Burst10' and 15000 or 60000,options,true)
    end
    function job:step(budget)
        if self.done then return self end
        budget=budget or 200
        if not integer(budget) then self.errors={fail('invalid_step_budget')};self.done=true;self.truncated=true;return self end
        for _=1,budget do
            local ok,err=pcall(advance)
            self.workUnits=(self.workUnits or 0)+1
            if not ok then self.errors={fail('internal_error',tostring(err))};self.done=true;self.truncated=true end
            if self.done then break end
        end
        return self
    end
    function job:cancel() self.cancelled=true;self.done=true;self.truncated=true end
    return job
end
ComboLabCore=C
return C
