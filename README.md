# herald.nvim

**The file name, in the corner of every Neovim window.**

![Labels with file names in three Neovim windows](https://raw.githubusercontent.com/lesnik2u/herald.nvim/main/.github/demo.gif)

It can also show the icon, unsaved changes, the git branch and diagnostics.

## Install

You need Neovim 0.9 or newer. With lazy.nvim:

```lua
{ "lesnik2u/herald.nvim", event = "VeryLazy", opts = {} }
```

With another plugin manager, call `require("herald").setup()`.

Icons need [nvim-web-devicons](https://github.com/nvim-tree/nvim-web-devicons), the branch needs
[gitsigns.nvim](https://github.com/lewis6991/gitsigns.nvim).

## Commands

| Command | What it does |
|---|---|
| `:Herald show` | shows the labels |
| `:Herald hide` | hides them |
| `:Herald toggle` | shows or hides them |
| `:Herald refresh` | draws them again |

## Options

Start from a preset, `minimal`, `modern`, `informative`, `badge` or `ghost`, and change what you like:

```lua
opts = { preset = "modern", position = "top_right" }
```

| Option | Default | |
|---|---|---|
| `position` | `"top_right"` | `top_` or `bottom_`, then `left`, `center` or `right` |
| `margin` | `1` | distance from the side of the window |
| `min_width` | `15` | no label in windows narrower than this |
| `filename_mode` | `"name"` | or `"relative"`, `"absolute"`, `"short_path"` (`l/h/init.lua`) |
| `truncate_start` | `false` | cut long names at the start, not at the end |
| `show_icons` | `true` | |
| `show_modified` | `true` | |
| `show_readonly` | `true` | |
| `show_git_branch` | `false` | |
| `show_diagnostics` | `false` | |
| `use_filetype_color` | `true` | the name gets the color of the icon |
| `modified_hl` | `"MatchParen"` | color of the name with unsaved changes |
| `highlight_group` | `"Normal"` | color of the label |
| `border` | `"none"` | any Neovim border, such as `"rounded"` |
| `winblend` | `0` | transparency, up to 100 |

The other options, such as signs, padding and excluded file types, are at the top of
[init.lua](lua/herald/init.lua).

To change the text itself, use `custom_formatter`:

```lua
custom_formatter = function(chunks, buf)
  table.insert(chunks, { text = " " .. vim.bo[buf].filetype, hl = "Comment" })
  return chunks
end
```

## Development

`nvim --clean -l tests/run.lua` runs the tests. A push to `main` that changes the plugin is tested and released.
A commit that starts with "Add" makes a minor version, any other a patch.
