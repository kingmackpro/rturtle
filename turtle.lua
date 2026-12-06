-- rturtle CC:Tweaked turtle agent
local ROOT = "/rturtle"
local cfg = dofile(ROOT .. "/config.lua")
local PROTOCOL, TOKEN = cfg.PROTOCOL, cfg.TOKEN
local VERSION = "2.1.4"
local running, cancelRequested = false, false
local activeRequest = nil

local modem = false
for _, side in ipairs({"top","bottom","left","right","front","back"}) do
  if peripheral.getType(side) == "modem" then rednet.open(side); modem = true end
end
if not modem then error("rturtle: no modem attached") end

local function allowed(sender, m)
  if type(m) ~= "table" or m.protocol ~= PROTOCOL or m.token ~= TOKEN then return false end
  if cfg.controller_id and tonumber(cfg.controller_id) then
    return sender == tonumber(cfg.controller_id)
  end
  return true
end

local function msg(kind, fields)
  local p = {protocol=PROTOCOL, token=TOKEN, type=kind, deviceId=os.getComputerID()}
  for k,v in pairs(fields or {}) do p[k]=v end
  return p
end

local function reply(to, requestId, command, status, data, err)
  rednet.send(to, msg("response", {id=requestId, command=command, status=status, data=data, error=err}), PROTOCOL)
end

local function event(to, requestId, name, data)
  rednet.send(to, msg("event", {id=requestId, event=name, data=data}), PROTOCOL)
end

local function inventory()
  local items={}
  for slot=1,16 do
    local d=turtle.getItemDetail(slot)
    if d then items[#items+1]={slot=slot,name=d.name,count=d.count,displayName=d.displayName} end
  end
  return items
end

local function status()
  return {id=os.getComputerID(),label=os.getComputerLabel() or "rturtle agent",
    version=VERSION,fuel=turtle.getFuelLevel(),fuelLimit=turtle.getFuelLimit(),
    running=running,activeRequest=activeRequest,inventory=inventory()}
end

local CAPS={"status","capabilities","inventory","exec","move","turn","get_all","deposit_all","deposit_filter","cancel"}

local function cancelled() return cancelRequested end
local function fuelOK()
  local f=turtle.getFuelLevel()
  return f=="unlimited" or f>0
end

local function moveOne(dir)
  if cancelled() then return false,"Cancelled" end
  if not fuelOK() then return false,"Out of fuel" end
  local move,dig,attack
  if dir=="f" then move,dig,attack=turtle.forward,turtle.dig,turtle.attack
  elseif dir=="b" then move,attack=turtle.back,turtle.attack
  elseif dir=="u" then move,dig,attack=turtle.up,turtle.digUp,turtle.attackUp
  elseif dir=="v" then move,dig,attack=turtle.down,turtle.digDown,turtle.attackDown
  else return false,"Invalid movement direction" end

  -- Only dig when a block is actually present. Calling dig() in an empty
  -- space returns immediately, but retrying it with sleeps made every move slow.
  if dig and dig and (dir=="f" and turtle.detect() or dir=="u" and turtle.detectUp() or dir=="v" and turtle.detectDown()) then
    local detect = dir=="f" and turtle.detect or dir=="u" and turtle.detectUp or turtle.detectDown
    for attempt=1,8 do
      if cancelled() then return false,"Cancelled" end
      if not detect() then break end
      local ok,why=dig()
      if not ok and why=="Unbreakable block detected" then return false,why end
      if detect() then
        attack()
        if attempt<8 then sleep(0.05) end
      end
    end
    if detect() then return false,"Unable to clear block" end
  end
  for attempt=1,3 do
    if cancelled() then return false,"Cancelled" end
    local ok,why=move()
    if ok then return true end
    if why=="Out of fuel" then return false,why end
    if attempt<3 then sleep(0.1) end
  end
  return false,"Movement blocked"
end

local function turn(dir)
  if cancelled() then return false,"Cancelled" end
  if dir=="r" then return turtle.turnRight()
  elseif dir=="l" then return turtle.turnLeft() end
  return false,"Invalid turn direction"
end

local function getAll()
  local moved=0
  for slot=1,16 do
    if cancelled() then return false,"Cancelled" end
    turtle.select(slot)
    while not cancelled() do
      local before=turtle.getItemCount(slot)
      local ok=turtle.suck()
      local after=turtle.getItemCount(slot)
      moved=moved+math.max(0,after-before)
      if not ok or before==after then break end
    end
  end
  return true,{moved=moved}
end

local function depositAll()
  local moved=0
  for slot=1,16 do
    if cancelled() then return false,"Cancelled" end
    turtle.select(slot)
    local before=turtle.getItemCount(slot)
    if before>0 then turtle.drop() end
    moved=moved+before-turtle.getItemCount(slot)
  end
  return true,{moved=moved}
end

local function matches(detail, filter)
  if not detail then return false end
  if detail.name==filter then return true end
  local path=detail.name:match("^[^:]+:(.+)$") or detail.name
  return path==filter
end

local function depositFilter(filter, turtleSlot, count)
  if type(filter)~="string" or filter=="" then return false,"Missing item filter" end
  local first,last=turtleSlot or 1,turtleSlot or 16
  if first<1 or last>16 then return false,"Turtle slot must be 1-16" end
  local remaining=count
  local moved=0
  for slot=first,last do
    if cancelled() then return false,"Cancelled" end
    local detail=turtle.getItemDetail(slot)
    if matches(detail,filter) then
      turtle.select(slot)
      local before=turtle.getItemCount(slot)
      local amount=remaining and math.min(before,remaining) or before
      if amount>0 then turtle.drop(amount) end
      local sent=before-turtle.getItemCount(slot)
      moved=moved+sent
      if remaining then remaining=remaining-sent; if remaining<=0 then break end end
    end
  end
  return true,{moved=moved,filter=filter}
end

local function storage(token)
  if token=="ga" then return getAll() end
  if token=="da" then return depositAll() end
  if token:sub(1,1)=="d" then
    local body=token:sub(2)
    local tslot=tonumber(body:match("%.t(%d+)$") or body:match("t(%d+)$"))
    if tslot then body=body:gsub("%.?t%d+$","") end
    local count=tonumber(body:match("c(%d+)"))
    if count then body=body:gsub("c%d+","",1) end
    local filter=body:match("^f(.+)$")
    if filter then return depositFilter(filter,tslot,count) end
    if body=="" and tslot then
      turtle.select(tslot)
      local before=turtle.getItemCount(tslot)
      if count then turtle.drop(count) else turtle.drop() end
      return true,{moved=before-turtle.getItemCount(tslot)}
    end
    if body:match("^%d+$") then
      return false,"Chest destination slot selection requires an inventory peripheral adapter; use da."
    end
  elseif token:sub(1,1)=="g" then
    return false,"Exact chest-slot or filtered GET needs an inventory-peripheral adapter; use ga."
  end
  return false,"Invalid storage command: "..token
end

local function tokenRun(token,to,requestId)
  if cancelled() then return false,"Cancelled" end
  local n,op=token:match("^(%d+)([fburvl])$")
  if n then
    n=tonumber(n)
    if n<1 or n>256 then return false,"Movement count must be 1-256" end
    for i=1,n do
      local ok,why
      if op=="r" or op=="l" then ok,why=turn(op) else ok,why=moveOne(op) end
      if not ok then return false,why end
    end
    return true,{completed=n}
  end
  if token=="ga" or token=="da" or token:sub(1,1)=="g" or token:sub(1,1)=="d" then
    return storage(token)
  end
  return false,"Unknown sequence token: "..token
end

local function sequence(text,to,requestId)
  if type(text)~="string" or #text>2000 then return false,"Sequence must be <= 2000 characters" end
  local completed=0
  for token in text:gmatch("%S+") do
    if cancelled() then return false,"Cancelled" end
    local ok,data=tokenRun(token,to,requestId)
    if not ok then return false,{failedCommand=token,reason=data,completed=completed} end
    completed=completed+1
    event(to,requestId,"command_complete",{token=token,result=data,completed=completed})
  end
  return true,{completed=completed}
end

local function handleRequest(sender,m)
  local command,args=m.command,m.args or {}
  local rid=m.id
  if running then reply(sender,rid,command,"error",nil,"Agent is busy"); return end

  if command=="status" then reply(sender,rid,command,"success",status())
  elseif command=="capabilities" then
    reply(sender,rid,command,"success",{kind="mining_turtle",version=VERSION,capabilities=CAPS,
      notes={"ga/da use normal suck/drop","filtered deposits supported","exact chest slots and filtered GET need an inventory adapter"}})
  elseif command=="inventory" then reply(sender,rid,command,"success",inventory())
  elseif command=="get_all" then
    local ok,data=getAll(); reply(sender,rid,command,ok and "success" or "error",ok and data or nil,ok and nil or data)
  elseif command=="deposit_all" then
    local ok,data=depositAll(); reply(sender,rid,command,ok and "success" or "error",ok and data or nil,ok and nil or data)
  elseif command=="deposit_filter" then
    local ok,data=depositFilter(args.filter,args.slot,args.count)
    reply(sender,rid,command,ok and "success" or "error",ok and data or nil,ok and nil or data)
  elseif command=="turn" then
    local ok,why=turn(args.direction); reply(sender,rid,command,ok and "success" or "error",ok and {turned=args.direction} or nil,ok and nil or why)
  elseif command=="move" then
    local count=math.max(1,math.min(256,tonumber(args.count) or 1))
    for i=1,count do
      local ok,why=moveOne(args.direction)
      if not ok then reply(sender,rid,command,"error",{completed=i-1},why); return end
      event(sender,rid,"progress",{completed=i,total=count})
    end
    reply(sender,rid,command,"success",{moved=count})
  elseif command=="exec" then
    running=true; cancelRequested=false; activeRequest=rid
    event(sender,rid,"started",{sequence=args.text or args.raw or ""})
    local done=false
    local jobOK,jobResult,jobError
    parallel.waitForAny(
      function()
        local callOK,a,b=pcall(sequence,args.text or args.raw or "",sender,rid)
        if callOK then jobOK,jobResult,jobError=a,b,nil
        else jobOK,jobError=false,tostring(a) end
        done=true
      end,
      function()
        while not done do
          local from,incoming=rednet.receive(PROTOCOL,0.2)
          if from and allowed(from,incoming) then
            if incoming.type=="cancel" then
              cancelRequested=true
              event(from,incoming.id,"cancel_ack",{activeRequest=rid})
            elseif incoming.type=="request" and incoming.command=="status" then
              reply(from,incoming.id,"status","success",status())
            elseif incoming.type=="request" and incoming.command=="capabilities" then
              reply(from,incoming.id,"capabilities","success",{kind="mining_turtle",version=VERSION,capabilities=CAPS})
            end
          end
        end
      end
    )
    running=false; activeRequest=nil
    if jobOK then reply(sender,rid,command,"success",jobResult)
    else
      local detail=jobError or jobResult
      reply(sender,rid,command,"error",type(detail)=="table" and detail or nil,
        type(detail)=="table" and (detail.reason or detail.failedCommand) or detail)
    end
    cancelRequested=false
  else
    reply(sender,rid,command,"error",nil,"Unknown command: "..tostring(command))
  end
end

print("rturtle turtle agent v"..VERSION.." | computer "..os.getComputerID())
while true do
  local sender,m=rednet.receive(PROTOCOL)
  if allowed(sender,m) then
    if m.type=="discover" then
      rednet.send(sender,msg("discovery",{id=m.id,device={kind="mining_turtle",
        label=os.getComputerLabel() or "Mining Turtle",version=VERSION,capabilities=CAPS}}),PROTOCOL)
    elseif m.type=="cancel" then
      if running then cancelRequested=true; event(sender,m.id,"cancel_ack",{activeRequest=activeRequest})
      else reply(sender,m.id,"cancel","success",{running=false}) end
    elseif m.type=="request" then handleRequest(sender,m) end
  end
end
