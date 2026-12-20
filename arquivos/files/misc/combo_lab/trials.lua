-- Pure, opt-in calibration runner. No hooks, timers, IO, or network tokens.
local M = {}
local function number(x) return type(x)=='number' and x==x and x>=0 and x<math.huge end
local function text(x) return type(x)=='string' and #x>0 and #x<=4096 end
local function norm(s) return s:lower():gsub('^%s+',''):gsub('%s+$',''):gsub('%s+',' ') end
local function copy(x) if type(x)~='table' then return x end local r={} for k,v in pairs(x) do r[k]=copy(v) end return r end
local function array(t,max)
    if type(t)~='table' or #t>max then return false end
    local n=0 for k in pairs(t) do if not number(k) or k%1~=0 or k<1 or k>#t then return false end n=n+1 end
    return n==#t
end
function M.new(a,catalog,o)
    o=o or {}
    if type(a)~='table' or type(o)~='table' then return nil,'invalid_options' end
    for _,k in ipairs({'clock','target','safety','equipment','cast','restore'}) do
        if type(a[k])~='function' then return nil,'missing_adapter_'..k end
    end
    if type(a.evidence)~='table' or type(a.evidence.analyze)~='function' then return nil,'missing_evidence' end
    if not array(catalog,256) or #catalog==0 then return nil,'invalid_catalog' end
    local spells,aliases,ids={},{},{}
    for i,s in ipairs(catalog) do
        if type(s)~='table' or not text(s.id) or ids[s.id] or not text(s.spellCast) then return nil,'invalid_spell' end
        local list={s.spellCast}
        if s.orangeSpell~=nil then if not text(s.orangeSpell) then return nil,'invalid_alias' end list[#list+1]=s.orangeSpell end
        if s.aliases~=nil then
            if not array(s.aliases,64) then return nil,'invalid_aliases' end
            for _,v in ipairs(s.aliases) do if not text(v) then return nil,'invalid_alias' end list[#list+1]=v end
        end
        for _,v in ipairs(list) do
            local k=norm(v)
            if k=='' or (aliases[k] and aliases[k]~=s.id) then return nil,'ambiguous_alias' end
            aliases[k]=s.id
        end
        ids[s.id]=true; spells[i]={id=s.id,spellCast=s.spellCast,aliases=list}
    end
    local cfg={periodMs=100,confirmationMs=100,repetitions=3,settleMs=200,roundTimeoutMs=30000,timeoutMs=300000,maxAttempts=10000,maxEvents=10000}
    for k,v in pairs(cfg) do
        if o[k]~=nil then v=o[k] end
        if not number(v) or v%1~=0 or (v==0 and k~='settleMs') then return nil,'invalid_'..k end
        cfg[k]=v
    end
    if cfg.confirmationMs>cfg.periodMs or cfg.maxEvents>10000 or cfg.maxAttempts>100000 or cfg.repetitions>1000 or cfg.timeoutMs>86400000 then return nil,'invalid_limits' end
    -- Confirmation windows never overlap; a timeout means unknown, not rejection.
    local r={state='idle',armed=false,rounds={},attempts={},raw=nil,pending=nil}
    local started,last,target,scope,round,nextAt,settleUntil,restored,lastSent
    local function finish(state,why)
        r.armed=false; r.state=state; r.reason=why
        if r.pending then r.pending.outcome='unconfirmed'; r.pending=nil end
        if round and not round.endedAtMs then round.endedAtMs=last; round.status='incomplete' end
        if started and not restored then
            restored=true
            local ok,result=pcall(a.restore,why)
            r.restore={ok=ok and result==true}
            if not r.restore.ok then r.restore.reason='restore_unverified' end
        end
        return nil,why
    end
    local function clock()
        local ok,n=pcall(a.clock)
        if not ok or not number(n) or n%1~=0 or (last and n<last) then finish('error','clock'); return nil end
        last=n; return n
    end
    local function guards()
        local ok,t=pcall(a.target)
        if not ok or (not text(t) and not number(t)) or (target~=nil and t~=target) then return finish('stopped','target_lost') end
        local safe,s=pcall(a.safety,t)
        if not safe or s~=true then return finish('stopped','unsafe') end
        local eq,e=pcall(a.equipment)
        if not eq or type(e)~='table' or e.ready~=true then return finish('stopped','equipment_not_ready') end
        target=t; return true
    end
    local function beginRound(i,n)
        round={id=spells[i].id,index=i,startedAtMs=n,confirmations={},attempts={},operationalCooldowns={},status='running'}
        r.rounds[#r.rounds+1]=round; nextAt=n; settleUntil=nil
    end
    local function expire(n)
        if r.pending and n>=r.pending.deadlineMs then r.pending.outcome='unconfirmed'; r.pending=nil end
    end
    local function check()
        if not r.armed then return nil end
        local n=clock(); if not n then return nil end
        if n-started>=cfg.timeoutMs or n-round.startedAtMs>=cfg.roundTimeoutMs then finish('stopped','timeout'); return nil end
        if not guards() then return nil end
        expire(n); return n
    end
    function r:start(explicit,rawScope)
        if self.state~='idle' then return nil,'single_use' end
        if explicit~=true then return nil,'explicit_start_required' end
        if type(rawScope)~='table' or not text(rawScope.character) then return nil,'invalid_scope' end
        -- Only scope primitives are copied; arbitrary recursive caller objects are not accepted.
        scope={} for k,v in pairs(rawScope) do
            if not text(k) or (type(v)~='string' and type(v)~='boolean' and not number(v)) then return nil,'invalid_scope' end
            if type(v)=='string' and not text(v) then return nil,'invalid_scope' end
            scope[k]=v
        end
        local n=clock(); if not n then return nil,'clock' end
        started=n; self.armed=true
        if not guards() then return nil,self.reason end
        self.raw={schema='combo-lab-raw-v2',scope=scope,startedClockMs=n,events={}}
        self.state='running'; beginRound(1,n); return true
    end
    function r:stop(reason) return finish('stopped',reason or 'user_stop') end
    function r:tick()
        local n=check(); if not n then return nil,self.reason or 'not_running' end
        if settleUntil then
            if n<settleUntil then return nil,'settling' end
            round.endedAtMs=n; round.status='complete'
            if round.index==#spells then return finish('complete','catalog_complete') end
            beginRound(round.index+1,n)
        end
        if self.pending or n<nextAt or (lastSent and n<lastSent+cfg.periodMs) then return nil,'waiting' end
        if #self.attempts>=cfg.maxAttempts then return finish('stopped','attempt_budget') end
        local s=spells[round.index]
        local attempt={sequence=#self.attempts+1,id=s.id,sentAtMs=n,elapsedMs=n-started,deadlineMs=n+cfg.confirmationMs,outcome='pending'}
        self.attempts[#self.attempts+1]=attempt; round.attempts[#round.attempts+1]=attempt
        self.pending=attempt; nextAt=n+cfg.periodMs; lastSent=n
        -- Install pending before cast: synchronous mode44 callbacks are supported.
        local ok,sent=pcall(a.cast,s.spellCast,target,attempt.sequence)
        attempt.dispatchAccepted=ok and sent==true
        if not ok or sent~=true then return finish('error','cast_failed') end
        return copy(attempt)
    end
    function r:event(e)
        local n=check(); if not n then return nil,'not_running' end
        if type(e)~='table' or (e.kind~='talk' and e.kind~='text') or not text(e.text) or (e.mode~=28 and e.mode~=44 and e.mode~='28' and e.mode~='44') or (e.author~=nil and not text(e.author)) then return nil,'ignored_event' end
        if #self.raw.events>=cfg.maxEvents then return finish('stopped','event_budget') end
        local raw={kind=e.kind,mode=e.mode,text=e.text,author=e.author,elapsedMs=n-started}
        self.raw.events[#self.raw.events+1]=raw
        local p=self.pending
        if e.kind~='talk' or tostring(e.mode)~='44' or e.author~=scope.character or not p or aliases[norm(e.text)]~=p.id then return false,'raw_only' end
        -- Local timing correlation, NOT a unique server/network attempt identity.
        p.outcome='confirmed'; p.confirmedAtMs=n; p.confirmationEventIndex=#self.raw.events
        p.correlation='own_alias_in_pending_window'; p.uncertain=true; self.pending=nil
        local previous=round.confirmations[#round.confirmations]
        local confirmation={atMs=n,eventIndex=p.confirmationEventIndex,attemptSequence=p.sequence}
        round.confirmations[#round.confirmations+1]=confirmation
        if previous then
            local interval={kind='operational_confirmation_interval',valueMs=n-previous.atMs,first=copy(previous),second=copy(confirmation),periodMs=cfg.periodMs,confirmationWindowMs=cfg.confirmationMs,attempts={},serverCooldownCertified=false,individualCooldownEstablished=false}
            for _,attempt in ipairs(round.attempts) do if attempt.sequence>previous.attemptSequence and attempt.sequence<=p.sequence then interval.attempts[#interval.attempts+1]=copy(attempt) end end
            round.operationalCooldowns[#round.operationalCooldowns+1]=interval
        end
        if #round.confirmations>=cfg.repetitions then settleUntil=n+cfg.settleMs end
        return true
    end
    function r:analyze()
        if self.armed or not self.raw then return nil,'round_not_finished' end
        if self.analysis then return copy(self.analysis) end
        local ok,result=pcall(a.evidence.analyze,copy(self.raw),copy(spells))
        if not ok or type(result)~='table' then return nil,'evidence_failed' end
        self.analysis=result; return copy(result)
    end
    function r:status()
        return {state=self.state,armed=self.armed,reason=self.reason,round=round and round.index,attempts=#self.attempts,pending=copy(self.pending),restore=copy(self.restore)}
    end
    return r
end
ComboLabTrials=M
return M
