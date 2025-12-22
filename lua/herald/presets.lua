local M = {}

M.presets = {
  default = {}, -- Uses default config
  
  minimal = {
    position = "top_right",
    border = "none",
    show_icons = false,
    show_git_branch = false,
    show_diagnostics = false,
    margin = 0,
    winblend = 20,
  },
  
  informative = {
    position = "bottom_right",
    border = "double",
    show_git_branch = true,
    show_diagnostics = true,
    show_modified = true,
    show_readonly = true,
    filename_mode = "relative",
  },
  
  modern = {
    position = "top_center",
    border = "rounded",
    winblend = 10,
    show_git_branch = true,
    show_diagnostics = true,
    use_filetype_color = true,
    filename_mode = "short_path",
    branch_padding = "  ",
  },
  
  badge = {
    position = "top_right",
    border = "rounded",
    winblend = 10,
    margin = 2,
    show_icons = true,
  },
  
  ghost = {
    position = "bottom_center",
    border = "none",
    winblend = 60,
    show_icons = true,
  }
}

return M
