# tether.nvim

A small, dependency-free list of files to jump between, per project —
in the spirit of harpoon, in ~300 lines.

- One list per project: the git root of the working directory (or the
  working directory itself when it isn't in a repo).
- Saved as JSON in `stdpath("data")/tether/`, paths relative to the project.
- The menu is a normal editable buffer: delete or move lines to remove or
  reorder files; changes are saved when it closes (or on `:w`).
- Cursor positions are left to Neovim itself (the `'"` mark / shada).

Requires Neovim 0.11+.

## Install

With `vim.pack`:

```lua
vim.pack.add({ { src = "https://github.com/<you>/tether.nvim" } })
```

Or from a local checkout:

```lua
vim.opt.rtp:prepend(vim.fn.expand("~/dev/tether.nvim"))
```

## Setup

`setup()` is optional; these are the defaults:

```lua
require("tether").setup({
  data_dir = vim.fs.joinpath(vim.fn.stdpath("data"), "tether"),
  menu = {
    width = 0.5,        -- fraction of the editor width
    max_height = 0.6,   -- fraction of the editor height
    border = nil,       -- nil: use 'winborder' (rounded if that is unset)
    title = " Tether ",
  },
})
```

No keymaps are set by the plugin. For example:

```lua
local tether = require("tether")
vim.keymap.set("n", "<leader>a", tether.add, { desc = "Tether: add file" })
vim.keymap.set("n", "<leader>m", tether.toggle_menu, { desc = "Tether: menu" })
for i = 1, 4 do
  vim.keymap.set("n", "<leader>" .. i, function() tether.select(i) end, { desc = "Tether: file " .. i })
end
```

## API

| Function | |
|---|---|
| `add()` | Append the current file to the list |
| `remove()` | Remove the current file from the list |
| `select(i)` | Open the i-th file |
| `next()` / `prev()` | Open the next / previous file (wraps around) |
| `toggle_menu()` | Open or close the menu |
| `list()` | Absolute paths of the current project's list |

In the menu: `<CR>` opens the file under the cursor, `q` / `<Esc>` close it,
line numbers are the indices used by `select(i)`.

## Tests

```sh
nvim --headless -u NONE -l tests/smoke.lua
```
