-- Headless smoke test. Run from the repo root:
--   nvim --headless -u NONE -l tests/smoke.lua

vim.opt.rtp:prepend(vim.uv.cwd())

local tmp = vim.fn.tempname()
local project = vim.fs.joinpath(tmp, "project")
local data = vim.fs.joinpath(tmp, "data")
vim.fn.mkdir(vim.fs.joinpath(project, ".git"), "p")
vim.fn.mkdir(vim.fs.joinpath(project, "src"), "p")
for _, f in ipairs({ "a.txt", "b.txt", "src/c.txt" }) do
	vim.fn.writefile({ f }, vim.fs.joinpath(project, f))
end
vim.cmd.cd(vim.fs.joinpath(project, "src")) -- root should still be the git root

local failures = 0
local function check(name, cond)
	print((cond and "ok   " or "FAIL ") .. name)
	if not cond then
		failures = failures + 1
	end
end

vim.notify = function() end -- keep output clean

local tether = require("tether")
tether.setup({ data_dir = data })

local function current()
	return vim.fs.relpath(project, vim.api.nvim_buf_get_name(0))
end

for _, f in ipairs({ "a.txt", "b.txt", "src/c.txt" }) do
	vim.cmd.edit(vim.fs.joinpath(project, f))
	tether.add()
end
tether.add() -- duplicate is ignored
check("add stores relative paths, no duplicates", vim.deep_equal(
	vim.tbl_map(function(p)
		return vim.fs.relpath(project, p)
	end, tether.list()),
	{ "a.txt", "b.txt", "src/c.txt" }
))

tether.select(1)
check("select(1) opens a.txt", current() == "a.txt")
tether.next()
check("next() -> b.txt", current() == "b.txt")
tether.prev()
tether.prev()
check("prev() wraps to src/c.txt", current() == "src/c.txt")
tether.select(9)
check("select(out of range) stays put", current() == "src/c.txt")

-- persisted to disk
local file = vim.fn.glob(data .. "/*.json")
check("list saved to disk", file ~= "" and #vim.json.decode(table.concat(vim.fn.readfile(file))) == 3)

-- menu: reorder + delete by editing the buffer, then close
tether.toggle_menu()
check("menu opens as a float", vim.api.nvim_win_get_config(0).relative == "editor")
check("menu cursor on current file", vim.api.nvim_win_get_cursor(0)[1] == 3)
vim.api.nvim_buf_set_lines(0, 0, -1, false, { "src/c.txt", "", "a.txt" })
tether.toggle_menu()
check("menu closed", vim.api.nvim_win_get_config(0).relative == "")
check("menu edits saved", vim.deep_equal(
	vim.tbl_map(function(p)
		return vim.fs.relpath(project, p)
	end, tether.list()),
	{ "src/c.txt", "a.txt" }
))

-- <CR> in the menu opens the file under the cursor
tether.toggle_menu()
vim.api.nvim_win_set_cursor(0, { 2, 0 })
vim.api.nvim_feedkeys(vim.keycode("<CR>"), "x", false)
check("<CR> opens selected file and closes menu", current() == "a.txt" and vim.api.nvim_win_get_config(0).relative == "")

tether.remove()
check("remove() drops current file", #tether.list() == 1)

-- reload from disk in a fresh module instance
package.loaded["tether"] = nil
tether = require("tether")
tether.setup({ data_dir = data })
check("list survives reload", #tether.list() == 1 and vim.fs.basename(tether.list()[1]) == "c.txt")

vim.fn.delete(tmp, "rf")
print(failures == 0 and "all passed" or (failures .. " failed"))
os.exit(failures == 0 and 0 or 1)
