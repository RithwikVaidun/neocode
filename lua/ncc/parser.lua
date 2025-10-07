-- NCC Parser Module - Parse session logs and compute diffs

local M = {}
local logger = require("ncc.logger")

-- Logger for debugging
local function log(msg)
	logger.parser(msg)
end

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
	log(string.format("find_line_in_content: searching for old_content in file_content"))

	if not old_content or old_content == "" then
		log("find_line_in_content: old_content is empty, returning 0")
		return 0 -- For Write operations, start at beginning
	end

	if not file_content or file_content == "" then
		log("find_line_in_content: file_content is empty, returning nil")
		return nil
	end

	local file_lines = split_lines(file_content)
	local search_lines = split_lines(old_content)

	log(string.format("find_line_in_content: file has %d lines, searching for %d lines", #file_lines, #search_lines))

	if #search_lines == 0 then
		log("find_line_in_content: no search lines, returning 0")
		return 0
	end

	-- Search for the first line of old_content
	local first_search_line = vim.trim(search_lines[1])
	log(string.format("find_line_in_content: searching for first line: '%s' (line count: %d)", first_search_line, #search_lines))

	for i, file_line in ipairs(file_lines) do
		if vim.trim(file_line) == first_search_line then
			log(string.format("find_line_in_content: found potential match at line %d", i))
			-- Check if subsequent lines match
			local match = true
			for j = 2, #search_lines do
				local file_idx = i + j - 1
				if file_idx > #file_lines or vim.trim(file_lines[file_idx]) ~= vim.trim(search_lines[j]) then
					match = false
					log(string.format("find_line_in_content: line %d doesn't match", j))
					break
				end
			end

			if match then
				log(string.format("find_line_in_content: found match at line %d (0-indexed: %d)", i, i - 1))
				return i - 1 -- Return 0-indexed line number
			end
		end
	end

	log("find_line_in_content: no match found")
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
	log("parse_change called")
	local parsed = vim.deepcopy(change)

	-- Compute diff hunks using vim.diff
	log(
		string.format(
			"Computing diff, old_content length: %d, new_content length: %d",
			#(change.old_content or ""),
			#(change.new_content or "")
		)
	)
	parsed.hunks = compute_diff(change.old_content or "", change.new_content or "")
	log(string.format("Computed %d hunks", #parsed.hunks))

	-- Find the line number in the original file content for the first hunk
	-- This is used to position the virtual text
	if change.original_file then
		-- Use provided original file content (from lock file)
		log("Using original_file from change")
		parsed.start_line = find_line_in_content(change.original_file, change.old_content)
	elseif change.file and vim.fn.filereadable(change.file) == 1 then
		-- Read from disk (legacy behavior)
		log("Reading file from disk: " .. change.file)
		local file_content = table.concat(vim.fn.readfile(change.file), "\n")
		parsed.start_line = find_line_in_content(file_content, change.old_content)
	else
		log("No original_file or readable file, start_line will be nil")
		parsed.start_line = nil
	end

	log(string.format("start_line: %s", tostring(parsed.start_line)))

	if parsed.start_line and #parsed.hunks > 0 then
		-- For simplicity, use the first hunk's location
		-- Adjust by the offset found in the file
		local first_hunk = parsed.hunks[1]
		if first_hunk.removed.count > 0 then
			-- Adjust start_line to match where we found the old content
			parsed.end_line = parsed.start_line + first_hunk.removed.count - 1
		else
			-- For additions, end_line is same as start_line
			parsed.end_line = parsed.start_line
		end
		log(string.format("end_line: %d", parsed.end_line))
	else
		log("No start_line or no hunks, end_line will be nil")
	end

	-- Extract file info - handle both 'file' and 'filepath'
	local file_path = change.filepath or change.file
	if file_path then
		parsed.filename = vim.fn.fnamemodify(file_path, ":t")
		parsed.filepath = vim.fn.fnamemodify(file_path, ":p")
		parsed.file = parsed.filepath -- Ensure both are set
		log(string.format("File: %s", parsed.filepath))
	else
		log("WARNING: No file or filepath in change")
	end

	log("parse_change completed")
	return parsed
end

return M
