-- Pure opt-in runner. No timers, hooks, profile edits or auto-arm on load.
local M={VERSION='1.3.0'}
local MIN_DAMAGE=100
local DAMAGE_POLICY='individual-hit-min-100-v1'
local function num(v) return type(v)=='number' and v==v and v>=0 and v<math.huge end
local function str(v) return type(v)=='string' and #v>0 and #v<=4096 end
local function norm(s) return s:lower():gsub('^%s+',''):gsub('%s+$',''):gsub('%s+',' ') end
local function clone(v,seen,depth)
    if type(v)~='table' then return v end
    seen=seen or {};depth=depth or 0
    if seen[v] or depth>20 then return nil end
    seen[v]=true;local r={}
    for k,x in pairs(v) do local y=clone(x,seen,depth+1);if y==nil and x~=nil then seen[v]=nil;return nil end;r[k]=y end
    seen[v]=nil;return r
end
local function array(t,max)
    if type(t)~='table' or #t==0 or #t>max then return false end
    local n=0;for k in pairs(t) do if not num(k) or k%1~=0 or k<1 or k>#t then return false end;n=n+1 end
    return n==#t
end
local guards={'contextUnchanged','targetAlive','targetVisible','sameFloor','lineOfSight','hpSafe','resourcesSafe','manualClear','fugaClear','exclusiveControl'}
function M.new(a,spells,candidates,o)
    o=o or {}
    if type(a)~='table' or type(o)~='table' then return nil,'invalid_options' end
    for _,k in ipairs({'clock','target','safety','equipment','cast','restore','persist'}) do if type(a[k])~='function' then return nil,'missing_'..k end end
    local MIN_DAMAGE=o.strictDamageAbove100==true and 101 or 100
    local DAMAGE_POLICY=o.strictDamageAbove100==true and 'individual-hit-above-100-v1' or DAMAGE_POLICY
    local aliasFilter=o.aliasPolicy=='catalog_only_v1'
    local core=a.core
    if type(core)~='table' or type(core.validate)~='function' or type(core.nextSpell)~='function' or type(core.confirm)~='function' or type(core.newState)~='function' then return nil,'missing_core' end
    if not array(spells,256) then return nil,'invalid_spells' end
    spells=clone(spells);if not spells then return nil,'cyclic_data' end
    local ok,map=pcall(core.validate,spells);if not ok or not map then return nil,'invalid_model' end
    local cfg={periodMs=100,confirmationMs=100,retryIntervalMs=50,maxCasts=10000,maxEvents=10000,topN=3,warmupMs=0,repetitions=1}
    for k,v in pairs(cfg) do if o[k]~=nil then v=o[k] end;if not num(v) or v%1~=0 or (v==0 and k~='warmupMs') then return nil,'invalid_'..k end;cfg[k]=v end
    if cfg.repetitions>5 or cfg.maxCasts>100000 or cfg.maxEvents>10000 or cfg.topN>100 or cfg.periodMs>60000 or cfg.confirmationMs>60000 or cfg.retryIntervalMs>1000 or cfg.warmupMs>86400000 then return nil,'invalid_limits' end
    cfg.mode=o.mode or 'Burst10';cfg.cyclic=o.cyclic==true
    if cfg.mode~='Burst10' and cfg.mode~='DPS60' then return nil,'invalid_mode' end
    cfg.durationMs=cfg.mode=='Burst10' and 10000 or 60000
    if cfg.cyclic then
        if not num(o.durationMs) or o.durationMs<1 or o.durationMs>86400000 or o.durationMs%1~=0 or o.maxCasts==nil then return nil,'cyclic_requires_bounds' end
        cfg.durationMs=o.durationMs
    end
    if not array(candidates,100) then return nil,'invalid_candidates' end
    local orders={}
    for i=1,math.min(cfg.topN,#candidates) do
        if type(candidates[i])~='table' then return nil,'invalid_candidate' end
        local order=candidates[i].order
        if not array(order,256) then return nil,'invalid_order' end
        local seen={};for _,id in ipairs(order) do if not map[id] or seen[id] then return nil,'invalid_order' end;seen[id]=true end
        orders[#orders+1]=clone(order)
    end
    if cfg.cyclic and #orders~=1 then return nil,'cyclic_requires_one_order' end
    local aliases,resetMs={},cfg.confirmationMs
    for _,s in ipairs(spells) do
        -- A cooldown can expire while a multi-hit tail still damages the target.
        -- Repetitions need enough warmup to avoid hits from the previous run.
        resetMs=math.max(resetMs,s.cooldownMs,s.lockMs,s.damageDelayMs,s.groupCooldownMs or 0,s.effectObservationMs or 0)
        for _,v in pairs(s.pairLocks or {}) do resetMs=math.max(resetMs,v) end
        local list={s.spellCast,s.orangeSpell}
        if s.aliases~=nil then if not array(s.aliases,64) then return nil,'invalid_aliases' end;for _,v in ipairs(s.aliases) do list[#list+1]=v end end
        for _,v in ipairs(list) do if not str(v) or norm(v)=='' then return nil,'invalid_alias' end;local k=norm(v);if aliases[k]~=nil and aliases[k]~=s.id then return nil,'ambiguous_alias' end;aliases[k]=s.id end
    end
    resetMs=math.max(resetMs,cfg.warmupMs)
    if resetMs>86400000 then return nil,'reset_limit' end
    local r={};local state=core.newState();local started,last,target,scope,run,nextAt,warmUntil,lastSend
    local busy=false;local finished=false
    local out={schema='combo-lab-rotation-trials-v1',state='idle',armed=false,validated=false,evidenceValidated=false,controlledResultApproved=false,
        experimental=true,aliasPolicy=o.aliasPolicy,ignoredOwnAliases=0,diagnostics={},damagePolicy=DAMAGE_POLICY,minDamage=MIN_DAMAGE,ignoredSmallHits=0,ignoredSmallDamage=0,resetMs=resetMs,config=clone(cfg),spells=clone(spells),orders=clone(orders),runs={},casts={},castRequests=0,raw=nil,
        assumptions={o.strictDamageAbove100==true and 'hits_at_or_below_100_excluded' or 'legitimate_hits_below_100_excluded','ignored_external_spells_may_still_deal_damage','configured_cooldowns_not_measured','own_alias_window_not_network_identity','reset_guard_host_attested','damage_candidate_not_causal','no_legacy_baseline','no_continuous_time_idle_inference'}}
    local function summarize(n,complete)
        if not run or run.endedAtMs then return end
        local duration=math.max(0,math.min(n-run.startedAtMs,cfg.durationMs))
        run.endedAtMs=run.startedAtMs+duration;run.observedMs=duration;run.complete=complete==true;run.status=run.complete and 'complete' or 'incomplete'
        local prev,gap=0,0
        for _,c in ipairs(run.casts) do local t=c.sentAtMs-run.startedAtMs;gap=math.max(gap,t-prev);prev=t end
        run.maxCastGapMs=math.max(gap,duration-prev);run.idleMs=duration
        prev=0;gap=0
        for _,d in ipairs(run.damageCandidates) do local t=d.atMs-run.startedAtMs;if d.amount>0 then gap=math.max(gap,t-prev);prev=t end end
        run.maxDamageGapMs=math.max(gap,duration-prev)
        run.observedCandidateDamage=run.candidateDamage
        run.damageEvidence='candidate_only_not_causal'
        if run.complete then
            run.observedCandidateDps=run.candidateDamage/(duration/1000)
            if cfg.durationMs==10000 then run.observedCandidateDamage10=run.candidateDamage end
            if cfg.durationMs==60000 then run.observedCandidateDamage60=run.candidateDamage end
        end
    end
    -- Horizon is an observation boundary, not a confirmation timeout. A command
    -- dispatched close to the boundary may be impossible to confirm in time.
    -- Keep the 60s sample; exclude that command from confirmed casts.
    local finish
    local function closeHorizon(n)
        if not run or run.endedAtMs then return end
        if state.pending then
            local p=state.pending
            p.outcome='unconfirmed_at_horizon'
            p.reason='observation_window_closed_before_confirmation'
            p.horizonAtMs=run.startedAtMs+cfg.durationMs
            run.unconfirmedAtHorizon=(run.unconfirmedAtHorizon or 0)+1
            state.pending=nil
        end
        summarize(run.startedAtMs+cfg.durationMs,true)
        if #out.runs==#orders*cfg.repetitions then return finish('completed',true) end
        out.state='warmup';warmUntil=n+resetMs;run=nil
    end
    finish=function(why,complete)
        if finished then return nil,out.reason end
        finished=true;out.armed=false;out.state=complete and 'complete' or 'stopped';out.reason=why
        if state.pending then state.pending.outcome='unconfirmed';state.pending=nil end
        summarize(last or started or 0,complete);out.endedAtMs=last
        -- Disarm first; restore and persistence may synchronously call back into runner.
        if started then
            local good,value=pcall(a.restore,why);out.restore={ok=good and value==true}
            if not out.restore.ok then out.restore.reason='restore_unverified' end
            out.comparison={kind='experimental_observations_only',eligibleRuns={},rankedRuns={},comparable=false}
            for i,v in ipairs(out.runs) do if v.complete and v.comparisonKey==scope.comparisonKey then out.comparison.eligibleRuns[#out.comparison.eligibleRuns+1]=i;out.comparison.rankedRuns[#out.comparison.rankedRuns+1]=i end end
            table.sort(out.comparison.rankedRuns,function(i,j) local x,y=out.runs[i],out.runs[j];if x.candidateDamage~=y.candidateDamage then return x.candidateDamage>y.candidateDamage end;return i<j end)
            out.comparison.groups={};out.comparison.rankedCandidates={}
            for ci=1,#orders do
                local group={candidateIndex=ci,requiredRepetitions=cfg.repetitions,validRepetitions=0,runIndices={},sum=0,damagePolicy=DAMAGE_POLICY,causal=false}
                for i,v in ipairs(out.runs) do if v.candidateIndex==ci and v.complete and v.comparisonKey==scope.comparisonKey then
                    group.validRepetitions=group.validRepetitions+1;group.runIndices[#group.runIndices+1]=i
                    group.sum=group.sum+v.candidateDamage;group.min=math.min(group.min or v.candidateDamage,v.candidateDamage);group.max=math.max(group.max or v.candidateDamage,v.candidateDamage)
                end end
                group.complete=group.validRepetitions==cfg.repetitions
                if group.complete then group.mean=group.sum/group.validRepetitions;out.comparison.rankedCandidates[#out.comparison.rankedCandidates+1]=ci end
                out.comparison.groups[ci]=group
            end
            table.sort(out.comparison.rankedCandidates,function(i,j) local x,y=out.comparison.groups[i],out.comparison.groups[j];if x.mean~=y.mean then return x.mean>y.mean end;return i<j end)
            out.comparison.comparable=#out.comparison.rankedCandidates>=2
            local saved,receipt=pcall(a.persist,clone(out));out.persistence={ok=saved and receipt~=nil and receipt~=false}
            if out.persistence.ok then out.persistence.receipt=clone(receipt) else out.persistence.reason='persist_failed' end
        end
        return nil,why
    end
    local function clock()
        local good,n=pcall(a.clock)
        if not good or not num(n) or n%1~=0 or (last and n<last) then finish('clock');return nil end
        last=n;return n
    end
    local function guard()
        local good,t=pcall(a.target)
        if not good or (not str(t) and not num(t)) or (target~=nil and t~=target) then return finish('target_lost') end
        target=t
        local safe,g=pcall(a.safety,target,clone(scope))
        if not safe or type(g)~='table' then return finish('safety') end
        for _,k in ipairs(guards) do if g[k]~=true then return finish(k) end end
        if not num(g.targetDistance) or g.comparisonKey~=scope.comparisonKey then return finish('context_changed') end
        local eq,e=pcall(a.equipment,target)
        if not eq or type(e)~='table' or e.ready~=true or e.contextKey~=scope.equipmentKey then return finish('equipment_changed') end
        return g
    end
    local function check(received)
        if not out.armed then return nil end
        local n=clock();if not n then return nil end
        local g=guard();if not g or not out.armed then return nil end
        -- Ticks act after potentially slow getters; events retain their arrival time.
        local checkedAt=clock();if not checkedAt or not out.armed then return nil end
        return received and n or checkedAt,g
    end
    local function begin(n)
        state=core.newState();nextAt=n
        local candidateIndex=math.floor(#out.runs/cfg.repetitions)+1
        local repetition=#out.runs%cfg.repetitions+1
        run={index=#out.runs+1,candidateIndex=candidateIndex,repetition=repetition,order=clone(orders[candidateIndex]),ignoredSmallHits=0,ignoredSmallDamage=0,startedAtMs=n,casts={},damageCandidates={},candidateDamage=0,status='running',complete=false,comparisonKey=scope.comparisonKey,notReadyTicks=0,pendingTicks=0}
        out.runs[#out.runs+1]=run;out.state='running'
    end
    function r:start(explicit,s)
        if out.state~='idle' then return nil,'single_use' end
        if explicit~=true or type(s)~='table' or s.experimentalConsent~=true or (cfg.cyclic and s.cyclicConsent~=true) then return nil,'explicit_consent_required' end
        for _,k in ipairs({'character','world','config','comparisonKey','equipmentKey','targetText'}) do if not str(s[k]) then return nil,'invalid_scope_'..k end end
        scope={};for _,k in ipairs({'character','world','config','comparisonKey','equipmentKey','targetText'}) do scope[k]=s[k] end
        local n=clock();if not n then return nil,'clock' end
        started=n;out.armed=true;out.experimentalConsent=true;out.scope=clone(scope);out.startedAtMs=n
        out.raw={schema='combo-lab-raw-v2',scope=clone(scope),startedClockMs=n,events={}}
        if not guard() or not out.armed then return nil,out.reason end
        out.targetId=target;out.state='warmup';warmUntil=n+resetMs;return true
    end
    function r:stop(why) if out.state=='idle' then return nil,'not_started' end;return finish(why or 'user_stop') end
    function r:tick()
        if busy then return nil,'reentrant_tick' end
        busy=true
        local function step()
            local n,g=check();if not n then return nil,out.reason or 'not_running' end
            if run and not run.endedAtMs and n>=run.startedAtMs+cfg.durationMs then
                closeHorizon(n)
                if not out.armed then return nil,out.reason end
            end
            if out.state=='warmup' then
                if n<warmUntil then return nil,'warmup' end
                if g.resetReady~=true then
                    if n>=warmUntil+120000 then return finish('reset_timeout') end
                    return nil,'waiting_reset'
                end
                begin(n)
            end
            if state.pending then
                local p=state.pending
                if n>=p.deadlineMs then return finish('confirmation_timeout_after_retries') end
                run.pendingTicks=run.pendingTicks+1
                if n>=p.nextRetryAt and n>p.lastSentAt then
                    if out.castRequests>=cfg.maxCasts then return finish('cast_budget') end
                    p.lastSentAt=n;p.nextRetryAt=n+cfg.retryIntervalMs;p.requests=p.requests+1;out.castRequests=out.castRequests+1
                    local sent,v=pcall(a.cast,map[p.id].spellCast,target,p.sequence)
                    if not sent or v~=true then return finish('retry_cast_failed') end
                end
                return nil,'awaiting_confirmation_or_exhaust'
            end
            if n<nextAt or (lastSend and n<=lastSend) then return nil,'period' end
            if out.castRequests>=cfg.maxCasts then return finish('cast_budget') end
            local id,_,index=core.nextSpell(map,run.order,state,n,{targetDistance=g.targetDistance,eligible=g.eligible})
            if not id then run.notReadyTicks=run.notReadyTicks+1;return nil,'not_ready' end
            local c={sequence=#out.casts+1,id=id,index=index,run=run.index,candidateIndex=run.candidateIndex,repetition=run.repetition,sentAtMs=n,deadlineMs=n+cfg.confirmationMs,outcome='pending',requests=1,lastSentAt=n,nextRetryAt=n+cfg.retryIntervalMs}
            state.pending=c;out.casts[#out.casts+1]=c;run.casts[#run.casts+1]=c;out.castRequests=out.castRequests+1;nextAt=n+cfg.periodMs;lastSend=n
            local sent,v=pcall(a.cast,map[id].spellCast,target,c.sequence)
            c.dispatchAccepted=sent and v==true
            if not sent or v~=true then return finish('cast_failed') end
            if not out.armed then return nil,out.reason end
            return clone(c)
        end
        local good,v,why=pcall(step);busy=false
        if not good then return finish('tick_error') end
        return v,why
    end
    function r:event(e)
        local n=check(true);if not n then return nil,out.reason or 'not_running' end
        if type(e)~='table' or not str(e.text) or (e.kind~='talk' and e.kind~='text') or (e.mode~=44 and e.mode~='44' and e.mode~=28 and e.mode~='28') or (e.author~=nil and type(e.author)~='string') then return false,'ignored' end
        if #out.raw.events>=cfg.maxEvents then return finish('event_budget') end
        local raw={kind=e.kind,mode=e.mode,text=e.text,author=e.author,elapsedMs=n-started,phase=out.state,run=run and run.index,candidateIndex=run and run.candidateIndex,repetition=run and run.repetition}
        out.raw.events[#out.raw.events+1]=raw
        -- Filter before horizon/deadline transitions: unrelated speech is RAW only.
        if aliasFilter and e.kind=='talk' and tostring(e.mode)=='44' then
            if e.author~=scope.character then return false,'foreign_alias' end
            local id=aliases[norm(e.text)]
            if not id then
                raw.ignoredReason='own_alias_outside_catalog';out.ignoredOwnAliases=out.ignoredOwnAliases+1
                out.diagnostics[#out.diagnostics+1]={reason=raw.ignoredReason,text=e.text,elapsedMs=raw.elapsedMs,eventIndex=#out.raw.events}
                return false,raw.ignoredReason
            end
            if state.pending and id~=state.pending.id then
                -- Own speech for another catalog jutsu is not a confirmation for the pending cast.
                -- Preserve as diagnostic: parallel macros may affect exhaust or damage results.
                raw.ignoredReason='ignored_other_catalog_spell'
                out.ignoredOwnAliases=out.ignoredOwnAliases+1
                if #out.diagnostics<128 then
                    out.diagnostics[#out.diagnostics+1]={reason=raw.ignoredReason,spellId=id,expectedId=state.pending.id,text=e.text,elapsedMs=raw.elapsedMs,eventIndex=#out.raw.events}
                end
                return false,raw.ignoredReason
            end
            if not state.pending then
                out.diagnostics[#out.diagnostics+1]={reason='duplicate_or_unsolicited_catalog_alias',spellId=id,elapsedMs=raw.elapsedMs}
                return false,'duplicate_or_unsolicited_catalog_alias'
            end
        end
        if run and not run.endedAtMs and n>=run.startedAtMs+cfg.durationMs then
            closeHorizon(n)
            return false,'outside_run_window'
        end
        local p=state.pending
        if p and n>=p.deadlineMs then raw.late=true;return finish('confirmation_timeout') end
        if run and not run.endedAtMs and e.kind=='text' and (e.mode==28 or e.mode=='28') and (e.author==nil or e.author=='') then
            local name,digits,plural=e.text:match('^(.+) loses (%d+) hitpoint(s?) due to your attack%.$')
            local amount=digits and tonumber(digits)
            if name==scope.targetText and num(amount) and amount<=1000000000000 and ((amount==1 and plural=='') or (amount~=1 and plural=='s')) then
                if amount<MIN_DAMAGE then
                    run.ignoredSmallHits=run.ignoredSmallHits+1;run.ignoredSmallDamage=run.ignoredSmallDamage+amount
                    out.ignoredSmallHits=out.ignoredSmallHits+1;out.ignoredSmallDamage=out.ignoredSmallDamage+amount
                else
                    run.damageCandidates[#run.damageCandidates+1]={atMs=n,amount=amount,rawIndex=#out.raw.events,causal=false};run.candidateDamage=run.candidateDamage+amount
                end
            end
        end
        if not p or e.kind~='talk' or (e.mode~=44 and e.mode~='44') or e.author~=scope.character or aliases[norm(e.text)]~=p.id then return false,'raw_only' end
        local good=pcall(core.confirm,map,run.order,state,p.id,n,p.index)
        if not good then return finish('core_confirm_error') end
        p.outcome='confirmed';p.confirmedAtMs=n;p.rawIndex=#out.raw.events;p.correlation='own_alias_in_pending_window';p.uncertain=true
        return true
    end
    function r:status() return {state=out.state,armed=out.armed,reason=out.reason,run=run and run.index,candidateIndex=run and run.candidateIndex,repetition=run and run.repetition,casts=#out.casts,requests=out.castRequests,events=out.raw and #out.raw.events or 0,pending=clone(state.pending),warmUntilMs=warmUntil,restore=clone(out.restore),persistence=clone(out.persistence)} end
    function r:result() if out.armed then return nil,'still_running' end;if not started then return nil,'not_started' end;return clone(out) end
    return r
end
ComboLabRotationTrials=M
return M
