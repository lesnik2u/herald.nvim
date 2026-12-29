-- Run with: nvim -l tests/run.lua
vim.opt.runtimepath:prepend(vim.fn.getcwd())
vim.cmd.runtime("plugin/herald.lua")
vim.o.swapfile = false
vim.o.columns = 80
vim.o.lines = 24

local dir = vim.fn.fnamemodify(vim.fn.tempname(), ":h")
vim.cmd.cd(dir)
dir = vim.fn.getcwd()

local failed = 0
print = function() end

package.loaded["nvim-web-devicons"] = {
  get_icon = function(name)
    return name:sub(1, 1):upper(), "DevIconTest"
  end,
}

local herald = require("herald")
local defaults = herald.get_config()
defaults.custom_formatter = false

local function setup(opts)
  herald.setup(defaults)
  herald.setup(opts)
end

-- The labels on a window: a list of { text, hls, cfg, win }
local function labels(win)
  win = win or vim.api.nvim_get_current_win()
  local found = {}
  for _, float in ipairs(vim.api.nvim_list_wins()) do
    local cfg = vim.api.nvim_win_get_config(float)
    for _, key in ipairs({ "row", "col" }) do -- Neovim 0.9 wraps these numbers
      cfg[key] = type(cfg[key]) == "table" and cfg[key][false] or cfg[key]
    end
    if cfg.relative == "win" and cfg.win == win then
      local buf = vim.api.nvim_win_get_buf(float)
      local text = vim.api.nvim_buf_get_lines(buf, 0, -1, false)[1]
      local hls = {}
      for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(buf, -1, 0, -1, { details = true })) do
        hls[text:sub(mark[3] + 1, mark[4].end_col)] = mark[4].hl_group
      end
      table.insert(found, { text = text, hls = hls, cfg = cfg, win = float })
    end
  end
  return found
end

local function eq(want, got)
  if not vim.deep_equal(want, got) then
    error(("want %s, got %s"):format(vim.inspect(want), vim.inspect(got)), 2)
  end
end

local function text(win)
  local found = labels(win)
  assert(#found <= 1, "more than one label on a window")
  return found[1] and found[1].text
end

-- Waits until the label reads `want`
local function soon(want, win)
  vim.wait(500, function()
    return text(win) == want
  end, 5)
  eq(want, text(win))
end

local function test(name, fn)
  herald.disable()
  vim.cmd("silent! tabonly! | silent! only! | silent! %bwipeout!")
  vim.wait(80) -- let delayed updates pass
  herald.enable()
  local ok, err = xpcall(fn, debug.traceback)
  failed = failed + (ok and 0 or 1)
  io.write(ok and "ok    " or "FAIL  ", name, ok and "" or "\n" .. err, "\n")
end

test("shows icon and file name", function()
  setup()
  vim.cmd.edit("src/main.lua")
  eq("M main.lua", text())
  eq({ ["M "] = "DevIconTest", ["main.lua"] = "DevIconTest" }, labels()[1].hls)
end)

test("shows a buffer without a name", function()
  setup()
  eq("[No Name]", text())
  vim.bo.filetype = "lua"
  herald.refresh()
  eq("[No Name].lua", text())
end)

test("path modes", function()
  local long = dir .. "/src/.hidden/main.lua"
  for mode, want in pairs({
    name = "main.lua",
    relative = "src/.hidden/main.lua",
    short_path = "s/./main.lua",
    absolute = long,
    unknown = "main.lua",
  }) do
    setup({ filename_mode = mode, show_icons = false })
    vim.cmd.edit(long)
    eq(want, text())
  end
  setup({ filename_mode = "short_path", show_icons = false })
  vim.cmd.edit("/no/such/file.lua")
  eq("n/s/file.lua", text())
end)

test("directories and URLs", function()
  setup({ show_icons = false })
  vim.api.nvim_buf_set_name(0, dir .. "/folder/")
  herald.refresh()
  eq("folder", text())
  setup({ show_icons = false, filename_mode = "short_path" })
  vim.cmd.edit("oil:///home/user/x")
  eq("o/h/u/x", text())
  vim.cmd.edit(".")
  vim.bo.readonly = false
  herald.refresh()
  eq(vim.fn.fnamemodify(dir, ":t"), vim.fn.fnamemodify(text(), ":t"))
end)

test("modified and readonly signs", function()
  setup()
  vim.cmd.edit("a.lua")
  vim.api.nvim_buf_set_lines(0, 0, -1, false, { "x" })
  vim.api.nvim_exec_autocmds(
    vim.fn.exists("##BufModifiedSet") == 1 and "BufModifiedSet" or "OptionSet",
    { pattern = "modified" }
  )
  soon("A a.lua [+]")
  eq("MatchParen", labels()[1].hls["a.lua"])
  vim.cmd("set readonly")
  soon("A a.lua [+] [RO]")
  vim.cmd("set nomodified")
  herald.refresh()
  eq("A a.lua [RO]", text())
  eq("DevIconTest", labels()[1].hls["a.lua"])
end)

test("branch and diagnostics", function()
  setup({ show_git_branch = true, show_diagnostics = true })
  vim.cmd.edit("a.lua")
  vim.b.gitsigns_head = "main"
  herald.refresh()
  eq("A a.lua (main)", text())
  local ns = vim.api.nvim_create_namespace("test")
  local list = {}
  for _, severity in ipairs({ 1, 1, 2, 3, 4 }) do
    table.insert(list, { lnum = 0, col = 0, message = "x", severity = severity })
  end
  vim.diagnostic.set(ns, 0, list)
  soon("A a.lua (main) E:2 W:1 I:1 H:1")
  eq("DiagnosticError", labels()[1].hls[" E:2"])
  eq("DiagnosticHint", labels()[1].hls[" H:1"])
  vim.diagnostic.reset(ns)
  soon("A a.lua (main)")
  vim.b.gitsigns_head = nil
  vim.b.git_branch = "other"
  herald.refresh()
  eq("A a.lua (other)", text())
end)

test("cuts long names", function()
  setup({ show_icons = false })
  vim.cmd("vsplit abcdefghijklmnopqrstuvwxyz.lua")
  vim.cmd("vertical resize 20")
  herald.refresh()
  eq("abcdefghijklmn...", text())
  setup({ show_icons = false, truncate_start = true })
  eq("...qrstuvwxyz.lua", text())
  vim.cmd.edit("żółćżółćżółćżółćżółć.lua")
  eq("...łćżółćżółć.lua", text())
  setup({ show_icons = false })
  eq("żółćżółćżółćżó...", text())
end)

test("positions", function()
  vim.cmd.edit("a.lua")
  local w, h = vim.api.nvim_win_get_width(0), vim.api.nvim_win_get_height(0)
  local middle = (w - #"a.lua") / 2
  for position, want in pairs({
    top_left = { "NW", 0, 1 },
    top_center = { "NW", 0, middle },
    top_right = { "NE", 0, w - 1 },
    bottom_left = { "SW", h - 1, 1 },
    bottom_center = { "SW", h - 1, middle },
    bottom_right = { "SE", h - 1, w - 1 },
    unknown = { "NE", 0, w - 1 },
  }) do
    setup({ position = position, show_icons = false })
    local cfg = labels()[1].cfg
    eq(want, { cfg.anchor, cfg.row, cfg.col })
  end
end)

test("window options", function()
  herald.disable()
  setup({ border = "single", winblend = 30, zindex = 7, highlight_group = "Title", border_highlight = "Comment" })
  herald.enable()
  local label = labels()[1]
  eq(7, label.cfg.zindex)
  eq(false, label.cfg.focusable)
  eq("┌", label.cfg.border[1])
  eq(30, vim.wo[label.win].winblend)
  eq(1, vim.wo[label.win].winhighlight:find("Normal:Title,FloatBorder:Comment", 1, true))
end)

test("no label on excluded or narrow windows", function()
  setup({ excluded_filetypes = { "secret" } })
  vim.cmd("vsplit a.lua")
  eq("A a.lua", text())
  vim.cmd("vertical resize 14")
  soon(nil)
  vim.cmd("vertical resize 40")
  soon("A a.lua")
  vim.bo.filetype = "secret"
  herald.refresh()
  eq(nil, text())
  vim.cmd.enew()
  vim.bo.buftype = "nofile"
  herald.refresh()
  eq(nil, text())
end)

test("custom formatter", function()
  local seen
  setup({
    custom_formatter = function(chunks, buf)
      seen = { chunks = vim.deepcopy(chunks), buf = buf }
      return { { text = "hi ", hl = "Title" }, { text = "there" } }
    end,
  })
  vim.cmd.edit("a.lua")
  eq("hi there", text())
  eq({ ["hi "] = "Title" }, labels()[1].hls)
  eq(vim.api.nvim_get_current_buf(), seen.buf)
  eq({
    { text = "A ", hl = "DevIconTest" },
    { text = "a.lua", hl = "DevIconTest" },
    { text = "" },
    { text = "" },
  }, seen.chunks)
  setup({
    custom_formatter = function()
      error("broken")
    end,
  })
  eq("A a.lua", text())
end)

test("a formatter that reuses its table", function()
  local out = { { text = "" } }
  setup({
    custom_formatter = function(chunks)
      out[1].text = chunks[2] and chunks[2].text or "none"
      return out
    end,
  })
  vim.cmd.edit("a.lua")
  eq("a.lua", text())
  vim.cmd.edit("b.lua")
  eq("b.lua", text())
end)

test("diagnostics of a hidden buffer", function()
  setup()
  vim.cmd.edit("a.lua")
  local hidden = vim.fn.bufadd("hidden.lua")
  vim.fn.bufload(hidden)
  local ns = vim.api.nvim_create_namespace("test")
  vim.diagnostic.set(ns, hidden, { { lnum = 0, col = 0, message = "x" } })
  vim.wait(80)
  eq("A a.lua", text())
  eq(2, #vim.api.nvim_list_wins())
end)

test("a highlight group that does not exist", function()
  setup({ highlight_group = "HeraldMissing" })
  eq("[No Name]", text())
end)

test("one label per window, none left behind", function()
  setup()
  vim.cmd.edit("a.lua")
  local first = vim.api.nvim_get_current_win()
  vim.cmd("split b.lua")
  vim.wait(80)
  eq("A a.lua", text(first))
  eq("B b.lua", text())
  vim.cmd.close()
  vim.wait(80)
  eq("A a.lua", text())
  eq(2, #vim.api.nvim_list_wins())
  vim.cmd("tabnew c.lua")
  vim.wait(80)
  eq("C c.lua", text())
  vim.cmd.tabclose()
  vim.wait(80)
  eq("A a.lua", text())
  eq(2, #vim.api.nvim_list_wins())
end)

test("presets", function()
  setup({ preset = "modern", margin = 3 })
  local config = herald.get_config()
  eq({ "top_center", "rounded", 3 }, { config.position, config.border, config.margin })
  setup({ preset = "ghost", winblend = 5 })
  eq({ "bottom_center", 5 }, { herald.get_config().position, herald.get_config().winblend })
  setup({ preset = "unknown" })
  eq("top_right", herald.get_config().position)
end)

test("commands", function()
  setup()
  for _, pair in ipairs({
    { "Herald hide", "Herald show" },
    { "Herald disable", "Herald enable" },
    { "Herald toggle", "Herald TOGGLE" },
    { "HeraldHide", "HeraldShow" },
    { "HeraldToggle", "HeraldToggle" },
  }) do
    vim.cmd("silent " .. pair[1])
    eq(nil, text())
    vim.cmd.doautocmd("BufEnter")
    eq(nil, text())
    vim.cmd("silent " .. pair[2])
    eq("[No Name]", text())
  end
  vim.bo.filetype = "lua"
  vim.cmd("Herald refresh")
  eq("[No Name].lua", text())
  vim.bo.filetype = "c"
  vim.cmd("HeraldRefresh")
  eq("[No Name].c", text())
  eq({ "show", "hide", "toggle", "refresh", "enable", "disable" }, vim.fn.getcompletion("Herald ", "cmdline"))
end)

test("a reloaded plugin takes over its old labels", function()
  setup()
  vim.cmd.edit("a.lua")
  package.loaded["herald"] = nil
  herald = require("herald")
  herald.setup({ show_icons = false })
  eq("a.lua", text())
  vim.wait(80)
  eq("a.lua", text())
end)

os.exit(failed == 0 and 0 or 1)
