-- Pure injected collector; no client hooks, parser, timers, IO or casts.
local M = {}
local function finite(n) return type(n)=='number' and n==n and n>=0 and n<math.huge end
local function copy(x) if type(x)~='table' then return x end local r={} for k,v in pairs(x) do r[k]=copy(v) end return r end
M.copy=copy
function M.stats(values)
    if #values==0 then return {count=0} end
    local r={count=#values,min=values[1],max=values[1],mean=0}
    for _,v in ipairs(values) do r.min=math.min(r.min,v); r.max=math.max(r.max,v); r.mean=r.mean+v end
    r.mean=r.mean/#values; return r
end
function M.new(adapter, opts)
    opts=opts or {}; local c={state='idle',adapter=adapter,results={},pending=nil}
    local quiet=opts.quietMs; local maximum=opts.maxWindowMs; local confirm=opts.confirmMs
    function c:ready()
        return type(adapter)=='table' and adapter.verified==true and type(adapter.evidence)=='string' and adapter.evidence~='' and type(adapter.decode)=='function'
            and finite(quiet) and quiet>0 and finite(maximum) and maximum>=quiet and finite(confirm) and confirm>0
    end
    function c:begin(attempt, now)
        if not self:ready() or self.pending or not finite(now) or not attempt.id or not attempt.source or not attempt.target or not attempt.spell then return false end
        self.pending=copy(attempt); local p=self.pending
        p.sentAt=now; p.lastAt=now; p.hits={}; p.seen={}; p.total=0
        self.state='awaiting_confirmation'; return true
    end
    function c:finish(status,reason)
        local p=self.pending; if not p then return end
        local r={attempt=p.id,spell=p.spell,source=p.source,target=p.target,status=status,reason=reason, sentAt=p.sentAt,confirmedAt=p.confirmedAt}
        if status=='complete' then r.damage=p.total; r.hits=copy(p.hits); r.firstDamageDelayMs=p.hits[1].atMs-p.confirmedAt end
        self.results[#self.results+1]=r; self.pending=nil; self.state=status; return copy(r)
    end
    function c:stop(reason) return self:finish('cancelled',reason or 'stop') end
    function c:tick(now)
        local p=self.pending; if not p then return end
        if not finite(now) or now<p.lastAt then return self:finish('contaminated','non_monotonic_clock') end
        p.lastAt=now
        if not p.confirmedAt and now>=p.sentAt+confirm then return self:finish('inconclusive','confirmation_timeout') end
        if p.confirmedAt then
            if p.lastHit and p.lastHit+quiet<=p.confirmedAt+maximum and now>=p.lastHit+quiet then return self:finish('complete','quiet_window') end
            if now>=p.confirmedAt+maximum then return self:finish('inconclusive','window_limit_or_no_damage') end
        end
    end
    function c:event(raw,now)
        local p=self.pending; if not p then return end
        -- Expiry is checked before accepting late confirmations or hits.
        local expired=self:tick(now); if expired then return expired end
        local ok,e=pcall(adapter.decode,raw)
        if not ok then return self:finish('contaminated','adapter_error') end
        if e==nil then return end
        if type(e)~='table' then return self:finish('contaminated','malformed_event') end
        if e.kind=='contamination' then return self:finish('contaminated',e.reason or 'concurrent_activity') end
        if e.attempt~=p.id then
            if e.kind=='damage' then return self:finish('contaminated','foreign_or_delayed_damage') end
            return
        end
        if e.source~=p.source or e.target~=p.target or e.spell~=p.spell then return self:finish('contaminated','attribution_mismatch') end
        if e.kind=='confirmation' then
            if not p.confirmedAt then p.confirmedAt=now; self.state='observing' end
        elseif e.kind=='rejection' then
            if p.confirmedAt then return self:finish('contaminated','contradictory_rejection') end
            local r=self:finish('rejected',e.reason or 'unspecified'); r.explicitCause=e.cause; self.results[#self.results]=copy(r); return r
        elseif e.kind=='damage' then
            if not p.confirmedAt or not finite(e.amount) or type(e.hitId)~='string' or e.hitId=='' then return self:finish('contaminated','invalid_or_unconfirmed_damage') end
            if p.seen[e.hitId] then return end
            p.seen[e.hitId]=true; p.lastHit=now; p.total=p.total+e.amount
            p.hits[#p.hits+1]={id=e.hitId,amount=e.amount,atMs=now}
        end
    end
    function c:summary()
        local values={} for _,r in ipairs(self.results) do if r.status=='complete' then values[#values+1]=r.damage end end
        return M.stats(values)
    end
    return c
end
-- Operational observations only, not server cooldown inference.
function M.bounds(observations, cause)
    local r={kind='operational',observations=copy(observations),inconclusive=0}
    for _,o in ipairs(observations) do
        if finite(o.delayMs) and o.outcome=='confirmed' then r.upperMs=math.min(r.upperMs or math.huge,o.delayMs)
        elseif finite(o.delayMs) and o.outcome=='rejected' and type(cause)=='string' and cause~='' and o.explicitCause==cause then r.lowerExclusiveMs=math.max(r.lowerExclusiveMs or 0,o.delayMs)
        else r.inconclusive=r.inconclusive+1 end
    end
    r.contradictory=r.upperMs~=nil and r.lowerExclusiveMs~=nil and r.lowerExclusiveMs>=r.upperMs
    return r
end
function M.runtimeAdapter() return {verified=false,evidence='',reason='No validated outgoing damage / attribution fixtures; runtime disabled'} end
-- Explicit bounded capture. Raw primitives only; bounded text and event count.
function M.logger(opts)
    opts=opts or {}; local l={events={},enabled=false,dropped=0}
    local cap=opts.maxEvents or 100; local chars=opts.maxChars or 512
    assert(finite(cap) and cap>=1 and cap%1==0 and finite(chars) and chars>=1 and chars%1==0,'invalid logger limits')
    function l:start(now,duration,consent)
        if not finite(now) or not finite(duration) or duration<=0 or type(consent)~='table' or consent.optIn~=true or type(consent.ownName)~='string' or consent.ownName=='' then return false end
        self.enabled=true; self.untilMs=now+duration; self.lastAt=now; self.ownName=consent.ownName; self.text=consent.textMessages==true; return true
    end
    function l:stop() self.enabled=false end
    function l:tick(now) if not finite(now) or (self.lastAt and now<self.lastAt) or (self.untilMs and now>=self.untilMs) then self:stop() else self.lastAt=now end end
    function l:event(kind,args,now)
        self:tick(now); if not self.enabled then return false end
        if kind=='onTalk' then if args.name~=self.ownName then return false end
        elseif kind=='onTextMessage' then if not self.text then return false end
        elseif kind~='onSpellCooldown' and kind~='onGroupSpellCooldown' then return false end
        local e={kind=kind,atMs=now,args={}}
        -- Fixed whitelist prevents nested payloads or arbitrary keys bypassing bounds.
        local fields=kind=='onTalk' and {'name','level','mode','text','channelId'} or kind=='onTextMessage' and {'mode','text'} or {'iconId','duration'}
        for _,k in ipairs(fields) do local v=args[k]; if type(v)=='string' then e.args[k]=v:sub(1,chars) elseif type(v)=='number' or type(v)=='boolean' then e.args[k]=v end end
        if #self.events>=cap then table.remove(self.events,1); self.dropped=self.dropped+1 end
        self.events[#self.events+1]=e; return true
    end
    return l
end
ComboLabCollector=M
return M
