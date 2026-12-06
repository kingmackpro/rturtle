-- rturtle setup manager
local BASE="https://raw.githubusercontent.com/kingmackpro/rturtle/main/"
local ROOT="/rturtle"
local VERSION="2.1.2"
local FILES={"remote.lua","turtle.lua","boot.lua","version.txt"}

local function pause()
  print("")
  write("Press Enter to continue...")
  read()
end

local function loadConfig()
  if not fs.exists(ROOT.."/config.lua") then return nil end
  local ok,cfg=pcall(dofile,ROOT.."/config.lua")
  if ok and type(cfg)=="table" then return cfg end
  return nil
end

local function saveConfig(cfg)
  fs.makeDir(ROOT)
  local h=fs.open(ROOT.."/config.lua","w")
  h.write("return "..textutils.serialize(cfg).."\n")
  h.close()
end

local function download(path,dest)
  local response,err=http.get(BASE..path)
  if not response then return false,err or "HTTP request failed" end
  local body=response.readAll()
  response.close()
  if not body or body=="" then return false,"Empty download: "..path end
  local h=fs.open(dest,"w")
  if not h then return false,"Cannot write "..dest end
  h.write(body); h.close()
  return true
end

local function installStartup()
  local startup="/startup.lua"
  local backup="/startup.lua.rturtle-backup"
  local marker="-- rturtle managed startup"
  if fs.exists(startup) then
    local h=fs.open(startup,"r")
    local first=h.readLine() or ""
    h.close()
    if first~=marker and not fs.exists(backup) then
      fs.copy(startup,backup)
      print("Existing startup.lua backed up to "..backup)
    end
  end
  local h=fs.open(startup,"w")
  h.write(marker.."\nshell.run('/rturtle/boot.lua')\n")
  h.close()
end

local function updateFiles()
  fs.makeDir(ROOT)
  for _,name in ipairs(FILES) do
    write("Downloading "..name.." ... ")
    local ok,err=download(name,ROOT.."/"..name)
    if ok then print("OK") else print("FAILED: "..tostring(err)); return false end
  end

  -- Download the manager to a temporary file first. Replacing the currently
  -- running setup.lua directly can leave the installed copy stale or truncated.
  write("Downloading setup.lua ... ")
  local temp=ROOT.."/setup.lua.new"
  local ok,err=download("setup.lua",temp)
  if not ok then
    if fs.exists(temp) then fs.delete(temp) end
    print("FAILED: "..tostring(err))
    return false
  end
  local current=ROOT.."/setup.lua"
  if fs.exists(current) then fs.delete(current) end
  fs.move(temp,current)
  print("OK")
  return true
end

local function configure(existing)
  local cfg=existing or {PROTOCOL="remote_system_v2"}
  print("\nConfiguration")
  print("Role: 1) Advanced Computer remote  2) Turtle agent")
  write("Role ["..(cfg.role=="turtle" and "2" or "1").."]: ")
  local role=read()
  if role=="" then role=cfg.role=="turtle" and "2" or "1" end
  if role=="1" then cfg.role="remote"
  elseif role=="2" then cfg.role="turtle"
  else print("Invalid role."); return nil end

  write("Shared token ["..(cfg.TOKEN and "saved" or "not set").."] (blank keeps current): ")
  local token=read()
  if token~="" then cfg.TOKEN=token end
  if not cfg.TOKEN or cfg.TOKEN=="" then print("A shared token is required."); return nil end
  cfg.PROTOCOL="remote_system_v2"

  if cfg.role=="turtle" then
    write("Allowed controller computer ID (blank = any matching-token controller) ["..tostring(cfg.controller_id or "any").."]: ")
    local controller=read()
    if controller=="any" or controller=="*" then
      cfg.controller_id=nil
    elseif controller~="" then
      local n=tonumber(controller)
      if not n then print("Controller ID must be numeric, or enter 'any'."); return nil end
      cfg.controller_id=n
    end
  else
    cfg.controller_id=nil
  end

  saveConfig(cfg)
  print("Configuration saved. Updates will preserve this file.")
  return cfg
end

local function uninstall()
  print("\nThis removes rturtle files and its managed startup entry.")
  write("Type UNINSTALL to confirm: ")
  if read()~="UNINSTALL" then print("Cancelled."); return end
  if fs.exists("/startup.lua") then
    local h=fs.open("/startup.lua","r")
    local first=h.readLine() or ""
    h.close()
    if first=="-- rturtle managed startup" then fs.delete("/startup.lua") end
  end
  if fs.exists("/startup.lua.rturtle-backup") then
    if fs.exists("/startup.lua") then fs.delete("/startup.lua") end
    fs.move("/startup.lua.rturtle-backup","/startup.lua")
    print("Previous startup.lua restored.")
  end
  if fs.exists(ROOT) then fs.delete(ROOT) end
  print("rturtle uninstalled. Setup program can be run again to reinstall.")
end

local function main()
  print("rturtle Setup v"..VERSION)
  print("1) Install / Update")
  print("2) Configure")
  print("3) Uninstall")
  print("4) Exit")
  write("> ")
  local choice=read()
  if choice=="1" then
    local cfg=loadConfig()
    if not cfg then cfg=configure(nil); if not cfg then pause(); return end end
    if not updateFiles() then print("Update failed. Existing config was preserved."); pause(); return end
    -- The just-downloaded setup is stored for later maintenance.
    installStartup()
    print("\nInstalled/updated successfully.")
    print("Role: "..cfg.role.." | version "..VERSION)
    print("Startup is enabled. Use setup.lua later to configure, update, or uninstall.")
    print("Config preserved at "..ROOT.."/config.lua")
    pause()
  elseif choice=="2" then
    local cfg=configure(loadConfig())
    if cfg then
      if not fs.exists(ROOT.."/boot.lua") then
        print("Runtime not installed yet. Choose Install / Update next.")
      end
    end
    pause()
  elseif choice=="3" then uninstall(); pause()
  else print("Goodbye.") end
end

main()
