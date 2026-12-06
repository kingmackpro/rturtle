-- rturtle CC:Tweaked turtle agent
local ROOT = "/rturtle"
local cfg = dofile(ROOT .. "/config.lua")
local PROTOCOL, TOKEN = cfg.PROTOCOL, cfg.TOKEN
local VERSION = "2.4.2"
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
    items[#items+1]={slot=slot,empty=d==nil,name=d and d.name or nil,
      displayName=d and d.displayName or nil,count=d and d.count or 0,
      maxCount=d and d.maxCount or nil}
  end
  return items
end

local function status()
  return {id=os.getComputerID(),label=os.getComputerLabel() or "rturtle agent",
    version=VERSION,fuel=turtle.getFuelLevel(),fuelLimit=turtle.getFuelLimit(),
    running=running,activeRequest=activeRequest,inventory=inventory()}
end

local CAPS={"status","capabilities","inventory","exec","move","turn","place","inventory_move","equip_left","unequip_left","get_all","deposit_all","deposit_filter",
  "inventory_inspect","inventory_find","inventory_check","inventory_space","turtle_inventory_find","get_filter","dig","move_dig","cancel"}

local function cancelled() return cancelRequested end
local function fuelOK()
  local f=turtle.getFuelLevel()
  return f=="unlimited" or f>0
end

local function directionFunctions(dir)
  if dir=="f" then return turtle.forward,turtle.detect,turtle.dig,turtle.attack
  elseif dir=="b" then return turtle.back,nil,nil,turtle.attack
  elseif dir=="u" then return turtle.up,turtle.detectUp,turtle.digUp,turtle.attackUp
  elseif dir=="v" then return turtle.down,turtle.detectDown,turtle.digDown,turtle.attackDown end
  return nil,nil,nil,nil
end

-- Normal movement is deliberately non-destructive: blocks stop the turtle.
local function moveOne(dir)
  if cancelled() then return false,"Cancelled" end
  if not fuelOK() then return false,"Out of fuel" end
  local move,_,_,attack=directionFunctions(dir)
  if not move then return false,"Invalid movement direction" end
  for attempt=1,3 do
    if cancelled() then return false,"Cancelled" end
    local ok,why=move()
    if ok then return true end
    if why=="Out of fuel" then return false,why end
    if attack then attack() end
    if attempt<3 then sleep(0.1) end
  end
  return false,"Movement blocked (digging is disabled for normal movement)"
end

-- Explicit dig removes the block in one direction without moving the turtle.
local function digOne(dir)
  if cancelled() then return false,"Cancelled" end
  local _,detect,dig=directionFunctions(dir)
  if not detect or not dig then return false,"Dig direction must be f, u, or v" end
  if not detect() then return true,{dug=false,direction=dir,reason="No block detected"} end
  for attempt=1,8 do
    if cancelled() then return false,"Cancelled" end
    local ok,why=dig()
    if not ok and why=="Unbreakable block detected" then return false,why end
    if not detect() then return true,{dug=ok,direction=dir} end
    if attempt<8 then sleep(0.05) end
  end
  return false,"Unable to dig block"
end

-- Move-and-dig is opt-in and repeats the dig/move cycle for each step.
local function moveDigOne(dir)
  local ok,data=digOne(dir)
  if not ok then return false,data end
  return moveOne(dir)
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

local function normalizeFilter(filter)
  if type(filter)~="string" then return filter end
  filter=filter:lower()
  if filter=="" or filter=="*" then return filter end
  if filter:sub(1,1)=="#" then
    local tag=filter:sub(2)
    if tag~="" and not tag:find(":",1,true) then return "#minecraft:"..tag end
    return filter
  end
  -- Keep unqualified names unqualified: they match the path portion of any
  -- namespace (minecraft:dirt, create:dirt, etc.).
  return filter
end

local function matches(detail, filter)
  if not detail or type(detail.name)~="string" then return false end
  filter=normalizeFilter(filter)
  if filter=="*" then return true end
  if filter:sub(1,1)=="#" then
    local tag=filter:sub(2)
    return type(detail.tags)=="table" and detail.tags[tag]==true
  end
  local itemName=detail.name:lower()
  if filter:find(":",1,true) then return itemName==filter end
  local path=itemName:match("^[^:]+:(.+)$") or itemName
  return path==filter
end

local function inventoryPeripherals()
  local found={}
  for _,name in ipairs(peripheral.getNames()) do
    if peripheral.hasType(name,"inventory") then
      local wrapped=peripheral.wrap(name)
      if wrapped and type(wrapped.size)=="function" and type(wrapped.list)=="function" then
        found[#found+1]={name=name,inv=wrapped}
      end
    end
  end
  table.sort(found,function(a,b) return a.name<b.name end)
  return found
end

local function turtleStorage()
  for _,name in ipairs(peripheral.getNames()) do
    if peripheral.hasType(name,"turtle_storage") then
      local wrapped=peripheral.wrap(name)
      if wrapped and type(wrapped.pushItems)=="function" and type(wrapped.list)=="function" then
        return name,wrapped
      end
    end
  end
  return nil,nil
end

local function slotLimit(inv,slot,detail)
  if type(inv.getItemLimit)=="function" then
    local ok,value=pcall(inv.getItemLimit,slot)
    if ok and type(value)=="number" then return value end
  end
  if detail and type(detail.maxCount)=="number" then return detail.maxCount end
  return 64
end

local function inspectInventories(includeEmpty)
  local result={}
  for _,entry in ipairs(inventoryPeripherals()) do
    local okSize,size=pcall(entry.inv.size)
    local okList,items=pcall(entry.inv.list)
    if okSize and type(size)=="number" and okList and type(items)=="table" then
      local slots,occupied,total={},0,0
      -- Iterate only occupied entries. Do not walk every slot in large vaults.
      for slot,item in pairs(items) do
        occupied=occupied+1
        total=total+(item.count or 0)
        if #slots<120 then slots[#slots+1]={slot=slot,name=item.name,count=item.count or 0} end
      end
      if includeEmpty then
        for slot=1,size do
          if not items[slot] then slots[#slots+1]={slot=slot,name=nil,count=0} end
        end
      end
      table.sort(slots,function(a,b) return a.slot<b.slot end)
      result[#result+1]={name=entry.name,size=size,occupied=occupied,totalItems=total,
        empty=size-occupied,slots=slots,truncated=occupied>#slots,reported=#slots}
    end
  end
  return result
end

local function findItems(filter)
  if type(filter)~="string" or filter=="" then return false,"Usage: fi:<item-id|#tag|*>" end
  filter=normalizeFilter(filter)
  local results,total={},0
  local wantsTags=filter:sub(1,1)=="#"
  for _,entry in ipairs(inventoryPeripherals()) do
    local ok,items=pcall(entry.inv.list)
    if ok and type(items)=="table" then
      for slot,item in pairs(items) do
        local matched=false
        if filter=="*" then
          matched=true
        elseif wantsTags then
          if type(entry.inv.getItemDetail)=="function" then
            local good,detail=pcall(entry.inv.getItemDetail,slot)
            matched=good and matches(detail,filter) or false
          end
        else
          -- list() already includes the registry name; avoid an extra peripheral
          -- call for every occupied slot during ordinary exact-ID searches.
          matched=matches(item,filter)
        end
        if matched then
          results[#results+1]={inventory=entry.name,slot=slot,name=item.name,count=item.count}
          total=total+(item.count or 0)
        end
      end
    end
  end
  table.sort(results,function(a,b) if a.inventory==b.inventory then return a.slot<b.slot end return a.inventory<b.inventory end)
  return true,{filter=filter,matches=results,total=total}
end

local function checkSlot(slot)
  if slot<1 then return false,"Slot must be 1 or greater" end
  local results={}
  for _,entry in ipairs(inventoryPeripherals()) do
    local ok,size=pcall(entry.inv.size)
    if ok and slot<=size then
      local good,items=pcall(entry.inv.list)
      if good and type(items)=="table" then
        local item=items[slot]
        results[#results+1]={inventory=entry.name,slot=slot,empty=item==nil,
          name=item and item.name or nil,count=item and item.count or 0}
      end
    end
  end
  return true,{slot=slot,results=results}
end

local function checkAllSlots()
  local results={}
  local MAX_REPORTED=120
  for _,entry in ipairs(inventoryPeripherals()) do
    local ok,size=pcall(entry.inv.size)
    local good,items=pcall(entry.inv.list)
    if ok and type(size)=="number" and good and type(items)=="table" then
      local slots,occupied={},0
      for slot,item in pairs(items) do
        occupied=occupied+1
        if #slots<MAX_REPORTED then
          slots[#slots+1]={slot=slot,empty=false,name=item.name,count=item.count or 0}
        end
      end
      table.sort(slots,function(x,y) return x.slot<y.slot end)
      results[#results+1]={inventory=entry.name,size=size,occupied=occupied,
        empty=math.max(0,size-occupied),slots=slots,
        truncated=occupied>#slots,reported=#slots}
    end
  end
  return true,{inventories=results,note="c reports occupied slots only; at most 120 per inventory. Use inv for a compact overview."}
end

local function inventorySpace()
  local result,total,empty,partial= {},0,0,0
  for _,entry in ipairs(inventoryPeripherals()) do
    local ok,size=pcall(entry.inv.size)
    local good,items=pcall(entry.inv.list)
    if ok and type(size)=="number" and good and type(items)=="table" then
      local occupied,freeKnown,partialHere=0,0,0
      for _,item in pairs(items) do
        occupied=occupied+1
        local limit=item.maxCount or 64
        local free=math.max(0,limit-(item.count or 0))
        freeKnown=freeKnown+free
        if free>0 then partialHere=partialHere+1 end
      end
      local emptySlots=math.max(0,size-occupied)
      local estimatedFree=freeKnown+(emptySlots*64)
      total=total+estimatedFree
      empty=empty+emptySlots
      partial=partial+partialHere
      result[#result+1]={inventory=entry.name,size=size,occupied=occupied,
        emptySlots=emptySlots,partialSlots=partialHere,estimatedFree=estimatedFree,
        freeInOccupiedSlots=freeKnown}
    end
  end
  return {inventories=result,totalEstimatedFree=total,emptySlots=empty,
    partialSlots=partial,capacityNote="Empty slots estimated at 64 items each."}
end

local function turtleCapacity(itemName,destSlot,itemMax)
  local slots={}
  if destSlot then
    local detail=turtle.getItemDetail(destSlot)
    if detail and detail.name~=itemName then return 0 end
    local limit=detail and detail.maxCount or itemMax or 64
    return math.max(0,limit-(detail and detail.count or 0))
  end
  local total=0
  for slot=1,16 do
    local detail=turtle.getItemDetail(slot)
    if not detail then
      total=total+(itemMax or 64)
    elseif detail.name==itemName then
      total=total+math.max(0,(detail.maxCount or 64)-detail.count)
    end
  end
  return total
end


local function wiredModemName()
  for _,side in ipairs({"top","bottom","left","right","front","back"}) do
    if peripheral.getType(side)=="modem" then
      local m=peripheral.wrap(side)
      if m and type(m.isWireless)=="function" and type(m.getNameLocal)=="function" then
        local okWireless,wireless=pcall(m.isWireless)
        if okWireless and not wireless then
          local okName,name=pcall(m.getNameLocal)
          if okName and type(name)=="string" and name~="" then return name end
        end
      end
    end
  end
  return nil
end

-- Legacy GET commands read an exact slot from the inventory directly in front.
-- The front inventory pushes directly into this turtle over a wired modem.
local function getSourceSlot(sourceSlot,count,destSlot)
  if sourceSlot<1 then return false,"Source slot must be 1 or greater" end
  if destSlot and (destSlot<1 or destSlot>16 or destSlot%1~=0) then
    return false,"Turtle destination slot must be 1-16"
  end
  local source=peripheral.wrap("front")
  if not source or not peripheral.hasType("front","inventory")
      or type(source.list)~="function" or type(source.pushItems)~="function" then
    return false,"Legacy GET needs an inventory directly in front of the turtle"
  end
  local okSize,size=pcall(source.size)
  if not okSize or type(size)~="number" or sourceSlot>size then
    return false,"Source slot is outside the front inventory"
  end
  local okList,items=pcall(source.list)
  if not okList or type(items)~="table" then return false,"Could not read front inventory" end
  local item=items[sourceSlot]
  if not item then return true,{moved=0,sourceSlot=sourceSlot,reason="Source slot is empty"} end
  local amount=count or item.count
  if amount<1 or amount%1~=0 then return false,"Count must be a positive whole number" end
  amount=math.min(amount,item.count or 0)
  local modemName=wiredModemName()
  if not modemName then
    return false,"Exact-slot GET needs a wired modem on the turtle. Wireless modems cannot transfer inventory items."
  end
  local before=destSlot and turtle.getItemCount(destSlot) or nil
  local callOK,moved=pcall(source.pushItems,modemName,sourceSlot,amount,destSlot)
  if not callOK then return false,"Inventory transfer failed: "..tostring(moved) end
  moved=tonumber(moved) or 0
  return true,{moved=moved,requested=amount,sourceSlot=sourceSlot,
    destinationSlot=destSlot or "any",item=item.name,complete=moved==amount}
end

local function getFiltered(filter,count,destSlot)
  if type(filter)~="string" or filter=="" then return false,"Missing item filter" end
  filter=normalizeFilter(filter)
  count=tonumber(count)
  if not count or count<1 or count%1~=0 then return false,"Item count must be a positive whole number" end
  if destSlot and (destSlot<1 or destSlot>16 or destSlot%1~=0) then return false,"Turtle destination slot must be 1-16" end
  local modemName=wiredModemName()
  if not modemName then
    return false,"Filtered GET needs a wired modem on the turtle. Wireless modems cannot transfer inventory items."
  end
  local sources=inventoryPeripherals()
  if #sources==0 then return false,"No compatible inventory peripherals found. Connect inventories through wired modems or attach one directly." end

  local moved,remaining=0,count
  for _,entry in ipairs(sources) do
    if remaining<=0 then break end
    local ok,items=pcall(entry.inv.list)
    if ok and type(items)=="table" then
      for sourceSlot,item in pairs(items) do
        if remaining<=0 then break end
        local detail=item
        if type(entry.inv.getItemDetail)=="function" then
          local good,value=pcall(entry.inv.getItemDetail,sourceSlot)
          if good and value then detail=value end
        end
        if matches(detail,filter) then
          local turtleFree=turtleCapacity(item.name,destSlot,detail and detail.maxCount)
          local amount=math.min(remaining,item.count or 0,turtleFree)
          if amount>0 then
            local pushedOK,pushed=pcall(entry.inv.pushItems,modemName,sourceSlot,amount,destSlot)
            if pushedOK and type(pushed)=="number" and pushed>0 then
              moved=moved+pushed
              remaining=remaining-pushed
            end
          end
        end
      end
    end
  end
  return true,{moved=moved,requested=count,remaining=remaining,filter=filter,
    destinationSlot=destSlot or "any",complete=remaining==0}
end

local function depositFilter(filter, turtleSlot, count)
  if type(filter)~="string" or filter=="" then return false,"Missing item filter" end
  filter=normalizeFilter(filter)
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

-- Turtle-local inventory operations. These never inspect or alter the right upgrade.
local function turtleFindItems(filter)
  if type(filter)~="string" or filter=="" then
    return false,"Usage: tcf:<item-id|#tag|*>"
  end
  filter=normalizeFilter(filter)
  local results,total= {},0
  for slot=1,16 do
    local detail=turtle.getItemDetail(slot)
    if matches(detail,filter) then
      results[#results+1]={slot=slot,name=detail.name,
        displayName=detail.displayName,count=detail.count or 0,
        maxCount=detail.maxCount}
      total=total+(detail.count or 0)
    end
  end
  return true,{filter=filter,matches=results,total=total,slotsMatched=#results}
end

local function turtleSlotInfo(slot)
  if slot<1 or slot>16 or slot%1~=0 then return false,"Turtle slot must be 1-16" end
  local item=turtle.getItemDetail(slot)
  return true,{slot=slot,empty=item==nil,name=item and item.name or nil,
    displayName=item and item.displayName or nil,count=item and item.count or 0,
    maxCount=item and item.maxCount or nil}
end

local function moveInventory(fromSlot,count,toSlot)
  if fromSlot<1 or fromSlot>16 or fromSlot%1~=0 then return false,"Source slot must be 1-16" end
  if toSlot<1 or toSlot>16 or toSlot%1~=0 then return false,"Destination slot must be 1-16" end
  if fromSlot==toSlot then return false,"Source and destination slots must be different" end
  local source=turtle.getItemDetail(fromSlot)
  if not source then return true,{moved=0,reason="Source slot is empty",from=fromSlot,to=toSlot} end
  local amount=count or source.count
  if amount<1 or amount%1~=0 then return false,"Count must be a positive whole number" end
  local dest=turtle.getItemDetail(toSlot)
  if dest and dest.name~=source.name then return false,"Destination contains a different item" end
  local limit=(dest and dest.maxCount) or source.maxCount or 64
  local room=math.max(0,limit-(dest and dest.count or 0))
  amount=math.min(amount,source.count,room)
  if amount<=0 then return true,{moved=0,reason="Destination slot is full",from=fromSlot,to=toSlot} end
  local sourceBefore=turtle.getItemCount(fromSlot)
  local destBefore=dest and dest.count or 0
  turtle.select(fromSlot)
  local ok,why=turtle.transferTo(toSlot,amount)
  local sourceAfter=turtle.getItemCount(fromSlot)
  local destAfter=turtle.getItemCount(toSlot)
  local moved=math.max(0,sourceBefore-sourceAfter)
  return true,{moved=moved,from=fromSlot,to=toSlot,item=source.name,
    destinationCountBefore=destBefore,destinationCountAfter=destAfter,
    success=ok,reason=why}
end

local function placeBlock(slot,dir)
  if slot<1 or slot>16 or slot%1~=0 then return false,"Slot must be 1-16" end
  local item=turtle.getItemDetail(slot)
  if not item then return false,"Selected source slot is empty" end
  turtle.select(slot)
  local ok,why
  if dir=="u" then ok,why=turtle.placeUp()
  elseif dir=="d" then ok,why=turtle.placeDown()
  elseif dir=="f" or dir==nil then ok,why=turtle.place()
  else return false,"Place direction must be f, u, or d" end
  if not ok then return false,why or "Could not place block" end
  return true,{placed=true,slot=slot,item=item.name,direction=dir or "f"}
end

local function leftIsModem()
  if peripheral.getType("left")=="modem" then
    local modemPeripheral=peripheral.wrap("left")
    if modemPeripheral and type(modemPeripheral.isWireless)=="function" then
      local ok,isWireless=pcall(modemPeripheral.isWireless)
      if ok and isWireless then return true end
    end
    -- Treat every modem on the left as protected, even if its wireless state
    -- cannot be read. The right side is never queried for equipment actions.
    return true
  end
  return false
end

local function equipLeft(slot)
  if slot<1 or slot>16 or slot%1~=0 then return false,"Slot must be 1-16" end
  if leftIsModem() then return false,"Left-side modem is protected; equip/unequip is disabled" end
  local item=turtle.getItemDetail(slot)
  if not item then return false,"Selected inventory slot is empty" end
  if item.name:lower():find("wireless_modem",1,true) then
    return false,"Wireless modems are protected and cannot be equipped by rturtle"
  end
  turtle.select(slot)
  local ok,why=turtle.equipLeft()
  if not ok then return false,why or "Could not equip left attachment; it may be occupied or incompatible" end
  return true,{equipped=true,side="left",slot=slot,item=item.name}
end

local function unequipLeft()
  if leftIsModem() then return false,"Left-side modem is protected; unequip is disabled" end
  local emptySlot
  for slot=1,16 do if not turtle.getItemDetail(slot) then emptySlot=slot; break end end
  if not emptySlot then return false,"Turtle inventory is full; free one slot before unequipping" end
  turtle.select(emptySlot)
  local ok,why=turtle.equipLeft()
  if not ok then return false,why or "Could not unequip left attachment" end
  local returned=turtle.getItemDetail(emptySlot)
  if not returned then return false,"No attachment was returned to inventory" end
  return true,{unequipped=true,side="left",slot=emptySlot,item=returned.name}
end

local function storage(token)
  local equipSlot=tonumber(token:match("^e(%d+)$"))
  if equipSlot then return equipLeft(equipSlot) end
  if token=="u" then return unequipLeft() end
  if token=="tc" then return true,{slots=inventory(),totalSlots=16} end
  local digDir,digCount=token:match("^([fuv])d(%d+)$")
  if digDir then
    digCount=tonumber(digCount)
    if digCount<1 or digCount>256 then return false,"Dig count must be 1-256" end
    local result
    for i=1,digCount do
      local ok,data=digOne(digDir)
      if not ok then return false,{completed=i-1,reason=data} end
      result=data
    end
    return true,{completed=digCount,direction=digDir,last=result}
  end
  local moveDigDir,moveDigCount=token:match("^([fuv])md(%d+)$")
  if moveDigDir then
    moveDigCount=tonumber(moveDigCount)
    if moveDigCount<1 or moveDigCount>256 then return false,"Move-dig count must be 1-256" end
    for i=1,moveDigCount do
      local ok,data=moveDigOne(moveDigDir)
      if not ok then return false,{completed=i-1,reason=data} end
    end
    return true,{moved=moveDigCount,direction=moveDigDir,digging=true}
  end
  local turtleCheck=tonumber(token:match("^tc(%d+)$"))
  if turtleCheck then return turtleSlotInfo(turtleCheck) end
  if token=="ga" then return getAll() end
  if token=="da" then return depositAll() end
  if token=="inv" then return true,{inventories=inspectInventories(false),detail="occupied slots only"} end
  if token=="inv*" then return true,{inventories=inspectInventories(true),detail="all slots including empty"} end
  if token=="s" then return true,inventorySpace() end
  if token=="c" then return checkAllSlots() end
  local slot=tonumber(token:match("^c(%d+)$"))
  if slot then return checkSlot(slot) end
  local placeSlot,placeDir=token:match("^p(%d+)([fud]?)$")
  if placeSlot then return placeBlock(tonumber(placeSlot),placeDir~="" and placeDir or "f") end
  local moveFrom,moveRest=token:match("^m(%d+)(.*)$")
  if moveFrom then
    local countText,destText
    destText,countText=moveRest:match("^t(%d+)c(%d+)$")
    if not destText then
      countText,destText=moveRest:match("^c(%d+)t(%d+)$")
    end
    if not destText then destText=moveRest:match("^t(%d+)$") end
    if not destText then return false,"Move syntax: m<source>t<destination>[c<count>] (example m1t2 or m1t2c20)" end
    return moveInventory(tonumber(moveFrom),countText and tonumber(countText) or nil,tonumber(destText))
  end
  local turtleFilter=token:match("^tcf:(.+)$")
  if turtleFilter then return turtleFindItems(turtleFilter) end
  local filter=token:match("^fi:(.+)$")
  if filter then return findItems(filter) end
  local count,item,dest=token:match("^gc(%d+)f(.+)$")
  if count then
    local tslot=tonumber(item:match("%.t(%d+)$"))
    if tslot then item=item:gsub("%.t%d+$","") end
    return getFiltered(item,tonumber(count),tslot)
  end
  -- Restored legacy GET syntax: g<source-slot>[c<count>][.t<turtle-slot>]
  local sourceSlot,suffix=token:match("^g(%d+)(.*)$")
  if sourceSlot then
    sourceSlot=tonumber(sourceSlot)
    local countText
    local afterCount=suffix:match("^c(%d+)(.*)$")
    if afterCount then
      countText,suffix=suffix:match("^c(%d+)(.*)$")
    end
    local destText=suffix:match("^%.t(%d+)$")
    if suffix~="" and not destText then
      return false,"Invalid GET syntax. Use g<source-slot>[c<count>][.t<turtle-slot>]."
    end
    return getSourceSlot(sourceSlot,countText and tonumber(countText) or nil,
      destText and tonumber(destText) or nil)
  end
  if token:sub(1,1)=="d" then
    local body=token:sub(2)
    local tslot=tonumber(body:match("%.t(%d+)$") or body:match("t(%d+)$"))
    if tslot then body=body:gsub("%.?t%d+$","") end
    local n=tonumber(body:match("^c(%d+)"))
    if n then body=body:gsub("^c%d+","",1) end
    local itemFilter=body:match("^f(.+)$")
    if itemFilter then return depositFilter(itemFilter,tslot,n) end
    if body=="" and tslot then
      turtle.select(tslot)
      local before=turtle.getItemCount(tslot)
      if n then turtle.drop(n) else turtle.drop() end
      return true,{moved=before-turtle.getItemCount(tslot)}
    end
    if body:match("^%d+$") then return false,"Chest destination slot selection requires an inventory peripheral adapter; use da." end
  end
  if token:sub(1,1)=="g" then return false,"Invalid GET syntax. Use gc<count>f<item-id>[.t<turtle-slot>]." end
  return false,"Invalid storage/inventory command: "..token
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
  if token=="tc" or token:match("^tc%d+$") or token:match("^p%d+[fud]?$") or token:match("^m%d+") or token:match("^e%d+$") or token=="u" or token=="ga" or token=="da" or token=="inv" or token=="inv*" or token=="s" or token=="c" or token:match("^c%d+$")
    or token:match("^[fuv]d%d*$") or token:match("^[fuv]md%d*$") or token:match("^fi:") or token:match("^tcf:") or token:match("^gc") or token:sub(1,1)=="g" or token:sub(1,1)=="d" or token:match("^e%d+$") or token=="u" then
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
      notes={"ga/da use normal suck/drop","filtered GET uses wired inventory-to-turtle transfers; legacy g<slot> commands use the front inventory","inv/fi/cN/s inspect compatible inventory peripherals"}})
  elseif command=="inventory" then reply(sender,rid,command,"success",{slots=inventory(),totalSlots=16})
  elseif command=="dig" then
    local ok,data=digOne(args.direction or "f"); reply(sender,rid,command,ok and "success" or "error",ok and data or nil,ok and nil or data)
  elseif command=="move_dig" then
    local direction=args.direction or "f"
    local count=math.max(1,math.min(256,tonumber(args.count) or 1))
    for i=1,count do local ok,why=moveDigOne(direction); if not ok then reply(sender,rid,command,"error",{completed=i-1},why); return end end
    reply(sender,rid,command,"success",{moved=count,digging=true})
  elseif command=="place" then
    local ok,data=placeBlock(tonumber(args.slot) or 0,args.direction or "f")
    reply(sender,rid,command,ok and "success" or "error",ok and data or nil,ok and nil or data)
  elseif command=="inventory_move" then
    local ok,data=moveInventory(tonumber(args.from) or 0,tonumber(args.count),tonumber(args.to) or 0)
    reply(sender,rid,command,ok and "success" or "error",ok and data or nil,ok and nil or data)
  elseif command=="equip_left" then
    local ok,data=equipLeft(tonumber(args.slot) or 0)
    reply(sender,rid,command,ok and "success" or "error",ok and data or nil,ok and nil or data)
  elseif command=="unequip_left" then
    local ok,data=unequipLeft()
    reply(sender,rid,command,ok and "success" or "error",ok and data or nil,ok and nil or data)
  elseif command=="inventory_inspect" then reply(sender,rid,command,"success",{inventories=inspectInventories(false),detail="occupied slots only"})
  elseif command=="inventory_find" then
    local ok,data=findItems(args.filter); reply(sender,rid,command,ok and "success" or "error",ok and data or nil,ok and nil or data)
  elseif command=="turtle_inventory_find" then
    local ok,data=turtleFindItems(args.filter); reply(sender,rid,command,ok and "success" or "error",ok and data or nil,ok and nil or data)
  elseif command=="inventory_check" then
    local ok,data=checkSlot(tonumber(args.slot) or 0); reply(sender,rid,command,ok and "success" or "error",ok and data or nil,ok and nil or data)
  elseif command=="inventory_space" then reply(sender,rid,command,"success",inventorySpace())
  elseif command=="get_filter" then
    local ok,data=getFiltered(args.filter,args.count,args.destinationSlot)
    reply(sender,rid,command,ok and "success" or "error",ok and data or nil,ok and nil or data)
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
