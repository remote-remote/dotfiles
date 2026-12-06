-- :GitWhy runs `git why` on the cursor line or a visual range and shows the
-- commits and PRs in a float. In the float: o opens the PR (or commit) under
-- the cursor, p steps back one commit (single line only), q closes.

local function line_spans(lines)
	table.sort(lines)
	local spans, first, last = {}, lines[1], lines[1]
	for i = 2, #lines + 1 do
		local n = lines[i]
		if n ~= last + 1 then
			table.insert(spans, first == last and tostring(first) or (first .. "-" .. last))
			first = n
		end
		last = n
	end
	return table.concat(spans, ", ")
end

local function render(report)
	local lines, targets = {}, {}
	local function add(text, target)
		for _, l in ipairs(vim.split(text or "", "\n", { plain = true })) do
			table.insert(lines, (l:gsub("\r$", "")))
			targets[#lines] = target
		end
	end

	for i, r in ipairs(report.results) do
		if i > 1 then
			add("")
			add("---")
			add("")
		end
		local target = r.pr and r.pr.url and { pr = r.pr.number } or (r.commit and { commit = r.commit.sha })
		if not r.commit then
			add("**uncommitted change**")
		else
			add(string.format("**%s** %s %s", r.commit.short, r.commit.date, r.commit.author), target)
			add(r.commit.subject, target)
		end
		if report.start ~= report["end"] then
			add("lines " .. line_spans(vim.deepcopy(r.lines)), target)
		end
		for _, note in ipairs(r.notes) do
			add("> " .. note, target)
		end

		if r.status == "pr" then
			add("")
			add(string.format("PR #%d %s", r.pr.number, r.pr.title or ""), target)
			if r.pr.url then
				add(r.pr.url, target)
			end
			if #r.issues > 0 then
				add("issues: " .. table.concat(r.issues, ", "), target)
			end
			local body = r.pr.body or ""
			if body ~= "" then
				add("")
				add(body, target)
			end
		elseif r.status == "no_pr" or r.status == "not_on_trunk" then
			add("")
			add(r.status == "no_pr" and "_no PR (direct push)_" or ("_not on " .. r.trunk .. " yet_"), target)
			if (r.commit.body or "") ~= "" then
				add("")
				add(r.commit.body, target)
			end
		end
	end
	return lines, targets
end

local function open_target(target)
	if not target then
		vim.notify("git why: nothing to open on this line", vim.log.levels.WARN)
		return
	end
	local cmd = target.pr and { "gh", "pr", "view", tostring(target.pr), "--web" }
		or { "gh", "browse", target.commit }
	vim.system(cmd, { cwd = vim.b.git_why_cwd })
end

local show

local function run(ctx)
	local args = { "git", "why", string.format("%s:%d-%d", ctx.file, ctx.line1, ctx.line2), "--json" }
	if ctx.prev > 0 then
		table.insert(args, "--prev=" .. ctx.prev)
	end
	vim.notify("git why…", vim.log.levels.INFO)
	vim.system(args, { cwd = ctx.cwd, text = true }, function(out)
		vim.schedule(function()
			if out.code ~= 0 then
				vim.notify("git why: " .. vim.trim(out.stderr or ""), vim.log.levels.ERROR)
				return
			end
			show(ctx, vim.json.decode(out.stdout, { luanil = { object = true, array = true } }))
		end)
	end)
end

show = function(ctx, report)
	if ctx.win and vim.api.nvim_win_is_valid(ctx.win) then
		vim.api.nvim_win_close(ctx.win, true)
	end
	local lines, targets = render(report)
	local buf = vim.api.nvim_create_buf(false, true)
	vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
	vim.bo[buf].modifiable = false
	vim.bo[buf].bufhidden = "wipe"
	vim.bo[buf].filetype = "markdown"
	vim.b[buf].git_why_cwd = ctx.cwd

	local width = math.min(100, vim.o.columns - 4)
	local height = math.min(#lines, math.floor(vim.o.lines * 0.6))
	ctx.win = vim.api.nvim_open_win(buf, true, {
		relative = "editor",
		row = math.floor((vim.o.lines - height) / 2) - 1,
		col = math.floor((vim.o.columns - width) / 2),
		width = width,
		height = math.max(height, 1),
		border = "rounded",
		title = string.format(" git why %s:%d%s%s ", ctx.file, ctx.line1,
			ctx.line2 ~= ctx.line1 and ("-" .. ctx.line2) or "",
			ctx.prev > 0 and (" (prev " .. ctx.prev .. ")") or ""),
	})
	vim.wo[ctx.win].wrap = true
	vim.wo[ctx.win].linebreak = true

	local function map(lhs, fn)
		vim.keymap.set("n", lhs, fn, { buffer = buf, nowait = true })
	end
	map("q", function() vim.api.nvim_win_close(0, true) end)
	map("<Esc>", function() vim.api.nvim_win_close(0, true) end)
	map("o", function()
		local row = vim.api.nvim_win_get_cursor(0)[1]
		while row > 0 and not targets[row] do
			row = row - 1
		end
		open_target(targets[row] or targets[1])
	end)
	map("p", function()
		if ctx.line1 ~= ctx.line2 then
			vim.notify("git why: stepping back needs a single line", vim.log.levels.WARN)
			return
		end
		ctx.prev = ctx.prev + 1
		run(ctx)
	end)
end

local function git_why(line1, line2)
	local path = vim.api.nvim_buf_get_name(0)
	if path == "" then
		vim.notify("git why: buffer has no file", vim.log.levels.WARN)
		return
	end
	if vim.bo.modified then
		vim.notify("git why: unsaved changes, line numbers may not match the file on disk", vim.log.levels.WARN)
	end
	run({
		cwd = vim.fs.dirname(path),
		file = vim.fs.basename(path),
		line1 = line1,
		line2 = line2,
		prev = 0,
	})
end

vim.api.nvim_create_user_command("GitWhy", function(opts)
	git_why(opts.line1, opts.line2)
end, { range = true, desc = "Explain lines with git why" })
vim.keymap.set("n", "<leader>gw", "<cmd>GitWhy<CR>", { desc = "git why: current line" })
vim.keymap.set("x", "<leader>gw", ":GitWhy<CR>", { desc = "git why: selected lines" })
