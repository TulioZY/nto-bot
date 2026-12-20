-- Load collector.lua first. No automatic arming, hooks or persistence.
local M={}
local C=assert(ComboLabCollector,'load collector first')
local function finite(n) return type(n)=='number' and n==n and n>=0 and n<math.huge end
function M.new(d)
    local s={state='idle',active=false,history={},serial=0,attempts=0,restoration=nil}
    local function invoke(fn,...) if type(fn)~='function' then return false,'missing_callback' end return pcall(fn,...) end
    function s:archive(r)
        if r then local h=self.history[self.context.key]; h[#h+1]=C.copy(r) end
    end
    function s:stop(reason)
        self.active=false -- latch BEFORE any injected callback; no further cast allowed
        self.state='stopped'; self.reason=reason or 'stop'
        if self.collector then self:archive(self.collector:stop(self.reason)) end
        if d.equipment then
            local ok,r=invoke(d.equipment.restore,d.equipment,self.reason)
            self.restoration=ok and r or {state='blocked',ready=false,message='restore_error'}
        end
        return false,self.reason
    end
    function s:guard(now)
        if not finite(now) or (self.lastAt and now<self.lastAt) then return false,'clock' end
        self.lastAt=now
        local ok,e=invoke(d.equipment and d.equipment.status,d.equipment)
        if not ok or type(e)~='table' or e.ready~=true then return false,'equipment_not_ready' end
        local good,t=invoke(d.target)
        if not good or type(t)~='table' or t.id~=self.context.target or t.alive~=true or t.visible~=true then return false,'target_changed_or_lost' end
        local safe,yes=invoke(d.safety,C.copy(self.context),now)
        if not safe or yes~=true then return false,'safety' end
        if not self.collector:ready() then return false,'adapter_unverified' end
        return true
    end
    function s:start(context,options,now)
        if self.active then return false,'already_active' end
        options=options or {}
        if type(context)~='table' or type(context.key)~='string' or context.key=='' or not context.target or not context.source then return false,'context_required' end
        if options.armed~=true or not finite(options.maxAttempts) or options.maxAttempts<1 or options.maxAttempts%1~=0 or not finite(options.maxDurationMs) or options.maxDurationMs<=0 or not finite(options.minIntervalMs) or options.minIntervalMs<=0 then return false,'explicit_budgets_required' end
        self.context=C.copy(context); self.options=C.copy(options); self.lastAt=nil
        self.history[context.key]=self.history[context.key] or {}
        self.collector=C.new(d.adapter,options)
        self.restoration=nil
        local ok,why=self:guard(now); if not ok then return self:stop(why) end
        self.serial=self.serial+1; self.attempts=0; self.deadline=now+options.maxDurationMs; self.nextAt=now
        self.active=true; self.state='ready'; return true
    end
    function s:attempt(spell,now)
        if not self.active then return false,'not_active' end
        local ok,why=self:guard(now); if not ok then return self:stop(why) end
        if not self.active then return false,'stopped_during_guard' end
        if now>=self.deadline then return self:stop('session_timeout') end
        if self.collector.pending then return false,'pending' end
        if self.attempts>=self.options.maxAttempts then return self:stop('attempt_budget') end
        if now<self.nextAt then return false,'backoff' end
        if type(spell)~='string' or spell=='' then return self:stop('invalid_spell') end
        self.attempts=self.attempts+1
        local a={id=tostring(self.serial)..':'..tostring(self.attempts),source=self.context.source,target=self.context.target,spell=spell}
        if not self.collector:begin(a,now) then return self:stop('collector_not_ready') end
        self.state='measuring'; self.nextAt=now+self.options.minIntervalMs
        -- Guard callbacks may synchronously stop; recheck latch immediately before submission.
        if not self.active then return false,'stopped' end
        local sent,yes=invoke(d.cast,C.copy(a))
        if not sent or yes~=true then return self:stop('cast_error_or_not_submitted') end
        return self.active,a.id
    end
    function s:result(r)
        if not r then return end
        self:archive(r)
        if r.status~='complete' then self:stop(r.reason or r.status) else self.state='ready' end
        return r
    end
    function s:tick(now)
        if not self.active then
            -- Continue equipment reconciliation, NEVER casts, even after stop/error.
            if self.restoration and self.restoration.state~='restored' and self.restoration.state~='blocked' then
                local ok,r=invoke(d.equipment.tick,d.equipment,true)
                self.restoration=ok and r or {state='blocked',message='restore_tick_error'}
            end
            return
        end
        local ok,why=self:guard(now); if not ok then return self:stop(why) end
        if now>=self.deadline then return self:stop('session_timeout') end
        return self:result(self.collector:tick(now))
    end
    function s:event(raw,now)
        if not self.active then return end
        local ok,why=self:guard(now); if not ok then return self:stop(why) end
        if now>=self.deadline then return self:stop('session_timeout') end
        return self:result(self.collector:event(raw,now))
    end
    function s:getHistory(key) return C.copy(self.history[key] or {}) end
    function s:summary(key)
        local a={} for _,r in ipairs(self.history[key] or {}) do if r.status=='complete' then a[#a+1]=r.damage end end return C.stats(a)
    end
    return s
end
ComboLabSession=M
return M
