-- Offline v2. No client globals, timers, or game calls.
local M = {}
local function copy(t)
    if type(t) ~= 'table' then return t end
    local r = {}; for k,v in pairs(t) do r[k] = copy(v) end; return r
end
local function eq(a,b)
    if type(a) ~= type(b) then return false end
    if type(a) ~= 'table' then return a == b end
    for k,v in pairs(a) do if not eq(v,b[k]) then return false end end
    for k in pairs(b) do if a[k] == nil then return false end end
    return true
end
local function need(v,s) if not v then error(s,0) end end
local function integer(n) return type(n)=='number' and n>=0 and n%1==0 end
local function pos(p) return type(p)=='table' and integer(p.x) and integer(p.y) and integer(p.z) end
local function item(i)
    need(type(i)=='table' and integer(i.id) and integer(i.count) and i.count>0
        and type(i.attrs)=='table' and type(i.stackable)=='boolean' and pos(i.position),'item evidence missing')
end
local function fp(i) local r=copy(i); r.position=nil; return r end
local function snapshot(s)
    need(type(s)=='table' and s.complete==true and s.continuous==true and type(s.context)=='string'
        and type(s.epoch)=='string' and integer(s.generation),'incomplete/discontinuous snapshot')
    need(type(s.slots)=='table' and type(s.containers)=='table','inventory missing')
    local positions={}
    for _,k in ipairs({'back','right','left'}) do
        local v=s.slots[k]; need(type(v)=='table' and v.proven==true and integer(v.slot),'slot evidence missing')
        -- proven attests slot/alias and its observed contents, including nil (empty).
        -- Only originally occupied hands enter the plan; an empty hand needs no destination.
        need(v.position==nil or pos(v.position),'invalid slot position')
        if v.item then item(v.item); need(pos(v.position) and eq(v.position,v.item.position),'slot position mismatch') end
        if v.position then
            for _,q in ipairs(positions) do need(not eq(v.position,q),'position collision') end
            positions[#positions+1]=v.position
        end
    end
    need(s.slots.left.slot~=s.slots.right.slot and s.slots.back.slot~=s.slots.left.slot and s.slots.back.slot~=s.slots.right.slot,'slot collision')
    local back=s.slots.back.item; need(back,'backpack absent')
    local bag, matches=nil,0
    for _,c in ipairs(s.containers) do
        item(c.anchor)
        if eq(c.anchor.position,back.position) then
            matches=matches+1; need(eq(c.anchor,back),'backpack fingerprint mismatch'); bag=c
        end
    end
    need(matches==1,'backpack not uniquely linked/open')
    need(bag.open==true and bag.complete==true and bag.layout=='compact-append' and bag.layoutProven==true
        and integer(bag.capacity) and type(bag.positions)=='table' and type(bag.items)=='table','container evidence missing')
    need(#bag.items<=bag.capacity and #bag.positions==bag.capacity,'capacity evidence missing')
    for _,c in ipairs(s.containers) do
        need(c.complete==true and c.open==true and type(c.items)=='table','hidden container contents')
        for _,i in ipairs(c.items) do item(i) end
    end
    for n,p in ipairs(bag.positions) do
        need(pos(p),'invalid container position')
        for _,q in ipairs(positions) do need(not eq(p,q),'duplicate position') end
        positions[#positions+1]=p
        if bag.items[n] then need(eq(bag.items[n].position,p),'container index mismatch') end
    end
    return bag
end
local function structure(s) local r=copy(s); r.generation=nil; return r end
local function same(a,b) return eq(structure(a),structure(b)) end
local function family(i,original,map)
    local a,b=fp(i),fp(original)
    if a.id~=b.id then
        local p=map[b.id]; if not p or a.id~=p.bagId then return false end
        a.id=b.id
    end
    return eq(a,b)
end
local function unique(s,orig,map)
    local n=0
    for _,v in pairs(s.slots) do if v.item and family(v.item,orig,map) then n=n+1 end end
    for _,c in ipairs(s.containers) do for _,i in ipairs(c.items) do if family(i,orig,map) then n=n+1 end end end
    need(n==1,'ambiguous/missing transaction item')
end
function M.new(adapter,options)
    local a,o=adapter or {},options or {}; local c={state='idle',ready=false}; local j,lastGeneration
    local function block(e) c.state='blocked'; c.ready=false; c.message=tostring(e) end
    local function save()
        j.revision=j.revision+1
        need(a.saveJournal(copy(j))==true,'journal write failed')
        need(eq(a.loadJournal(),j),'journal readback failed')
    end
    local function observe()
        local s=copy(a.observe()); snapshot(s)
        if lastGeneration then need(s.generation>lastGeneration,'stale observation') end
        lastGeneration=s.generation; return s
    end
    local function validate(s)
        need(s.context==j.context and s.epoch==j.epoch,'session/context discontinuity')
        for _,k in ipairs({'right','left'}) do if j.original.slots[k].item then unique(s,j.original.slots[k].item,j.transforms) end end
    end
    local function safe(f)
        local ok,e=pcall(f); if not ok then block(e) end
        return c:status()
    end
    function c:status() return {state=self.state,ready=self.ready,message=self.message,journal=copy(j)} end
    local function accept(s)
        validate(s)
        if j.pending then
            if same(s,j.pending.after) then
                j.checkpoint=copy(s); j.pending=nil; j.next=j.next+1; save(); return true
            end
            need(same(s,j.pending.before),'unexpected delta/manual change')
            return false
        end
        need(same(s,j.checkpoint),'checkpoint changed/manual change'); return true
    end
    local function send(s,k,direction)
        local bag=snapshot(s); local after=copy(s); local out=snapshot(after)
        local orig=j.original.slots[k].item; local source,destination
        if direction=='store' then
            need(s.slots[k].item and eq(s.slots[k].item,orig),'original source changed')
            need(#bag.items<bag.capacity,'backpack full')
            source=copy(s.slots[k].position); destination=copy(bag.positions[#bag.items+1])
            local moved=copy(s.slots[k].item); moved.position=copy(destination)
            if j.transforms[moved.id] then moved.id=j.transforms[moved.id].bagId end
            out.items[#out.items+1]=moved; after.slots[k].item=nil
        else
            need(not s.slots[k].item,'restore slot occupied')
            local index
            for n,i in ipairs(bag.items) do if family(i,orig,j.transforms) then need(not index,'duplicate restore source'); index=n end end
            need(index,'restore source absent'); source=copy(bag.items[index].position); destination=copy(s.slots[k].position)
            table.remove(out.items,index)
            for n,i in ipairs(out.items) do i.position=copy(out.positions[n]) end
            after.slots[k].item=copy(orig)
        end
        j.pending={before=copy(s),after=after,request={direction=direction,hand=k,source=source,destination=destination,count=1,expectedSource=copy(direction=='store' and s.slots[k].item or (function() for _,i in ipairs(bag.items) do if eq(i.position,source) then return i end end end)()),before=copy(s)}}
        save() -- Intention persisted and read back BEFORE submission.
        local fresh=observe(); validate(fresh); need(same(fresh,s),'pre-send race')
        c.ready=false; c.state='pending'; c.waited=0
        need(a.move(copy(j.pending.request))==true,'submission failed/unknown; reconcile only')
    end
    function c:start(rotateCompleted)
        return safe(function()
            need(self.state=='idle' or (rotateCompleted==true and self.state=='restored'),'already started; recover journal instead')
            need(type(a.observe)=='function' and type(a.move)=='function' and type(a.saveJournal)=='function' and type(a.loadJournal)=='function','adapter missing')
            local previous=copy(a.loadJournal())
            if previous then
                need(rotateCompleted==true,'existing journal requires explicit completed rotation')
                need(type(previous)=='table' and previous.schema=='combo-equipment-transaction-v2'
                    and integer(previous.revision) and previous.phase=='done' and previous.pending==nil,
                    'only completed journals may rotate')
                snapshot(previous.original); snapshot(previous.checkpoint)
                need(same(previous.original,previous.checkpoint),'completed checkpoint mismatch')
            end
            local s=observe()
            if previous then
                need(s.context==previous.context and s.epoch==previous.epoch
                    and s.generation>previous.checkpoint.generation and same(s,previous.original),'completed state not restored/continuous')
                for _,k in ipairs({'right','left'}) do
                    if previous.original.slots[k].item then unique(s,previous.original.slots[k].item,previous.transforms) end
                end
                need(eq(a.loadJournal(),previous),'journal changed during rotation')
            end
            local bag=snapshot(s); local plan={}; local transforms=copy(o.transforms or {})
            for id,p in pairs(transforms) do need(integer(id) and type(p)=='table' and p.confirmed==true and integer(p.bagId) and p.bagId~=id,'unconfirmed transformation') end
            for _,k in ipairs({'right','left'}) do
                local i=s.slots[k].item
                if i then need(i.count==1 and i.stackable==false,'hand must be nonstackable unit'); unique(s,i,transforms); plan[#plan+1]=k end
            end
            need(bag.capacity-#bag.items>=#plan,'insufficient capacity for both hands')
            j={schema='combo-equipment-transaction-v2',revision=0,context=s.context,epoch=s.epoch,original=copy(s),checkpoint=copy(s),plan=plan,next=1,phase='store',transforms=transforms}
            if previous then j.revision=previous.revision; j.previousCompletion={revision=previous.revision,context=previous.context,epoch=previous.epoch,generation=previous.checkpoint.generation} end
            save(); self.state='storing'; self.ready=false; self.message=nil; self.waited=nil
        end)
    end
    function c:tick()
        if self.state=='blocked' or self.state=='idle' or self.state=='restored' then return self:status() end
        return safe(function()
            local s=observe()
            if not accept(s) then
                self.waited=(self.waited or 0)+1
                need(self.waited<(o.timeoutTicks or 20),'pending timeout; never resend'); return
            end
            if j.phase=='restore' and j.next>#j.plan then
                need(same(s,j.original),'original snapshot not restored')
                j.phase='done'; save(); self.state='restored'; self.ready=false; return
            end
            if j.phase=='store' and j.next>#j.plan then self.state='stored'; self.ready=true; return end
            send(s,j.plan[j.next],j.phase)
        end)
    end
    function c:stop()
        if self.state=='blocked' then return self:status() end
        return safe(function()
            need(j,'no transaction'); self.ready=false
            j.stopRequested=true; save()
            -- Reconcile a pending send, but do not issue any further outbound moves.
            local s=observe(); need(accept(s),'pending unresolved; recover after observation')
            if j.phase=='done' then self.state='restored'; return end
            if j.phase~='restore' then
                local plan={}; for n=j.next-1,1,-1 do plan[#plan+1]=j.plan[n] end
                j.plan=plan; j.next=1; j.phase='restore'; save()
            end
            self.state='restoring'
        end)
    end
    function c:recover()
        return safe(function()
            self.ready=false
            j=copy(a.loadJournal())
            need(type(j)=='table' and j.schema=='combo-equipment-transaction-v2' and integer(j.revision)
                and type(j.plan)=='table' and integer(j.next) and j.next>=1 and type(j.transforms)=='table'
                and (j.phase=='store' or j.phase=='restore' or j.phase=='done'),'invalid journal')
            snapshot(j.original); snapshot(j.checkpoint)
            local s=observe(); need(accept(s),'pending unchanged: submission unknowable; no retry')
            if j.phase=='done' then need(same(s,j.original),'completed journal mismatch'); self.state='restored'; return end
            if j.phase=='store' then
                local plan={}; for n=j.next-1,1,-1 do plan[#plan+1]=j.plan[n] end
                j.plan=plan; j.next=1; j.phase='restore'
            end
            j.stopRequested=true; save(); self.state='restoring' -- Recovery never arms ready.
        end)
    end
    return c
end
function M.runtimeAdapter()
    return {observe=function() error('offline-only: runtime movement not validated',0) end,
        move=function() return false end,saveJournal=function() return false end,loadJournal=function() return nil end}
end
M.copy=copy
ComboLabEquipmentTransaction=M
return M
