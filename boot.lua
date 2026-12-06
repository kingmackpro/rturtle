-- rturtle boot dispatcher. Config is preserved during updates.
local root="/rturtle"
if not fs.exists(root.."/config.lua") then error("rturtle config missing. Run setup.lua.") end
local ok,cfg=pcall(dofile,root.."/config.lua")
if not ok or type(cfg)~="table" then error("Invalid rturtle config. Run setup.lua -> Configure.") end
if cfg.role=="remote" then shell.run(root.."/remote.lua")
elseif cfg.role=="turtle" then shell.run(root.."/turtle.lua")
else error("Unknown rturtle role in config. Run setup.lua -> Configure.") end
