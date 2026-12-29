local M = {}
local api, fn = vim.api, vim.fn

local config = {
  position = "top_right",
  margin = 1,
  min_width = 15,
  border = "none",
  winblend = 0,
  zindex = 50,
  highlight_group = "Normal",
  border_highlight = "Normal",
  update_delay = 10,
  truncate_start = false,
  filename_mode = "name",
  show_icons = true,
  icon_padding = " ",
  show_modified = true,
  modified_sign = " [+]",
  show_readonly = true,
  readonly_sign = " [RO]",
  show_git_branch = false,
  branch_padding = " ",
  show_diagnostics = false,
  diagnostic_signs = { error = " E:", warn = " W:", info = " I:", hint = " H:" },
  use_filetype_color = true,
  modified_hl = "MatchParen",
  custom_formatter = nil, -- function(chunks, buf) -> chunks, each { text = string, hl = string? }
  excluded_filetypes = {
    "NvimTree",
    "neo-tree",
    "packer",
    "qf",
    "help",
    "man",
    "lspinfo",
    "spectre_panel",
    "tsplayground",
    "DressingSelect",
    "TelescopePrompt",
  },
  excluded_buftypes = { "nofile", "prompt", "popup", "quickfix", "terminal" },
}

local enabled = true
local labels = {} -- window -> { win, buf, chunks } of its label
local namespace = api.nvim_create_namespace("HeraldIcons")
local timer = (vim.uv or vim.loop).new_timer()
local has_icons, devicons = pcall(require, "nvim-web-devicons")

local function truncate(name, max)
  if fn.strdisplaywidth(name) <= max then
    return name
  end
  local ext = config.truncate_start and fn.fnamemodify(name, ":e") or ""
  local room = max - fn.strdisplaywidth(ext) - 4
  if ext ~= "" and room > 0 then
    local stem = fn.fnamemodify(name, ":r")
    return "..." .. fn.strcharpart(stem, math.max(0, fn.strchars(stem) - room)) .. "." .. ext
  end
  local dots = max > 3 and "..." or ""
  local length = fn.strchars(name)
  while fn.strdisplaywidth(fn.strcharpart(name, 0, length)) > max - #dots do
    length = length - 1
  end
  return fn.strcharpart(name, 0, length) .. dots
end

local function display_name(path)
  local mode, name = config.filename_mode, fn.fnamemodify(path, ":t")
  if mode == "absolute" then
    name = path
  elseif mode == "relative" then
    name = fn.fnamemodify(path, ":.")
  elseif mode == "short_path" then
    name = fn.fnamemodify(path, ":."):gsub("//+", "/"):gsub("^/", ""):gsub("([^/][\128-\191]*)[^/]*/", "%1/")
  end
  return name ~= "" and name or fn.fnamemodify(path, ":p:h:t")
end

local function get_chunks(buf, max_width)
  local path, bo = api.nvim_buf_get_name(buf), vim.bo[buf]
  if path == "" then
    if bo.buftype ~= "" then
      return {}
    end
    return { { text = "[No Name]" .. (bo.filetype ~= "" and "." .. bo.filetype or "") } }
  end

  local name = {}
  local chunks = { name }

  if config.show_icons and has_icons then
    local icon, hl = devicons.get_icon(fn.fnamemodify(path, ":t"), fn.fnamemodify(path, ":e"), { default = true })
    if icon then
      table.insert(chunks, 1, { text = icon .. config.icon_padding, hl = hl })
      name.hl = config.use_filetype_color and hl or nil
    end
  end
  if bo.modified and config.modified_hl then
    name.hl = config.modified_hl
  end

  local status = (config.show_modified and bo.modified and config.modified_sign or "")
    .. (config.show_readonly and bo.readonly and config.readonly_sign or "")
  table.insert(chunks, { text = status })

  local branch = config.show_git_branch and (vim.b[buf].gitsigns_head or vim.b[buf].git_branch) or ""
  table.insert(chunks, { text = branch ~= "" and config.branch_padding .. "(" .. branch .. ")" or "" })

  if config.show_diagnostics then
    for severity, kind in ipairs({ "Error", "Warn", "Info", "Hint" }) do
      local count = #vim.diagnostic.get(buf, { severity = severity })
      if count > 0 then
        table.insert(chunks, { text = config.diagnostic_signs[kind:lower()] .. count, hl = "Diagnostic" .. kind })
      end
    end
  end

  local room = max_width - 3
  for _, chunk in ipairs(chunks) do
    room = room - fn.strdisplaywidth(chunk.text or "")
  end
  name.text = truncate(display_name(path), math.max(1, room))
  return chunks
end

local function format_chunks(buf, max_width)
  local chunks = get_chunks(buf, max_width)
  if #chunks > 0 and type(config.custom_formatter) == "function" then
    local ok, custom = pcall(config.custom_formatter, chunks, buf)
    chunks = ok and type(custom) == "table" and custom or chunks
  end
  return chunks
end

local function close(win)
  local label = labels[win]
  if label then
    pcall(api.nvim_buf_delete, label.buf, { force = true }) -- closes the window too
    if not api.nvim_win_is_valid(label.win) then
      labels[win] = nil
    end
  end
end

local function open(win, win_config)
  local buf = api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = "wipe"
  win_config.noautocmd = true -- otherwise opening a label draws again and leaves a second one
  local ok, float = pcall(api.nvim_open_win, buf, false, win_config)
  if not ok then
    pcall(api.nvim_buf_delete, buf, { force = true })
    return
  end
  vim.w[float].is_herald_label = true
  vim.wo[float].winhighlight = ("Normal:%s,FloatBorder:%s"):format(config.highlight_group, config.border_highlight)
  if config.winblend > 0 then
    vim.wo[float].winblend = config.winblend
  end
  labels[win] = { win = float, buf = buf }
  return labels[win]
end

local function draw(win)
  local buf, win_width = api.nvim_win_get_buf(win), api.nvim_win_get_width(win)
  local hidden = win_width < config.min_width
    or vim.tbl_contains(config.excluded_buftypes, vim.bo[buf].buftype)
    or vim.tbl_contains(config.excluded_filetypes, vim.bo[buf].filetype)
  local chunks = hidden and {} or format_chunks(buf, win_width)
  if #chunks == 0 then
    return close(win)
  end

  local text = ""
  for _, chunk in ipairs(chunks) do
    text = text .. chunk.text
  end

  local width = fn.strdisplaywidth(text)
  local bottom = config.position:find("^bottom_") ~= nil
  local col, side = win_width - config.margin, "E"
  if config.position:find("_left$") then
    col, side = config.margin, "W"
  elseif config.position:find("_center$") then
    col, side = (win_width - width) / 2, "W"
  end
  local win_config = {
    relative = "win",
    win = win,
    row = bottom and api.nvim_win_get_height(win) - 1 or 0,
    col = col,
    anchor = (bottom and "S" or "N") .. side,
    width = width,
    height = 1,
    style = "minimal",
    focusable = false,
    zindex = config.zindex,
    border = config.border,
  }

  local label = labels[win]
  if label and api.nvim_win_is_valid(label.win) then
    pcall(api.nvim_win_set_config, label.win, win_config)
  else
    label = open(win, win_config)
  end
  if not label or vim.deep_equal(label.chunks, chunks) then
    return
  end

  label.chunks = vim.deepcopy(chunks)
  api.nvim_buf_set_lines(label.buf, 0, -1, false, { text })
  api.nvim_buf_clear_namespace(label.buf, namespace, 0, -1)
  local start = 0
  for _, chunk in ipairs(chunks) do
    local stop = start + #chunk.text
    if chunk.hl and stop > start then
      api.nvim_buf_set_extmark(label.buf, namespace, 0, start, { end_col = stop, hl_group = chunk.hl })
    end
    start = stop
  end
end

local function draw_all()
  if not enabled or package.loaded["herald"] ~= M then -- hidden, or replaced by a reload
    return
  end
  local wins = api.nvim_tabpage_list_wins(0)
  for win in pairs(labels) do
    if not vim.tbl_contains(wins, win) then
      close(win)
    end
  end
  for _, win in ipairs(wins) do
    -- "autocmd" is a short-lived window that Neovim uses for events of hidden buffers
    if api.nvim_win_is_valid(win) and fn.win_gettype(win) ~= "autocmd" then
      draw(win)
    end
  end
end

local function draw_later()
  timer:start(config.update_delay, 0, vim.schedule_wrap(draw_all))
end

function M.setup(opts)
  opts = opts or {}
  local preset = require("herald.presets")[opts.preset] or {}
  config = vim.tbl_deep_extend("force", config, preset, opts)

  if fn.hlexists(config.highlight_group) == 0 then
    api.nvim_set_hl(0, config.highlight_group, { fg = "#FFFFFF", ctermfg = 15 })
  end

  local group = api.nvim_create_augroup("WinFileOverlay", { clear = true })

  -- Labels made with other settings, or before a reload of the plugin
  for _, win in ipairs(api.nvim_list_wins()) do
    if api.nvim_win_is_valid(win) and vim.w[win].is_herald_label then
      pcall(api.nvim_win_close, win, true)
    end
  end

  local function on(events, callback, pattern)
    api.nvim_create_autocmd(events, { group = group, pattern = pattern, callback = callback })
  end

  on({ "BufEnter", "WinEnter", "BufWinEnter", "TabEnter", "DiagnosticChanged", "ColorScheme" }, draw_all)
  on({ "VimResized", "WinResized", "WinNew", "BufRead", "BufNewFile", "BufFilePost" }, draw_later)
  on({ "BufLeave", "WinLeave", "BufWipeout" }, draw_later)
  on("OptionSet", draw_all, { "modified", "readonly" })
  if fn.exists("##BufModifiedSet") == 1 then -- before Neovim 0.13
    on("BufModifiedSet", draw_all)
  end
  on("WinClosed", function(event)
    close(tonumber(event.match))
  end)

  draw_all()
end

function M.enable()
  enabled = true
  draw_all()
  print("Herald overlay enabled")
end

function M.disable()
  enabled = false
  for win in pairs(labels) do
    close(win)
  end
  print("Herald overlay disabled")
end

function M.toggle()
  if enabled then
    M.disable()
  else
    M.enable()
  end
end

M.refresh = draw_all

function M.get_config()
  return vim.deepcopy(config)
end

return M
