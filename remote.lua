-- rturtle universal controller
local ROOT = "/rturtle"
local cfg = dofile(ROOT .. "/config.lua")
local PROTOCOL, TOKEN = cfg.PROTOCOL, cfg.TOKEN
local VERSION = "2.4.3"
local modem = false
local selectedId, devices = nil, {}
local seq = 0
local runMode = false

local function prompt()
  write(runMode and "run> " or "> ")
end

for _, side in ipairs({"top","bottom","left","right","front","back"}) do
  if peripheral.getType(side) == "modem" then rednet.open(side); modem = true end
end
if not modem then error("rturtle: no modem attached") end

local function id()
  seq = seq + 1
  return ("%d-%d-%d"):format(os.getComputerID(), os.epoch("utc"), seq)
end

local function packet(kind, fields)
  local p = {protocol=PROTOCOL, token=TOKEN, type=kind, id=id(), sender=os.getComputerID()}
  for k,v in pairs(fields or {}) do p[k]=v end
  return p
end

local function send(kind, fields)
  if not selectedId then print("Connect to a device first: connect <id>"); return end
  rednet.send(selectedId, packet(kind, fields), PROTOCOL)
end

local function dump(v, indent)
  indent = indent or 0
  local pad = string.rep(" ", indent)
  if type(v) ~= "table" then print(pad .. tostring(v)); return end
  -- Compact slot rows without dropping any returned fields.
  if v.slot and (v.empty~=nil or v.name~=nil) then
    local fields={"slot "..tostring(v.slot)}
    for _,k in ipairs({"name","displayName","count","maxCount","empty"}) do
      if v[k]~=nil then fields[#fields+1]=k.."="..tostring(v[k]) end
    end
    print(pad..table.concat(fields," | "))
    return
  end
  for k,x in pairs(v) do
    if type(x) == "table" then
      if #x>0 and type(x[1])=="table" and x[1].slot then
        print(pad..tostring(k)..":")
        for _,row in ipairs(x) do dump(row,indent+2) end
      else
        print(pad .. tostring(k) .. ":"); dump(x, indent+2)
      end
    else print(pad .. tostring(k) .. ": " .. tostring(x)) end
  end
end

local function showHelp()
  print("rturtle universal remote v" .. VERSION)
  print("devices | connect <id> | disconnect | caps | status | inventory")
  print("send <command> [text] | run [sequence] | cancel | help | quit")
  print("Run mode: movement + p<slot> place | m<from>t<to>[c<count>] move | e<slot> equip-right | u unequip-right.")
  print("tc (all turtle slots) | tc<slot> (one slot) | c/c<slot> scan external inventories.")
  print("inv (fast) | inv* (all slots) | fi:<item|#tag|*> (bare item names match any namespace) | c<slot> | s")
  print("g<source-slot>[c<count>][.t<turtle-slot>] | gc<count>f<item-id>[.t<turtle-slot>]")
  print("Examples: p1 | p1u | m1t2 | m1t2c20 | e3 (equip right) | u (unequip right) | tc | tc1 | g1 | g1c20.t2")
end

local function receiveLoop()
  while true do
    local sender, m = rednet.receive(PROTOCOL)
    if type(m) == "table" and m.protocol == PROTOCOL and m.token == TOKEN then
      if m.type == "discovery" then
        devices[sender] = m.device or {}
        print(("\n[DEVICE %d] %s"):format(sender, tostring(m.device and m.device.label or "unnamed")))
        print("  kind: " .. tostring(m.device and m.device.kind or "unknown"))
        print("  version: " .. tostring(m.device and m.device.version or "unknown"))
        if m.device and m.device.capabilities then print("  capabilities: " .. table.concat(m.device.capabilities, ", ")) end
        prompt()
      elseif m.type == "response" then
        print(("\n[%s] from %d · %s"):format(string.upper(tostring(m.status or "response")), sender, tostring(m.command or "")))
        if m.data ~= nil then dump(m.data, 2) end
        if m.error then print("  error: " .. tostring(m.error)) end
        prompt()
      elseif m.type == "event" then
        print(("\n[EVENT %d] %s"):format(sender, tostring(m.event)))
        if m.data then dump(m.data, 2) end
        prompt()
      end
    end
  end
end

local function inputLoop()
  showHelp()
  while true do
    prompt()
    local line = read()
    local cmd, rest = line:match("^(%S+)%s*(.-)$")
    cmd, rest = cmd or "", rest or ""
    if cmd == "quit" then return
    elseif runMode and cmd == "exit" then
      runMode = false
      print("Exited run mode.")
    elseif runMode and cmd == "help" then
      showHelp()
    elseif runMode and (cmd == "cancel" or cmd == "stop") then
      send("cancel", {reason="controller request"})
    elseif runMode and line ~= "" then
      send("request", {command="exec", args={text=line}})
    elseif cmd == "exit" then return
    elseif cmd == "help" then showHelp()
    elseif cmd == "devices" then
      devices = {}
      rednet.broadcast(packet("discover", {}), PROTOCOL)
      print("Discovery broadcast sent; wait a few seconds for replies.")
    elseif cmd == "connect" then
      local n = tonumber(rest)
      if n then selectedId=n; print("Connected target set to " .. n)
      else print("Usage: connect <computer-id>") end
    elseif cmd == "disconnect" then selectedId=nil; print("Target cleared.")
    elseif cmd == "caps" then send("request", {command="capabilities", args={}})
    elseif cmd == "status" then send("request", {command="status", args={}})
    elseif cmd == "inventory" then send("request", {command="inventory", args={}})
    elseif cmd == "cancel" or cmd == "stop" then send("cancel", {reason="controller request"})
    elseif cmd == "run" then
      if rest == "" then
        runMode = true
        print("Run mode enabled. Enter sequences directly; type exit to leave.")
      else
        send("request", {command="exec", args={text=rest}})
      end
    elseif cmd == "send" then
      local name, args = rest:match("^(%S+)%s*(.-)$")
      if name then send("request", {command=name, args={raw=args, text=args}})
      else print("Usage: send <command> [text]") end
    elseif cmd ~= "" then print("Unknown local command. Type help.") end
  end
end

print("rturtle controller v"..VERSION.." | computer "..os.getComputerID())
parallel.waitForAny(inputLoop, receiveLoop)
