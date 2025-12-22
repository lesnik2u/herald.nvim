if vim.g.loaded_herald == 1 then
  return
end
vim.g.loaded_herald = 1

local function herald_cmd(opts)
  local arg = opts.args:lower()
  local herald = require("herald")
  
  if arg == "toggle" then
    herald.toggle()
  elseif arg == "show" or arg == "enable" then
    herald.enable()
  elseif arg == "hide" or arg == "disable" then
    herald.disable()
  elseif arg == "refresh" then
    herald.refresh()
  else
    print("Usage: :Herald [show|hide|toggle|refresh]")
  end
end

-- Main command with subcommands
vim.api.nvim_create_user_command("Herald", herald_cmd, {
  nargs = 1,
  complete = function()
    return { "show", "hide", "toggle", "refresh", "enable", "disable" }
  end,
})

-- Convenience commands
vim.api.nvim_create_user_command("HeraldToggle", function() require("herald").toggle() end, {})
vim.api.nvim_create_user_command("HeraldShow", function() require("herald").enable() end, {})
vim.api.nvim_create_user_command("HeraldHide", function() require("herald").disable() end, {})
vim.api.nvim_create_user_command("HeraldRefresh", function() require("herald").refresh() end, {})