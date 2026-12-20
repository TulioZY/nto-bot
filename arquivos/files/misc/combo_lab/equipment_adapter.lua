-- Explicitly injected native API. Loading this file has no side effects.
local M={}
local function need(v,m) if not v then error(m,0) end return v end
local function cp(v) if type(v)~='table' then return v end local r={} for k,x in pairs(v) do r[k]=cp(x) end return r end
local function eq(a,b) if type(a)~=type(b) then return false end if type(a)~='table' then return a==b end for k,v in pairs(a) do if not eq(v,b[k]) then return false end end for k in pairs(b) do if a[k]==nil then return false end end return true end
local function integer(n) return type(n)=='number' and n>=0 and n%1==0 end
local function position(p) need(type(p)=='table' and integer(p.x) and integer(p.y) and integer(p.z),'position unavailable'); return {x=p.x,y=p.y,z=p.z} end
local function call(o,k,...) need(o and type(o[k])=='function','missing native method '..k); return o[k](o,...) end
local function same(a,b) a=cp(a); b=cp(b); a.generation=nil;b.generation=nil;return eq(a,b) end
local function fingerprint(i) local x=cp(i);x.position=nil;return x end
local function dense(t) need(type(t)=='table','items unavailable'); local n=0;for k in pairs(t) do need(integer(k) and k>=1,'non-array items');n=n+1 end need(n==#t,'sparse items');return n end
local attrs={'getSubType','getName','getDescription','getTooltip','getTier','getClassification','getDuration','getCharges','getFluidType','getColor','isContainer'}
local function plain(v,seen) local t=type(v);need(t=='table' or t=='string' or t=='number' or t=='boolean' or t=='nil','non JSON attribute');if t~='table' then return v end seen=seen or {};need(not seen[v] and not getmetatable(v),'cyclic/metatable attribute');seen[v]=true;local r={};for k,x in pairs(v) do need(type(k)=='string' or integer(k),'invalid attribute key');r[k]=plain(x,seen) end seen[v]=nil;return r end
function M.new(native,files,scope,options)
    local n,f,o=native or {},files or {},options or {};local a={};local generation=0;local known={};local reason;local submitted={};local session;local authorizedRevision;local journalFailure;local backupReference;local backupVersion=0
    need(type(scope)=='string' and scope:match('^[%w_-]+$'),'scope must be safe nonempty identifier')
    local path='combo-lab-equipment-'..scope..'.json'
    local function guard(fn) local ok,v=pcall(fn);if not ok then reason=tostring(v);error(reason,0) end reason=nil;return v end
    local function continuity()
        need(type(o.session)=='function','session provider required');local s=o.session()
        need(type(s)=='table' and type(s.context)=='string' and #s.context>0 and type(s.epoch)=='string' and #s.epoch>0 and s.continuous==true,'session discontinuity')
        if session then need(eq(session,s),'session changed') else session=cp(s) end
        return s
    end
    local function describe(i)
        local d={id=call(i,'getId'),count=call(i,'getCount'),position=position(call(i,'getPosition')),stackable=call(i,'isStackable'),attrs={}}
        need(integer(d.id) and integer(d.count) and d.count>0 and type(d.stackable)=='boolean','unknown item/count/stackable')
        for _,k in ipairs(attrs) do if type(i[k])=='function' then d.attrs[k]=plain(call(i,k)) end end
        for _,k in ipairs(o.attributeMethods or {}) do d.attrs[k]=plain(call(i,k)) end
        return d
    end
    local function collect()
        local se=continuity();need(n.g_game and type(n.g_game.getLocalPlayer)=='function','localPlayer API missing')
        local player=need(n.g_game.getLocalPlayer(),'offline');local s={complete=true,continuous=true,context=se.context,epoch=se.epoch,slots={},containers={}}
        local refs={};local function remember(d,obj) refs[#refs+1]={item=d,obj=obj} end
        local mapping={back=3,right=5,left=6};local aliases={}
        for name,value in pairs({Back=3,Right=5,Left=6}) do for _,prefix in ipairs({'Slot','InventorySlot'}) do local actual=n[prefix..name];need(actual==nil or actual==value,'inventory alias mismatch');if actual==value then aliases[value]=true end end end
        local first=n.InventorySlotFirst;local last=n.InventorySlotLast
        need(integer(first) and integer(last) and first<=1 and last>=10 and last<=32,'inventory range unavailable')
        for slot=first,last do
            local name='inventory'..slot;for k,v in pairs(mapping) do if slot==v then name=k end end
            local obj=call(player,'getInventoryItem',slot);need(obj~=false,'inventory returned false, not observed nil');local d=obj and describe(obj) or nil
            if d then if known[slot] then need(eq(known[slot],d.position),'inventory position changed') end known[slot]=cp(d.position);remember(d,obj) end
            -- Slot/content proof is independent of positional evidence. A named alias must be supplied.
            s.slots[name]={slot=slot,position=cp(known[slot]),proven=(mapping[name]==nil or aliases[slot]==true),item=d}
        end
        local getter=n.getContainers or n.g_game.getContainers;need(type(getter)=='function','getContainers unavailable')
        local containers=getter();need(type(containers)=='table','containers unavailable')
        local keys={};for k in pairs(containers) do need(type(k)=='number' or type(k)=='string','container key invalid');keys[#keys+1]=k end
        table.sort(keys,function(x,y) return tostring(x)<tostring(y) end)
        for _,k in ipairs(keys) do
            local c=containers[k];need(call(c,'hasPages')==false,'paginated/unknown container')
            local items=call(c,'getItems');local count=dense(items);local cap=call(c,'getCapacity')
            need(integer(cap) and cap<=10000 and count<=cap and call(c,'getItemsCount')==count,'container count/capacity incomplete')
            local b={anchor=describe(call(c,'getContainerItem')),open=true,complete=true,capacity=cap,items={},positions={},layout='unknown',layoutProven=false}
            local att=o.compactAppendAttestation
            if type(att)=='table' and att.confirmed==true and type(att.evidence)=='string' and #att.evidence>0 then b.layout='compact-append';b.layoutProven=true end
            for j=1,cap do b.positions[j]=position(call(c,'getSlotPosition',j-1)) end
            for j,obj in ipairs(items) do local d=describe(obj);need(eq(d.position,b.positions[j]),'container position/index mismatch');b.items[j]=d;remember(d,obj) end
            s.containers[#s.containers+1]=b
        end
        generation=generation+1;s.generation=generation;return s,refs
    end
    local function stable() local x=collect();local y,refs=collect();need(same(x,y),'observation changed during collection');return y,refs end
    function a.observe() return guard(function() return stable() end) end
    local function decodeJournal(raw)
        need(type(raw)=='string','journal read failed');local e=f.decode(raw)
        need(type(e)=='table' and e.schema=='combo-equipment-adapter-v1' and e.scope==scope and type(e.journal)=='table','journal scope/schema mismatch')
        local j=plain(e.journal)
        need(j.schema=='combo-equipment-transaction-v2' and integer(j.revision) and type(j.context)=='string' and type(j.epoch)=='string'
            and type(j.original)=='table' and type(j.checkpoint)=='table','journal structure invalid')
        return j
    end
    local function diagnostic(err)
        return tostring(err)..'; current='..path..'; recovery backup='..(backupReference or (path..'.backup-<version>.json (inspect manually; none verified in this instance)'))..'; no automatic fallback'
    end
    local function load()
        need(type(f.read)=='function' and type(f.decode)=='function','JSON read/codec unavailable')
        local ok,result=pcall(function() local raw=f.read(path);if raw==nil then return nil end;return decodeJournal(raw) end)
        need(ok,diagnostic(result));return result
    end
    function a.loadJournal() return guard(load) end
    function a.saveJournal(j) return guard(function()
        authorizedRevision=nil
        need(not journalFailure,journalFailure)
        local ok,result=pcall(function()
            continuity();need(type(f.write)=='function' and type(f.encode)=='function','JSON writer unavailable')
            need(j.context==session.context and j.epoch==session.epoch,'journal session mismatch')
            local envelope={schema='combo-equipment-adapter-v1',scope=scope,journal=plain(j)}
            local raw=f.encode(envelope);need(type(raw)=='string','JSON encoding failed');need(eq(f.decode(raw),envelope),'JSON codec changed journal');decodeJournal(raw)
            local previous=f.read(path)
            if previous~=nil then
                decodeJournal(previous) -- Never overwrite corrupt evidence, or promote it to a backup.
                need(type(f.createOnly)=='function','create-only backup writer unavailable')
                local backup
                repeat backupVersion=backupVersion+1;backup=path..'.backup-'..backupVersion..'.json' until f.read(backup)==nil
                need(f.createOnly(backup,previous)==true,'backup create failed: '..backup)
                need(f.read(backup)==previous,'backup readback failed: '..backup)
                backupReference=backup
                need(f.read(path)==previous,'current journal changed before overwrite')
            end
            need(f.write(path,raw)==true,'journal write failed')
            need(f.read(path)==raw and eq(load(),j),'journal readback failed')
            authorizedRevision=j.revision;return true
        end)
        if not ok then journalFailure=diagnostic(result);error(journalFailure,0) end
        return result
    end) end
    function a.move(r) return guard(function()
        need(type(r)=='table' and r.count==1 and (r.hand=='right' or r.hand=='left'),'invalid move request')
        need(not journalFailure,journalFailure);continuity();local j=need(load(),'missing durable intention');need(j.pending and eq(j.pending.request,r),'move not journaled')
        need(j.context==session.context and j.epoch==session.epoch,'journal epoch mismatch')
        need(authorizedRevision==j.revision,'reload/unowned intention: explicit controller reconciliation required')
        local token=tostring(j.revision);need(not submitted[token],'intention already submitted')
        local s,refs=stable();need(same(s,r.before),'immediate pre-send race')
        local back=s.slots.back.item;local bag;local matches=0
        for _,b in ipairs(s.containers) do if back and eq(b.anchor.position,back.position) then matches=matches+1;need(eq(b.anchor,back),'bag changed');bag=b end end
        need(matches==1 and bag.layoutProven and bag.layout=='compact-append','bag missing/ambiguous/layout unattested')
        local obj,found,duplicates=nil,0,0
        for _,v in ipairs(refs) do
            if eq(fingerprint(v.item),fingerprint(r.expectedSource)) then duplicates=duplicates+1 end
            if eq(v.item.position,r.source) then found=found+1;need(eq(v.item,r.expectedSource),'source fingerprint changed');obj=v.obj end
            need(not eq(v.item.position,r.destination),'destination occupied')
        end
        need(found==1 and duplicates==1 and r.expectedSource.count==1 and r.expectedSource.stackable==false,'source ambiguous/stackable')
        local hand=s.slots[r.hand];local original=j.original.slots[r.hand];need(original.item,'original empty slot cannot be filled');need(original.position and eq(original.position,original.item.position) and eq(hand.position,original.position),'original hand position changed')
        if r.direction=='store' then
            need(eq(hand.item,r.expectedSource) and eq(hand.position,r.source) and #bag.items<bag.capacity and eq(r.destination,bag.positions[#bag.items+1]),'invalid store destination')
        elseif r.direction=='restore' then
            need(not hand.item and hand.proven and eq(r.destination,hand.position),'restore destination unproven/occupied')
            local inside=0;for _,i in ipairs(bag.items) do if eq(i,r.expectedSource) then inside=inside+1 end end need(inside==1,'source outside bag')
        else error('invalid direction',0) end
        need(type(n.g_game.move)=='function','move API missing')
        submitted[token]=true -- Even exceptions/false mean unknown submission; never retry.
        local result=n.g_game.move(obj,cp(r.destination),1)
        need(result~=false,'native submission rejected/unknown');return true
    end) end
    function a.health()
        local ok,s=pcall(a.observe);local empty=ok and not s.slots.right.item and not s.slots.left.item
        local why=reason
        if ok then
            local matches=0;local bag;for _,b in ipairs(s.containers) do if eq(b.anchor,s.slots.back.item) then matches=matches+1;bag=b end end
            if matches~=1 then why='backpack missing/ambiguous'
            elseif not bag.layoutProven then why='compact-append layout requires explicit attestation'
            elseif not s.slots.back.proven or not s.slots.right.proven or not s.slots.left.proven then why='hand slot/alias evidence missing'
            elseif bag.capacity-#bag.items < ((s.slots.right.item and 1 or 0)+(s.slots.left.item and 1 or 0)) then why='insufficient capacity' end
        end
        local journalOK,journalError=pcall(load);if journalFailure then why=journalFailure elseif not journalOK then why=journalError end
        return {ok=ok,reason=why,journalPath=path,backupReference=backupReference,movementEnabled=ok and why==nil,emptyHands=empty==true,
            emptyHandsTrialAvailable=empty==true,emptyHandsTrialNote='Read-only fallback; no transaction/movement, no guarantee against basic attack'}
    end
    return a
end
ComboLabEquipmentAdapter=M
return M
