if vim.g.loaded_herald == 1 then
  return
end
vim.g.loaded_herald = 1

local actions =
  { show = "enable", enable = "enable", hide = "disable", disable = "disable", toggle = "toggle", refresh = "refresh" }

vim.api.nvim_create_user_command("Herald", function(opts)
  local action = actions[opts.args:lower()]
  if action then
    require("herald")[action]()
  else
    print("Usage: :Herald [show|hide|toggle|refresh]")
  end
end, {
  nargs = 1,
  complete = function()
    return { "show", "hide", "toggle", "refresh", "enable", "disable" }
  end,
})

for _, name in ipairs({ "Show", "Hide", "Toggle", "Refresh" }) do
  vim.api.nvim_create_user_command("Herald" .. name, "Herald " .. name, {})
end
