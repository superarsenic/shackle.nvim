-- shackle.nvim: a small per-project list of files to jump between.
--
-- The list is kept per project (git root of the working directory, or the
-- working directory itself) and saved as JSON under stdpath("data")/shackle.
-- Paths inside the project are stored relative to it.

local M = {}

local config = {
	data_dir = vim.fs.joinpath(vim.fn.stdpath("data"), "shackle"),
	menu = {
		width = 0.5, -- fraction of the editor width
		max_height = 0.6, -- fraction of the editor height
		border = nil, -- nil: use 'winborder'
		title = " Shackle ",
	},
}

---@type table<string, string[]> project root -> entries
local cache = {}

local function notify(msg, level)
	vim.notify("shackle: " .. msg, level or vim.log.levels.INFO)
end

-- ── project / storage ───────────────────────────────────────────────────

local function project_root()
	local cwd = assert(vim.uv.cwd())
	return vim.fs.normalize(vim.fs.root(cwd, ".git") or cwd)
end

local function store_path(root)
	return vim.fs.joinpath(config.data_dir, (root:gsub("[/\\:]", "%%")) .. ".json")
end

local function is_absolute(path)
	return path:sub(1, 1) == "/" or path:match("^%a:[/\\]") ~= nil
end

local function to_entry(root, abs)
	return vim.fs.relpath(root, abs) or abs
end

local function to_abs(root, entry)
	return is_absolute(entry) and entry or vim.fs.joinpath(root, entry)
end

local function load(root)
	if cache[root] then
		return cache[root]
	end
	local list = {}
	local f = io.open(store_path(root), "r")
	if f then
		local ok, data = pcall(vim.json.decode, f:read("*a"))
		f:close()
		if ok and type(data) == "table" then
			for _, e in ipairs(data) do
				if type(e) == "string" then
					table.insert(list, e)
				end
			end
		end
	end
	cache[root] = list
	return list
end

local function save(root)
	vim.fn.mkdir(config.data_dir, "p")
	local list = cache[root] or {}
	local f, err = io.open(store_path(root), "w")
	if not f then
		notify("could not save list: " .. tostring(err), vim.log.levels.ERROR)
		return
	end
	f:write(#list == 0 and "[]" or vim.json.encode(list))
	f:close()
end

local function index_of(list, entry)
	for i, e in ipairs(list) do
		if e == entry then
			return i
		end
	end
end

local function current_entry(root, buf)
	buf = buf or 0
	local name = vim.api.nvim_buf_get_name(buf)
	if name == "" or vim.bo[buf].buftype ~= "" then
		return nil
	end
	return to_entry(root, vim.fs.normalize(name))
end

-- ── public API ──────────────────────────────────────────────────────────

--- Absolute paths of the current project's list.
---@return string[]
function M.list()
	local root = project_root()
	return vim.tbl_map(function(e)
		return to_abs(root, e)
	end, load(root))
end

--- Add the current file to the end of the list.
function M.add()
	local root = project_root()
	local entry = current_entry(root)
	if not entry then
		return notify("not a file buffer", vim.log.levels.WARN)
	end
	local list = load(root)
	local i = index_of(list, entry)
	if i then
		return notify(("already #%d: %s"):format(i, entry))
	end
	table.insert(list, entry)
	save(root)
	notify(("added #%d: %s"):format(#list, entry))
end

--- Remove the current file from the list.
function M.remove()
	local root = project_root()
	local entry = current_entry(root)
	local list = load(root)
	local i = entry and index_of(list, entry)
	if not i then
		return notify("current file is not in the list", vim.log.levels.WARN)
	end
	table.remove(list, i)
	save(root)
	notify(("removed: %s"):format(entry))
end

--- Open the i-th file of the list.
---@param i integer
function M.select(i)
	local root = project_root()
	local entry = load(root)[i]
	if not entry then
		return notify(("no file #%d"):format(i), vim.log.levels.WARN)
	end
	local path = to_abs(root, entry)
	if not vim.uv.fs_stat(path) then
		return notify(("#%d no longer exists: %s"):format(i, entry), vim.log.levels.WARN)
	end
	vim.cmd.edit(vim.fn.fnameescape(path))
end

local function cycle(step)
	local root = project_root()
	local list = load(root)
	if #list == 0 then
		return notify("list is empty", vim.log.levels.WARN)
	end
	local entry = current_entry(root)
	local i = entry and index_of(list, entry)
	if not i then
		i = step > 0 and 0 or 1
	end
	M.select((i - 1 + step) % #list + 1)
end

--- Open the next / previous file in the list (wraps around).
function M.next()
	cycle(1)
end
function M.prev()
	cycle(-1)
end

-- ── menu ────────────────────────────────────────────────────────────────
-- An editable buffer: one path per line. Delete or reorder lines like any
-- text; changes are saved when the menu closes (or on :w).
--   <CR> open file under cursor   q / <Esc> close

local menu = { win = nil, buf = nil }

local function menu_close()
	if menu.win and vim.api.nvim_win_is_valid(menu.win) then
		vim.api.nvim_win_close(menu.win, true)
	end
	menu.win, menu.buf = nil, nil
end

function M.toggle_menu()
	if menu.win and vim.api.nvim_win_is_valid(menu.win) then
		return menu_close()
	end

	local root = project_root()
	local list = load(root)
	local current = current_entry(root)

	local buf = vim.api.nvim_create_buf(false, true)
	vim.api.nvim_buf_set_lines(buf, 0, -1, false, list)
	vim.api.nvim_buf_set_name(buf, "shackle://" .. root)
	vim.bo[buf].buftype = "acwrite"
	vim.bo[buf].bufhidden = "wipe"
	vim.bo[buf].swapfile = false
	vim.bo[buf].modified = false
	vim.bo[buf].filetype = "shackle"

	-- the title/footer need a border; fall back to rounded if none is set
	local border = config.menu.border
	if border == nil then
		border = (vim.o.winborder ~= "" and vim.o.winborder ~= "none") and vim.o.winborder or "rounded"
	end

	local width = math.max(40, math.floor(vim.o.columns * config.menu.width))
	local max_height = math.max(1, math.floor(vim.o.lines * config.menu.max_height))
	local height = math.min(math.max(#list, 1), max_height)

	local win = vim.api.nvim_open_win(buf, true, {
		relative = "editor",
		row = math.floor((vim.o.lines - height) / 2) - 1,
		col = math.floor((vim.o.columns - width) / 2),
		width = width,
		height = height,
		style = "minimal",
		border = border,
		title = config.menu.title .. "· " .. vim.fs.basename(root) .. " ",
		title_pos = "center",
		footer = " <CR> open · dd remove · q close ",
		footer_pos = "center",
	})
	vim.wo[win].number = true -- line number = index for select(i)
	vim.wo[win].cursorline = true
	menu.win, menu.buf = win, buf

	local i = current and index_of(list, current)
	if i then
		vim.api.nvim_win_set_cursor(win, { i, 0 })
	end

	-- write the (edited) lines back as the new list
	local function commit()
		if not vim.api.nvim_buf_is_valid(buf) then
			return
		end
		local new, seen = {}, {}
		for _, line in ipairs(vim.api.nvim_buf_get_lines(buf, 0, -1, false)) do
			line = vim.trim(line)
			if line ~= "" and not seen[line] then
				seen[line] = true
				table.insert(new, line)
			end
		end
		cache[root] = new
		save(root)
		vim.bo[buf].modified = false
	end

	local function map(lhs, fn)
		vim.keymap.set("n", lhs, fn, { buffer = buf, nowait = true })
	end
	map("q", menu_close)
	map("<Esc>", menu_close)
	map("<CR>", function()
		local line = vim.api.nvim_win_get_cursor(win)[1]
		commit()
		menu_close()
		M.select(line)
	end)

	local group = vim.api.nvim_create_augroup("ShackleMenu", { clear = true })
	vim.api.nvim_create_autocmd("BufWriteCmd", { group = group, buffer = buf, callback = commit })
	vim.api.nvim_create_autocmd("BufWinLeave", { group = group, buffer = buf, once = true, callback = commit })
	-- close when focus moves elsewhere
	vim.api.nvim_create_autocmd("WinLeave", {
		group = group,
		buffer = buf,
		once = true,
		callback = function()
			vim.schedule(menu_close)
		end,
	})
end

---@param opts? { data_dir?: string, menu?: { width?: number, max_height?: number, border?: string|string[], title?: string } }
function M.setup(opts)
	config = vim.tbl_deep_extend("force", config, opts or {})
end

return M
