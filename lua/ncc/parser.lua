-- NCC Parser Module - Parse session logs and compute diffs

local M = {}

-- Split string into lines (preserves blank lines)
local function split_lines(str)
	if not str or str == "" then
		return {}
	end
	return vim.split(str, "\n", { plain = true, trimempty = false })
end

-- Find the starting line number of old_content in the file content
-- Returns line number (0-indexed) or nil if not found
local function find_line_in_content(file_content, old_content)
	if not old_content or old_content == "" then
		return 0 -- For Write operations, start at beginning
	end

	if not file_content or file_content == "" then
		return nil
	end

	local file_lines = split_lines(file_content)
	local search_lines = split_lines(old_content)

	if #search_lines == 0 then
		return 0
	end

	-- Search for the first line of old_content
	local first_search_line = vim.trim(search_lines[1])

	for i, file_line in ipairs(file_lines) do
		if vim.trim(file_line) == first_search_line then
			-- Check if subsequent lines match
			local match = true
			for j = 2, #search_lines do
				local file_idx = i + j - 1
				if file_idx > #file_lines or vim.trim(file_lines[file_idx]) ~= vim.trim(search_lines[j]) then
					match = false
					break
				end
			end

			if match then
				return i - 1 -- Return 0-indexed line number
			end
		end
	end

	return nil
end

-- Create a hunk structure (similar to gitsigns)
local function create_hunk(old_start, old_count, new_start, new_count)
	return {
		removed = { start = old_start, count = old_count, lines = {} },
		added = { start = new_start, count = new_count, lines = {} },
		type = new_count == 0 and "delete" or old_count == 0 and "add" or "change",
		head = string.format(
			"@@ -%d%s +%d%s @@",
			old_start,
			old_count > 0 and "," .. old_count or "",
			new_start,
			new_count > 0 and "," .. new_count or ""
		),
	}
end

-- Compute diff using vim.diff() (same algorithm as gitsigns)
local function compute_diff(old_content, new_content)
	local old_lines = split_lines(old_content)
	local new_lines = split_lines(new_content)

	-- Use vim.diff for accurate diffing
	local raw_hunks = vim.diff(old_content, new_content, {
		result_type = "indices",
		algorithm = "myers",
		indent_heuristic = true,
	})

	if not raw_hunks or #raw_hunks == 0 then
		-- No changes detected
		return {}
	end

	local hunks = {}

	for _, raw_hunk in ipairs(raw_hunks) do
		local old_start, old_count, new_start, new_count = raw_hunk[1], raw_hunk[2], raw_hunk[3], raw_hunk[4]

		local hunk = create_hunk(old_start, old_count, new_start, new_count)

		-- Populate removed lines
		if old_count > 0 then
			for i = old_start, old_start + old_count - 1 do
				table.insert(hunk.removed.lines, old_lines[i] or "")
			end
		end

		-- Populate added lines
		if new_count > 0 then
			for i = new_start, new_start + new_count - 1 do
				table.insert(hunk.added.lines, new_lines[i] or "")
			end
		end

		table.insert(hunks, hunk)
	end

	return hunks
end

-- Parse a single change and enrich with location and diff info
-- change should have: old_content, new_content, and either:
--   - file (for reading from disk) or
--   - original_file (string content) and filepath
function M.parse_change(change)
	local parsed = vim.deepcopy(change)

	-- Compute diff hunks using vim.diff
	parsed.hunks = compute_diff(change.old_content or "", change.new_content or "")

	-- Find the line number in the current file
	-- When original_file is provided, the file has already been written with new_content
	-- So we search for new_content in the current file
	if change.original_file then
		-- File already written by Claude with new_content
		-- Read current file and search for new_content
		if change.filepath and vim.fn.filereadable(change.filepath) == 1 then
			local file_content = table.concat(vim.fn.readfile(change.filepath), "\n")
			parsed.start_line = find_line_in_content(file_content, change.new_content)
			parsed.file_already_written = true
		else
			parsed.start_line = nil
			parsed.file_already_written = true
		end
	elseif change.filepath and change.type == "edit" then
		-- For Edit operations without original_file, read current file and reverse the edit
		-- Current file has new_content, we need to find where new_content is
		if vim.fn.filereadable(change.filepath) == 1 then
			local file_content = table.concat(vim.fn.readfile(change.filepath), "\n")
			-- Search for new_content in the current file (which Claude already wrote)
			parsed.start_line = find_line_in_content(file_content, change.new_content)
			parsed.file_already_written = true
		else
			parsed.start_line = nil
			parsed.file_already_written = false
		end
	elseif change.file and vim.fn.filereadable(change.file) == 1 then
		-- Read from disk (legacy behavior - file has old_content)
		local file_content = table.concat(vim.fn.readfile(change.file), "\n")
		parsed.start_line = find_line_in_content(file_content, change.old_content)
		parsed.file_already_written = false
	else
		parsed.start_line = nil
		parsed.file_already_written = false
	end

	if parsed.start_line and #parsed.hunks > 0 then
		-- Calculate end_line based on new_content length (since file has new_content)
		local new_content_lines = vim.split(change.new_content or "", "\n", { plain = true })
		parsed.end_line = parsed.start_line + #new_content_lines - 1
	end

	-- Extract file info - handle both 'file' and 'filepath'
	local file_path = change.filepath or change.file
	if file_path then
		parsed.filename = vim.fn.fnamemodify(file_path, ":t")
		parsed.filepath = vim.fn.fnamemodify(file_path, ":p")
		parsed.file = parsed.filepath -- Ensure both are set
	end

	return parsed
end

return M
