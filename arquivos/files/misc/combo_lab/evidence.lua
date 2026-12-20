-- Pure Lua 5.1+: observations only, never optimizer input or game IO.
local E = { VERSION = '1.1.0' }
local MIN_DAMAGE=100
local DAMAGE_POLICY='individual-hit-min-100-v1'
local function finite(x,max) return type(x)=='number' and x==x and x>=0 and x<=max end
local function str(x) return type(x)=='string' and #x>0 and #x<=4096 and not x:find('[%c]') end
local function mode(e,n) return e.mode==n or e.mode==tostring(n) end
local function norm(s) return s:lower():gsub('^%s+',''):gsub('%s+$',''):gsub('%s+',' ') end
local function array(t,limit)
    if type(t)~='table' or (type(getmetatable)=='function' and getmetatable(t)) then return nil end
    local n=0
    for k in pairs(t) do
        n=n+1
        if n>limit or type(k)~='number' or k<1 or k%1~=0 or k>limit then return nil end
    end
    for i=1,n do if t[i]==nil then return nil end end
    return n
end
function E.parseDamage(event)
    if type(event)~='table' or (type(getmetatable)=='function' and getmetatable(event)) or event.kind~='text' or not mode(event,28) or not str(event.text) then return nil end
    -- mode28 is a system message, not a spoken claim by another author.
    if event.author~=nil and event.author~='' then return nil end
    local target,digits,plural=event.text:match('^(.+) loses (%d+) hitpoint(s?) due to your attack%.$')
    if not target or target:match('^%s') or target:match('%s$') then return nil end
    local amount=tonumber(digits)
    if not finite(amount,1000000000000) or (amount==1 and plural~='') or (amount~=1 and plural~='s') then return nil end
    return {target=target,amount=amount,author='local player',attribution='outgoing_only'}
end
local function stats(values)
    local r={count=#values,sum=0}
    for _,v in ipairs(values) do r.sum=r.sum+v;r.min=math.min(r.min or v,v);r.max=math.max(r.max or v,v) end
    if #values>0 then r.mean=r.sum/#values end
    return r
end
function E.analyze(raw,candidates,options)
    local out={schema='combo-lab-evidence-v1',validated=false,canOptimize=false,ok=false,
        damagePolicy=DAMAGE_POLICY,minDamage=MIN_DAMAGE,ignoredSmallHits={},ignoredSmallDamage=0,
        counts={events=0,damage=0,ignoredSmallHits=0,ignoredSmallDamage=0,candidateHits=0,candidateGroups=0,unmatchedDamage=0,ownConfirmations=0,unknownOwnSpells=0,invalidEvents=0,duplicateEvents=0},
        candidateDamage=stats({}),associations={},unmatchedDamage={},unknownOwnSpells={},warnings={},spells={},intervals={}}
    local warned={}
    local function warn(code) if not warned[code] then warned[code]=true;out.warnings[#out.warnings+1]=code end end
    warn('legitimate_hits_below_100_excluded');warn('candidate_only_not_causal');warn('observed_intervals_are_not_cooldowns')
    if options==nil then options={} end
    if type(options)~='table' or (type(getmetatable)=='function' and getmetatable(options)) then warn('invalid_options');return out end
    local limit=options.maxEvents or 10000
    if not finite(limit,10000) or limit<1 or limit%1~=0 then warn('invalid_limit');return out end
    if type(raw)~='table' or (type(getmetatable)=='function' and getmetatable(raw)) or raw.schema~='combo-lab-raw-v2' then warn('invalid_schema');return out end
    local n=array(raw.events,limit)
    if not n then warn('invalid_or_oversized_events');return out end
    if type(raw.scope)~='table' or (type(getmetatable)=='function' and getmetatable(raw.scope)) or not str(raw.scope.character) then warn('missing_local_character');return out end
    if raw.startedClockMs~=nil and not finite(raw.startedClockMs,9007199254740991) then warn('invalid_clock');return out end
    if raw.durationSeconds~=nil and (not finite(raw.durationSeconds,86400) or raw.durationSeconds==0) then warn('invalid_duration');return out end
    if options.targetText~=nil and not str(options.targetText) then warn('invalid_target');return out end
    local nc=array(candidates,256)
    if not nc then warn('invalid_candidates');return out end
    local aliases,ids={},{}
    for i=1,nc do
        local c=candidates[i]
        if type(c)~='table' or (type(getmetatable)=='function' and getmetatable(c)) or not str(c.id) or ids[c.id] then warn('invalid_candidate');return out end
        ids[c.id]=true
        local list={}
        for _,key in ipairs({'name','spellCast','orangeSpell'}) do
            if c[key]~=nil then if not str(c[key]) then warn('invalid_alias');return out end;list[#list+1]=c[key] end
        end
        if c.aliases~=nil then
            local na=array(c.aliases,64);if not na then warn('invalid_aliases');return out end
            for j=1,na do if not str(c.aliases[j]) then warn('invalid_alias');return out end;list[#list+1]=c.aliases[j] end
        end
        if #list==0 then warn('missing_alias');return out end
        for _,s in ipairs(list) do local a=norm(s);if a=='' then warn('invalid_alias');return out end
            if aliases[a] and aliases[a]~=c.id then aliases[a]=false;warn('alias_collision')
            elseif aliases[a]==nil then aliases[a]=c.id elseif aliases[a]==false then warn('alias_collision') end
        end
        out.spells[c.id]={candidateDamage=stats({}),associations={},intervals={observedMs={},statistics=stats({})}}
    end
    local groups,times={},{}
    local maxTime=raw.durationSeconds and raw.durationSeconds*1000 or 86400000
    -- Pass 1: no dependence on arrival order; retain every raw occurrence.
    for i=1,n do
        local e=raw.events[i];out.counts.events=out.counts.events+1
        if type(e)~='table' or (type(getmetatable)=='function' and getmetatable(e)) or not finite(e.elapsedMs,maxTime) or e.elapsedMs%1~=0 or not str(e.text) or not str(e.kind) or (type(e.mode)~='string' and type(e.mode)~='number') or (type(e.mode)=='string' and not str(e.mode)) or (type(e.mode)=='number' and not finite(e.mode,255)) or (e.author~=nil and e.author~='' and not str(e.author)) then
            out.counts.invalidEvents=out.counts.invalidEvents+1;warn('invalid_event_or_clock')
        else
            local t=e.elapsedMs
            if not groups[t] then groups[t]={damage={},own={},seen={},duplicate=false};times[#times+1]=t end
            local g=groups[t]
            -- Length-prefixed fingerprint: duplicate-looking multihits are not discarded.
            local parts={e.kind,tostring(e.mode),e.author or '',e.text};local key=''
            for _,p in ipairs(parts) do if type(p)~='string' then p='?' end;key=key..#p..':'..p end
            if g.seen[key] then g.duplicate=true;out.counts.duplicateEvents=out.counts.duplicateEvents+1;warn('duplicate_raw_event_possible_multihit') end
            g.seen[key]=true
            local d=E.parseDamage(e)
            if d then
                d.elapsedMs=t;d.eventIndex=i;out.counts.damage=out.counts.damage+1
                if d.amount<MIN_DAMAGE then
                    d.reason='below_min_damage';out.ignoredSmallHits[#out.ignoredSmallHits+1]=d
                    out.ignoredSmallDamage=out.ignoredSmallDamage+d.amount
                    out.counts.ignoredSmallHits=out.counts.ignoredSmallHits+1;out.counts.ignoredSmallDamage=out.ignoredSmallDamage
                else g.damage[#g.damage+1]=d end
            end
            if e.kind=='talk' and mode(e,44) and e.author==raw.scope.character then
                local id=aliases[norm(e.text)]
                g.own[#g.own+1]={id=id,text=e.text,eventIndex=i,collision=id==false}
                out.counts.ownConfirmations=out.counts.ownConfirmations+1
                if id==nil then out.unknownOwnSpells[#out.unknownOwnSpells+1]={text=e.text,elapsedMs=t,eventIndex=i};out.counts.unknownOwnSpells=out.counts.unknownOwnSpells+1;warn('unknown_own_spell') end
            end
        end
    end
    table.sort(times)
    local all,per,last={},{},{}
    -- Pass 2: exact same timestamp is candidate evidence, never causality.
    for _,t in ipairs(times) do
        local g=groups[t];local targets={};local nt=0
        for _,d in ipairs(g.damage) do if not targets[d.target] then targets[d.target]=true;nt=nt+1 end end
        local own=g.own[1];local reason
        if #g.own~=1 then reason=#g.own==0 and 'no_same_timestamp_confirmation' or 'multiple_own_confirmations'
        elseif not own.id then reason=own.collision and 'alias_collision' or 'unknown_own_spell'
        elseif nt>1 then reason='multiple_targets'
        elseif options.targetText and nt==1 and not targets[options.targetText] then reason='unexpected_target' end
        if #g.own>1 then warn('multiple_own_confirmations') end
        if nt>1 then warn('multiple_targets') end
        -- Even with no damage, unambiguous own confirmations provide observed intervals only.
        if #g.own==1 and own.id and not g.duplicate then
            local interval=out.spells[own.id].intervals
            if last[own.id] then interval.observedMs[#interval.observedMs+1]=t-last[own.id] end
            last[own.id]=t
        end
        if #g.damage>0 and not reason then
            local sum=0;for _,d in ipairs(g.damage) do sum=sum+d.amount end
            local a={spellId=own.id,elapsedMs=t,target=g.damage[1].target,damage=sum,hitCount=#g.damage,hits=g.damage,
                status='candidate',validated=false,weakEvidence=true,ambiguous=g.duplicate,multiHit=#g.damage>1,confirmationEventIndex=own.eventIndex}
            if #g.damage>1 then warn('multihit_sum_is_weak_candidate') end
            if g.duplicate then warn('ambiguous_candidate_duplicate') end
            out.associations[#out.associations+1]=a;local s=out.spells[own.id];s.associations[#s.associations+1]=a
            all[#all+1]=sum;per[own.id]=per[own.id] or {};per[own.id][#per[own.id]+1]=sum
            out.counts.candidateHits=out.counts.candidateHits+#g.damage;out.counts.candidateGroups=out.counts.candidateGroups+1
        else
            for _,d in ipairs(g.damage) do d.reason=reason;d.ambiguous=g.duplicate or #g.own>1 or nt>1 or (own and own.collision) or false;out.unmatchedDamage[#out.unmatchedDamage+1]=d end
            if reason and #g.damage>0 then warn(reason) end
        end
    end
    out.counts.unmatchedDamage=#out.unmatchedDamage
    out.candidateDamage=stats(all)
    for id,s in pairs(out.spells) do s.candidateDamage=stats(per[id] or {});s.intervals.statistics=stats(s.intervals.observedMs);out.intervals[id]=s.intervals end
    out.ok=true
    return out
end
-- Opt-in automatic attempt windows; RAW is never rewritten. Historical analysis stays timestamp-based.
function E.analyzeAttempts(raw,candidates,options)
    local out=E.analyze(raw,candidates,options)
    if not out.ok then return out end
    local attempts=options.attempts
    if not array(attempts,10000) then out.ok=false;return out end
    out.damagePolicy='individual-hit-above-100-v1';out.associationPolicy='controlled_attempt_window_candidate'
    out.minDamage=100;out.minDamageExclusive=true
    out.associations={};out.unmatchedDamage={};out.ignoredSmallHits={};out.ignoredSmallDamage=0
    out.counts.candidateHits=0;out.counts.candidateGroups=0
    local all,per,used={}, {}, {}
    for _,s in pairs(out.spells) do s.associations={};s.candidateDamage=stats({}) end
    local aliases={}
    for _,c in ipairs(candidates) do
        for _,v in ipairs({c.spellCast,c.orangeSpell}) do if v then aliases[norm(v)]=c.id end end
        for _,v in ipairs(c.aliases or {}) do aliases[norm(v)]=c.id end
    end
    local previousEnd
    for _,p in ipairs(attempts) do
        if not out.spells[p.id] or not finite(p.sentAtMs,9007199254740991) or not finite(p.closedAtMs,9007199254740991) or p.closedAtMs<p.sentAtMs or (previousEnd and p.sentAtMs<previousEnd) then out.ok=false;return out end
        previousEnd=p.closedAtMs
        if p.outcome=='valid_candidate' then
            if not finite(p.confirmedAtMs,p.closedAtMs) or p.confirmedAtMs<p.sentAtMs then out.ok=false;return out end
            local hits,sum,confirmation={},0,nil
            for i,e in ipairs(raw.events) do
                local at=(raw.startedClockMs or 0)+e.elapsedMs
                if at>=p.sentAtMs and at<p.closedAtMs then
                    if e.kind=='talk' and mode(e,44) and e.author==raw.scope.character and at==p.confirmedAtMs and aliases[norm(e.text)]==p.id then confirmation=confirmation or i end
                    local d=E.parseDamage(e)
                    if d and d.amount>100 and d.target==options.targetText then
                        if used[i] then out.ok=false;return out end
                        used[i]=true;d.elapsedMs=e.elapsedMs;d.eventIndex=i;hits[#hits+1]=d;sum=sum+d.amount
                    end
                end
            end
            if #hits==0 or not confirmation then out.ok=false;return out end
            local a={spellId=p.id,elapsedMs=p.confirmedAtMs-(raw.startedClockMs or 0),damage=sum,hitCount=#hits,hits=hits,target=options.targetText,confirmationEventIndex=confirmation,status='candidate',validated=false,weakEvidence=true,ambiguous=false,policy=out.associationPolicy,windowStartMs=p.sentAtMs,windowEndMs=p.closedAtMs,firstDamageDelayMs=hits[1].elapsedMs-(p.confirmedAtMs-(raw.startedClockMs or 0))}
            out.associations[#out.associations+1]=a;local s=out.spells[p.id];s.associations[#s.associations+1]=a
            all[#all+1]=sum;per[p.id]=per[p.id] or {};per[p.id][#per[p.id]+1]=sum
            out.counts.candidateHits=out.counts.candidateHits+#hits
        end
    end
    for i,e in ipairs(raw.events) do local d=E.parseDamage(e);if d then
        d.eventIndex=i;d.elapsedMs=e.elapsedMs
        if d.amount<=100 then out.ignoredSmallHits[#out.ignoredSmallHits+1]=d;out.ignoredSmallDamage=out.ignoredSmallDamage+d.amount
        elseif not used[i] then d.reason='outside_valid_controlled_attempt';out.unmatchedDamage[#out.unmatchedDamage+1]=d end
    end end
    out.counts.candidateGroups=#out.associations;out.counts.unmatchedDamage=#out.unmatchedDamage
    out.counts.ignoredSmallHits=#out.ignoredSmallHits;out.counts.ignoredSmallDamage=out.ignoredSmallDamage
    out.candidateDamage=stats(all)
    for id,s in pairs(out.spells) do s.candidateDamage=stats(per[id] or {}) end
    out.warnings={'candidate_only_not_causal','controlled_attempt_window_candidate','hits_at_or_below_100_excluded','bounded_window_cannot_exclude_prior_tails','observed_intervals_are_not_cooldowns'}
    return out
end

ComboLabEvidence=E
return E
