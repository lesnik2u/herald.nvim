local M = {}

-- Configuration
local config = {
  -- Positioning & Layout
  position = "top_right",   -- "top_left", "top_center", "top_right", "bottom_left", "bottom_center", "bottom_right"
  margin = 1,               -- Margin from the edge (replaces right_margin)
  min_width = 15,           -- Minimum window width to show overlay
  
  -- Visuals
  border = "none",            -- "none", "single", "double", "rounded", "solid", "shadow"
  winblend = 0,               -- Transparency (0-100)
  zindex = 50,                -- Stacking order relative to other floating windows
  highlight_group = "Normal", -- Base highlight group for the overlay text & background
  border_highlight = "Normal", -- Highlight group for the border (defaults to match content)
  
  -- Behavior
  update_delay = 10,          -- Debounce delay in milliseconds
  
  -- Filename formatting
  max_filename_length = 25, -- Maximum filename length before truncation
  truncate_start = false,   -- If true, truncate from start, else from end
  show_extension = true,    -- Always show file extension
  filename_mode = "name",   -- "name", "relative", "absolute", "short_path"
  
  -- Icons & Status
  show_icons = true,          -- Show filetype icons
  icon_padding = " ",         -- Padding between icon and filename
  show_modified = true,       -- Show status when modified
  modified_sign = " [+]",     -- Sign for modified buffers
  show_readonly = true,       -- Show status when read-only
  readonly_sign = " [RO]",    -- Sign for read-only buffers
  
  -- Git
  show_git_branch = false,    -- Show git branch
  branch_padding = " ",       -- Padding before branch name
  
  -- Diagnostics
  show_diagnostics = false,   -- Show diagnostics (LSP)
  diagnostic_signs = {
    error = " E:",
    warn = " W:",
    info = " I:",
    hint = " H:",
  },
  
  -- Dynamic Highlighting
  use_filetype_color = true,  -- Color the filename with the filetype icon color
  modified_hl = "MatchParen", -- HL group for modified filenames
  
  -- Advanced
  custom_formatter = nil,     -- Function(chunks, buf) -> chunks. Allows full control over the content.
  
  debug = false,              -- Set to true to see debug info
  excluded_filetypes = {
    "NvimTree", "neo-tree", "packer", "qf", "help", "man", "lspinfo", 
    "spectre_panel", "tsplayground", "DressingSelect", "TelescopePrompt"
  },
  excluded_buftypes = {
    "nofile", "prompt", "popup", "quickfix", "terminal"
  }
}

local win_info = {}
local debounce_timer = nil
local devicons = nil
local enabled = true
local icon_cache = {}

-- Try to load devicons
pcall(function()
  devicons = require("nvim-web-devicons")
end)

-- Utility function to check if buffer should be excluded
local function should_exclude_buffer(buf)
  if not vim.api.nvim_buf_is_valid(buf) then return true end

  local buftype = vim.api.nvim_get_option_value("buftype", { buf = buf })
  local filetype = vim.api.nvim_get_option_value("filetype", { buf = buf })

  for _, excluded_buftype in ipairs(config.excluded_buftypes) do
    if buftype == excluded_buftype then return true end
  end
  for _, excluded_filetype in ipairs(config.excluded_filetypes) do
    if filetype == excluded_filetype then return true end
  end
  return false
end

local function truncate_filename(filename, max_length)
  local display_width = vim.fn.strdisplaywidth(filename)
  if display_width <= max_length then return filename end

  if config.truncate_start then
    local ext = vim.fn.fnamemodify(filename, ":e")
    if ext ~= "" then
      ext = "." .. ext
      local ext_width = vim.fn.strdisplaywidth(ext)
      local ellipsis_width = 3
      local available = max_length - ext_width - ellipsis_width
      if available > 0 then
        local name = vim.fn.fnamemodify(filename, ":r")
        local name_chars = vim.fn.strchars(name)
        local start_pos = math.max(1, name_chars - available + 1)
        local truncated = string.sub(name, vim.fn.byteidx(name, start_pos - 1) + 1)
        return "..." .. truncated .. ext
      end
    end
  end

  if max_length > 3 then
    local target_width = max_length - 3
    local byte_pos = 1
    local current_width = 0
    while byte_pos <= #filename do
      local char = string.sub(filename, byte_pos, byte_pos)
      local char_width = vim.fn.strdisplaywidth(char)
      if current_width + char_width > target_width then break end
      current_width = current_width + char_width
      byte_pos = byte_pos + 1
    end
    return string.sub(filename, 1, byte_pos - 1) .. "..."
  else
    local byte_pos = 1
    local current_width = 0
    while byte_pos <= #filename and current_width < max_length do
      local char = string.sub(filename, byte_pos, byte_pos)
      local char_width = vim.fn.strdisplaywidth(char)
      if current_width + char_width > max_length then break end
      current_width = current_width + char_width
      byte_pos = byte_pos + 1
    end
    return string.sub(filename, 1, byte_pos - 1)
  end
end

local function shorten_path(path)
  local parts = vim.split(path, "/")
  local num_parts = #parts
  if num_parts <= 1 then return path end
  local result = ""
  for i = 1, num_parts - 1 do
    local part = parts[i]
    if part ~= "" then result = result .. string.sub(part, 1, 1) .. "/" end
  end
  result = result .. parts[num_parts]
  return result
end

local function get_formatted_filename(buf, mode)
  local fullpath = vim.api.nvim_buf_get_name(buf)
  if mode == "name" then return vim.fn.fnamemodify(fullpath, ":t")
  elseif mode == "relative" then return vim.fn.fnamemodify(fullpath, ":.")
  elseif mode == "absolute" then return fullpath
  elseif mode == "short_path" then
    local rel = vim.fn.fnamemodify(fullpath, ":.")
    return shorten_path(rel)
  end
  return vim.fn.fnamemodify(fullpath, ":t")
end

local function get_git_branch(buf)
  local head = vim.b[buf].gitsigns_head
  if head then return head end
  head = vim.b[buf].git_branch
  if head then return head end
  return nil
end

local function get_diagnostics(buf)
  if not config.show_diagnostics then return {} end
  
  local counts = { error = 0, warn = 0, info = 0, hint = 0 }
  local diagnostics = vim.diagnostic.get(buf)
  
  for _, d in ipairs(diagnostics) do
    if d.severity == vim.diagnostic.severity.ERROR then counts.error = counts.error + 1
    elseif d.severity == vim.diagnostic.severity.WARN then counts.warn = counts.warn + 1
    elseif d.severity == vim.diagnostic.severity.INFO then counts.info = counts.info + 1
    elseif d.severity == vim.diagnostic.severity.HINT then counts.hint = counts.hint + 1
    end
  end

  local parts = {}
  if counts.error > 0 then table.insert(parts, { text = config.diagnostic_signs.error .. counts.error, hl = "DiagnosticError" }) end
  if counts.warn > 0 then table.insert(parts, { text = config.diagnostic_signs.warn .. counts.warn, hl = "DiagnosticWarn" }) end
  if counts.info > 0 then table.insert(parts, { text = config.diagnostic_signs.info .. counts.info, hl = "DiagnosticInfo" }) end
  if counts.hint > 0 then table.insert(parts, { text = config.diagnostic_signs.hint .. counts.hint, hl = "DiagnosticHint" }) end
  
  return parts
end

-- Returns a list of chunks: { {text, hl}, {text, hl}, ... }
local function get_display_chunks(buf, max_width)
  local fullpath = vim.api.nvim_buf_get_name(buf)
  local chunks = {}

  if fullpath == "" then
    local buftype = vim.api.nvim_get_option_value("buftype", { buf = buf })
    if buftype == "" then
      local filetype = vim.api.nvim_get_option_value("filetype", { buf = buf })
      if filetype ~= "" then
        table.insert(chunks, { text = "[No Name]." .. filetype })
      else
        table.insert(chunks, { text = "[No Name]" })
      end
    else
      return nil
    end
  else
    local filename = get_formatted_filename(buf, config.filename_mode)
    if filename == "" then filename = vim.fn.fnamemodify(fullpath, ":p:h:t") end
    
    -- Icon
    local icon = ""
    local icon_hl = nil
    if config.show_icons and devicons then
      local ext = vim.fn.fnamemodify(fullpath, ":e")
      local filename_only = vim.fn.fnamemodify(fullpath, ":t")
      local cache_key = filename_only -- Use filename as key since some icons depend on full name (Dockerfile)
      
      if icon_cache[cache_key] then
        icon = icon_cache[cache_key].icon
        icon_hl = icon_cache[cache_key].hl
      else
        icon, icon_hl = devicons.get_icon(filename_only, ext, { default = true })
        if icon then
          icon = icon .. config.icon_padding
          icon_cache[cache_key] = { icon = icon, hl = icon_hl }
        else
          icon = ""
          icon_cache[cache_key] = { icon = "", hl = nil }
        end
      end
      
      if icon ~= "" then
        table.insert(chunks, { text = icon, hl = icon_hl })
      end
    end

    -- Prepare extra info to calculate space
    local status_text = ""
    local is_modified = vim.api.nvim_get_option_value("modified", { buf = buf })
    if config.show_modified and is_modified then status_text = status_text .. config.modified_sign end
    if config.show_readonly and vim.api.nvim_get_option_value("readonly", { buf = buf }) then status_text = status_text .. config.readonly_sign end
    
    local branch_text = ""
    if config.show_git_branch then
      local branch = get_git_branch(buf)
      if branch and branch ~= "" then branch_text = config.branch_padding .. "(" .. branch .. ")" end
    end
    
    local diag_chunks = get_diagnostics(buf)
    
    -- Calculate consumed width
    local used_width = vim.fn.strdisplaywidth(icon or "") + vim.fn.strdisplaywidth(config.icon_padding)
    used_width = used_width + vim.fn.strdisplaywidth(status_text) + vim.fn.strdisplaywidth(branch_text)
    for _, dc in ipairs(diag_chunks) do used_width = used_width + vim.fn.strdisplaywidth(dc.text) end
    
    -- Truncate filename
    local max_filename_len = math.max(1, max_width - used_width - 2) -- -2 safety
    local display_name = truncate_filename(filename, max_filename_len)
    
    -- Filename HL
    local filename_hl = nil
    if is_modified and config.modified_hl then filename_hl = config.modified_hl
    elseif config.use_filetype_color then filename_hl = icon_hl
    end
    
    table.insert(chunks, { text = display_name, hl = filename_hl })
    table.insert(chunks, { text = status_text })
    table.insert(chunks, { text = branch_text })
    for _, dc in ipairs(diag_chunks) do table.insert(chunks, dc) end
  end
  
  -- Apply user customization if provided
  if config.custom_formatter and type(config.custom_formatter) == "function" then
    local success, new_chunks = pcall(config.custom_formatter, chunks, buf)
    if success and type(new_chunks) == "table" then
      chunks = new_chunks
    end
  end
  
  return chunks
end

local function close_float(win_id)
  -- 1. Clean up based on internal state
  local info = win_info[win_id]
  if info then
    if info.float_win and vim.api.nvim_win_is_valid(info.float_win) then
      pcall(vim.api.nvim_win_close, info.float_win, true)
    end
    if info.float_buf and vim.api.nvim_buf_is_valid(info.float_buf) then
      pcall(vim.api.nvim_buf_delete, info.float_buf, { force = true })
    end
  end
  
  -- 2. Aggressive cleanup: Check window variable in case internal state was stale
  -- This handles the "ghost" case where we lost track of the float but it's still attached
  if vim.api.nvim_win_is_valid(win_id) then
    local success, attached_float = pcall(vim.api.nvim_win_get_var, win_id, "herald_win_id")
    if success and attached_float and vim.api.nvim_win_is_valid(attached_float) then
      -- Verify this isn't the same one we just closed (to avoid redundant calls, though pcall makes it safe)
      if not info or info.float_win ~= attached_float then
        pcall(vim.api.nvim_win_close, attached_float, true)
      end
    end
  end
  
  win_info[win_id] = nil
end

local function draw_label(win_id)
  if not vim.api.nvim_win_is_valid(win_id) then
    win_info[win_id] = nil
    return
  end

  local buf = vim.api.nvim_win_get_buf(win_id)
  if should_exclude_buffer(buf) then
    close_float(win_id)
    return
  end

  local win_width = vim.api.nvim_win_get_width(win_id)
  local win_height = vim.api.nvim_win_get_height(win_id)
  
  if win_width < config.min_width then
    close_float(win_id)
    return
  end

  local chunks = get_display_chunks(buf, win_width)
  if not chunks or #chunks == 0 then
    close_float(win_id)
    return
  end

  -- Combine text
  local full_text = ""
  for _, c in ipairs(chunks) do full_text = full_text .. c.text end
  local width = vim.fn.strdisplaywidth(full_text)

  local prev = win_info[win_id]
  local float_win = prev and prev.float_win
  local float_buf = prev and prev.float_buf

  -- Robustness check: Look for orphaned window via window variable
  local existing_float_id = nil
  pcall(function() existing_float_id = vim.api.nvim_win_get_var(win_id, "herald_win_id") end)

  if existing_float_id and vim.api.nvim_win_is_valid(existing_float_id) then
    if float_win and float_win ~= existing_float_id then
      pcall(vim.api.nvim_win_close, float_win, true)
      float_win = existing_float_id
      local success, b = pcall(vim.api.nvim_win_get_buf, float_win)
      if success then float_buf = b else float_buf = nil end
    elseif not float_win then
      float_win = existing_float_id
      local success, b = pcall(vim.api.nvim_win_get_buf, float_win)
      if success then float_buf = b else float_win = nil end 
    end
  end

  if float_win and not vim.api.nvim_win_is_valid(float_win) then float_win = nil; float_buf = nil end
  if not float_buf or not vim.api.nvim_buf_is_valid(float_buf) then float_buf = vim.api.nvim_create_buf(false, true) end

  -- OPTIMIZATION: Only write to buffer if text changed
  local needs_redraw = true
  if prev and prev.display == full_text and prev.float_buf == float_buf then
    needs_redraw = false
  end

  if needs_redraw then
    vim.api.nvim_buf_set_lines(float_buf, 0, -1, false, { full_text })

    -- Apply highlights
    local ns_id = vim.api.nvim_create_namespace("HeraldIcons")
    vim.api.nvim_buf_clear_namespace(float_buf, ns_id, 0, -1)
    
    local current_col = 0
    for _, c in ipairs(chunks) do
      local text_len = #c.text
      if c.hl and text_len > 0 then
        vim.api.nvim_buf_set_extmark(float_buf, ns_id, 0, current_col, {
          end_col = current_col + text_len,
          hl_group = c.hl,
        })
      end
      current_col = current_col + text_len
    end
  end

  -- Calculate Position
  local row, col, anchor
  local margin = config.margin or config.right_margin or 1
  
  if config.position == "top_left" then
    row = 0
    col = margin
    anchor = "NW"
  elseif config.position == "top_center" then
    row = 0
    col = (win_width - width) / 2
    anchor = "NW"
  elseif config.position == "bottom_left" then
    row = win_height - 1
    col = margin
    anchor = "SW"
  elseif config.position == "bottom_center" then
    row = win_height - 1
    col = (win_width - width) / 2
    anchor = "SW"
  elseif config.position == "bottom_right" then
    row = win_height - 1
    col = win_width - margin
    anchor = "SE"
  else -- top_right (default)
    row = 0
    col = win_width - margin
    anchor = "NE"
  end

  local win_config = {
    relative = 'win',
    win = win_id,
    row = row,
    col = col,
    width = width,
    height = 1,
    anchor = anchor,
    style = 'minimal',
    focusable = false,
    zindex = config.zindex,
    border = config.border,
  }

  -- Pre-cleanup: "Search and Destroy" any other floats attached to this window
  -- This handles the case where a split/layout change left a ghost behind that we lost track of.
  -- We iterate all floats, find ones attached to *this* win_id, and if it's not our `float_win`, kill it.
  local all_floats = vim.api.nvim_tabpage_list_wins(0)
  for _, f_win in ipairs(all_floats) do
    if f_win ~= float_win then -- Don't kill the one we are about to update
      local f_config = vim.api.nvim_win_get_config(f_win)
      if f_config.relative == 'win' and f_config.win == win_id then
        -- Check if it looks like ours (e.g. check a window var we set)
        -- Or just checking relative=win + win=win_id might be too aggressive if other plugins use floats?
        -- Let's check for our specific window variable "is_herald_label" which we will set.
        local is_ours = false
        pcall(function() is_ours = vim.api.nvim_win_get_var(f_win, "is_herald_label") end)
        
        if is_ours then
           pcall(vim.api.nvim_win_close, f_win, true)
        end
      end
    end
  end

  if float_win then
    pcall(vim.api.nvim_win_set_config, float_win, win_config)
    pcall(vim.api.nvim_win_set_buf, float_win, float_buf)
  else
    local success, res = pcall(vim.api.nvim_open_win, float_buf, false, win_config)
    if success then
      float_win = res
      -- Mark the float as ours for the Search & Destroy logic
      pcall(vim.api.nvim_win_set_var, float_win, "is_herald_label", true)
      -- Mark the parent window with the float ID for recovery
      pcall(vim.api.nvim_win_set_var, win_id, "herald_win_id", float_win)
      
      -- Construct winhl string: "Normal:ContentHL,FloatBorder:BorderHL"
      local winhl = "Normal:" .. config.highlight_group
      local border_hl = config.border_highlight or config.highlight_group
      winhl = winhl .. ",FloatBorder:" .. border_hl
      
      vim.api.nvim_set_option_value("winhl", winhl, { win = float_win })
      
      if config.winblend > 0 then
        vim.api.nvim_set_option_value("winblend", config.winblend, { win = float_win })
      end
    else
      return
    end
  end

  win_info[win_id] = { display = full_text, float_win = float_win, float_buf = float_buf, buf = buf }
end

local function update_all_windows(immediate, target_buf)
  if not immediate and debounce_timer then debounce_timer:stop() end
  local update_fn = function()
    if not enabled then return end -- Don't update if disabled
    local current_wins = {}
    for _, win_id in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
      current_wins[win_id] = true
      
      -- Optimization: If target_buf is specified, only update windows showing that buffer
      if target_buf then
        local win_buf = vim.api.nvim_win_get_buf(win_id)
        if win_buf == target_buf then
          draw_label(win_id)
        end
      else
        draw_label(win_id)
      end
    end
    -- Clean up implies we should check all windows, but if we are targeting a specific buffer,
    -- we might miss cleanup. However, buffer updates rarely cause window closures.
    -- To be safe, we only skip cleanup if targeting a buffer.
    if not target_buf then
      for win_id, _ in pairs(win_info) do
        if not current_wins[win_id] then close_float(win_id) end
      end
    end
    debounce_timer = nil
  end
  if immediate then update_fn() else debounce_timer = vim.defer_fn(update_fn, config.update_delay) end
end


function M.setup(opts)
  opts = opts or {}
  local presets = require("herald.presets")
  
  -- Apply preset if specified
  if opts.preset and presets.presets[opts.preset] then
    config = vim.tbl_deep_extend("force", config, presets.presets[opts.preset])
  end
  
  config = vim.tbl_deep_extend("force", config, opts)

  if vim.fn.hlexists(config.highlight_group) == 0 then
    vim.api.nvim_set_hl(0, config.highlight_group, { fg = "#FFFFFF", bg = "Normal", ctermfg = 15 })
  end

  local group = vim.api.nvim_create_augroup("WinFileOverlay", { clear = true })
  
  vim.api.nvim_create_autocmd({ "VimResized", "WinResized" }, { group = group, callback = function() update_all_windows(false) end })
  vim.api.nvim_create_autocmd({ "BufEnter", "WinEnter", "BufWinEnter", "TabEnter" }, { group = group, callback = function() update_all_windows(true) end })
  
  -- Optimized: Only update windows displaying the modified buffer
  -- (Neovim 0.13 replaced BufModifiedSet with OptionSet)
  local has_event = vim.fn.exists("##BufModifiedSet") == 1
  vim.api.nvim_create_autocmd(has_event and "BufModifiedSet" or "OptionSet", {
    group = group,
    pattern = has_event and "*" or "modified",
    callback = function(args)
      update_all_windows(true, args.buf > 0 and args.buf or vim.api.nvim_get_current_buf())
    end
  })
  
  vim.api.nvim_create_autocmd("OptionSet", { group = group, pattern = "readonly", callback = function() update_all_windows(true) end })
  
  -- Optimized: Only update for the specific buffer with diagnostics
  vim.api.nvim_create_autocmd("DiagnosticChanged", { 
    group = group, 
    callback = function(args) 
      update_all_windows(true, args.buf) 
    end 
  })
  
  -- Handle colorscheme changes to ensure highlights are correct
  vim.api.nvim_create_autocmd("ColorScheme", {
    group = group,
    callback = function()
      -- Clear icon cache as colors might have changed
      icon_cache = {}
      -- Force full redraw
      update_all_windows(true)
    end
  })
  
  vim.api.nvim_create_autocmd({ "BufLeave", "WinLeave", "WinClosed", "BufWipeout" }, {
    group = group,
    callback = function(ev)
      if ev.event == "WinClosed" and ev.match then
        local win_id = tonumber(ev.match)
        if win_id then close_float(win_id) end
      else
        update_all_windows(false)
      end
    end,
  })
  
  vim.api.nvim_create_autocmd("WinNew", { group = group, callback = function() vim.defer_fn(function() update_all_windows(true) end, 50) end })
  vim.api.nvim_create_autocmd({ "BufRead", "BufNewFile", "BufFilePost" }, { group = group, callback = function() update_all_windows(false) end })
  
  update_all_windows(true)
end

-- Enable overlays
function M.enable()
  enabled = true
  update_all_windows(true)
  print("Herald overlay enabled")
end

-- Disable overlays
function M.disable()
  enabled = false
  for win_id, _ in pairs(win_info) do
    close_float(win_id)
  end
  print("Herald overlay disabled")
end

-- Toggle function
function M.toggle()
  if enabled then
    M.disable()
  else
    M.enable()
  end
end


function M.refresh() update_all_windows(true) end
function M.get_config() return vim.deepcopy(config) end

return M
