-- NCC Diff Review Module - Inline diff UI with accept/reject

local config = require("ncc.config")
local parser = require("ncc.parser")
local logger = require("ncc.logger")

local M = {}

-- Logging utility
local function log(msg)
	logger.diff(msg)
end

-- Autocmd ID for BufReadPre
local autocmd_id = nil

-- State for current review
local review_state = {
	changes = nil,
	current_index = 1,
	namespace_id = nil,
	active_bufnr = nil,
	keymaps_set = {},
}

-- Initialize namespace for extmarks
local function get_namespace()
	if not review_state.namespace_id then
		review_state.namespace_id = vim.api.nvim_create_namespace("ncc_diff")
	end
	return review_state.namespace_id
end

-- Clear all extmarks in the current buffer
local function clear_extmarks(bufnr)
	local ns = get_namespace()
	vim.api.nvim_buf_clear_namespace(bufnr, ns, 0, -1)
end

-- Format diff lines for virtual text display
local function format_diff_lines(change)
	local lines = {}
	local conf = config.get()

	-- Header
	local change_num = change.index or review_state.current_index or 1
	local total_changes = review_state.changes and #review_state.changes or 1
	table.insert(lines, {
		{ string.format("━━━ NCC Change %d/%d ━━━", change_num, total_changes), "Title" },
	})

	-- Process each hunk
	if change.hunks and #change.hunks > 0 then
		for hunk_idx, hunk in ipairs(change.hunks) do
			-- Add hunk header for multiple hunks
			if #change.hunks > 1 then
				table.insert(lines, { { hunk.head, "Comment" } })
			end

			-- Removed lines (old content)
			if hunk.removed.lines and #hunk.removed.lines > 0 then
				for _, line in ipairs(hunk.removed.lines) do
					table.insert(lines, { { "- " .. line, conf.highlights.delete } })
				end
			end

			-- Added lines (new content)
			if hunk.added.lines and #hunk.added.lines > 0 then
				for _, line in ipairs(hunk.added.lines) do
					table.insert(lines, { { "+ " .. line, conf.highlights.add } })
				end
			end

			-- Add spacing between hunks if there are multiple
			if hunk_idx < #change.hunks then
				table.insert(lines, { { "", "Normal" } })
			end
		end
	end

	-- Footer with keybindings
	table.insert(lines, {
		{
			"[a]ccept [r]eject [n]ext [p]rev [q]uit",
			"Comment",
		},
	})
	table.insert(lines, { { "━━━━━━━━━━━━━━━━━━━━", "Comment" } })

	return lines
end

-- Show a change inline in the buffer
local function show_change_inline(change)
	if not change.start_line then
		vim.notify("Could not locate change in file: " .. (change.filepath or change.file or "unknown"), vim.log.levels.WARN)
		return false
	end

	-- Open the file in a buffer
	local bufnr = vim.fn.bufnr(change.filepath, true)
	vim.api.nvim_set_current_buf(bufnr)
	vim.api.nvim_buf_call(bufnr, function()
		vim.cmd("edit " .. vim.fn.fnameescape(change.filepath))
	end)

	review_state.active_bufnr = bufnr

	-- Clear previous extmarks
	clear_extmarks(bufnr)

	local ns = get_namespace()
	local conf = config.get()

	-- Highlight the region being changed
	for i = change.start_line, change.end_line do
		if i < vim.api.nvim_buf_line_count(bufnr) then
			vim.api.nvim_buf_add_highlight(bufnr, ns, conf.highlights.change, i, 0, -1)
		end
	end

	-- Add virtual text showing the diff
	local virt_lines = format_diff_lines(change)
	local line = math.min(change.start_line, vim.api.nvim_buf_line_count(bufnr) - 1)

	vim.api.nvim_buf_set_extmark(bufnr, ns, line, 0, {
		virt_lines = virt_lines,
		virt_lines_above = true,
	})

	-- Move cursor to the change location
	vim.api.nvim_win_set_cursor(0, { line + 1, 0 })

	-- Center the view
	vim.cmd("normal! zz")

	return true
end

-- Apply a change to the file
local function apply_change(change)
	if not change.start_line then
		return false
	end

	local bufnr = vim.fn.bufnr(change.filepath)
	if bufnr == -1 then
		return false
	end

	-- Handle Write operations (entire file replacement)
	if change.type == "write" then
		local new_lines = vim.split(change.new_content, "\n")
		vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, new_lines)
	else
		-- Handle Edit operations using hunks
		if not change.hunks or #change.hunks == 0 then
			-- Fallback: no hunks, use old behavior
			local new_lines = vim.split(change.new_content, "\n")
			local old_line_count = change.end_line - change.start_line + 1
			vim.api.nvim_buf_set_lines(bufnr, change.start_line, change.start_line + old_line_count, false, new_lines)
		else
			-- Apply each hunk at the correct position
			local offset = 0 -- Track line offset from previous hunks

			for _, hunk in ipairs(change.hunks) do
				-- Calculate the target line in the buffer
				-- start_line is where we found the old_content in the file (0-indexed)
				-- hunk.removed.start is the line number in the old_content (1-indexed)
				-- We need to adjust by -1 to convert to 0-indexed
				local target_line = change.start_line + hunk.removed.start - 1 + offset
				local lines_to_delete = hunk.removed.count

				-- Replace the lines with new content from the hunk
				vim.api.nvim_buf_set_lines(bufnr, target_line, target_line + lines_to_delete, false, hunk.added.lines)

				-- Update offset for next hunk
				-- If we added more lines than we removed, subsequent hunks need to account for this
				offset = offset + (hunk.added.count - hunk.removed.count)
			end
		end
	end

	return true
end

-- Reject a change (just mark as reviewed, don't apply)
local function reject_change(change)
	-- Could mark as rejected in the session if we want to track that
	-- For now, we just skip it
	return true
end

-- Navigate to next change
local function next_change()
	if not review_state.changes or #review_state.changes == 0 then
		return
	end

	review_state.current_index = review_state.current_index + 1

	if review_state.current_index > #review_state.changes then
		vim.notify("No more changes. Review complete!", vim.log.levels.INFO)
		M.finish_review()
		return
	end

	local change = review_state.changes[review_state.current_index]
	show_change_inline(change)
end

-- Navigate to previous change
local function prev_change()
	if not review_state.changes or #review_state.changes == 0 then
		return
	end

	review_state.current_index = math.max(1, review_state.current_index - 1)

	local change = review_state.changes[review_state.current_index]
	show_change_inline(change)
end

-- Accept current change and move to next
local function accept_current()
	if not review_state.changes or review_state.current_index > #review_state.changes then
		return
	end

	local change = review_state.changes[review_state.current_index]

	if apply_change(change) then
		-- Clear the virtual text immediately after applying
		if review_state.active_bufnr then
			clear_extmarks(review_state.active_bufnr)
		end

		-- Clean up lock file if this was intercepted from lock
		if change.lock_filepath then
			local interceptor = require("ncc.interceptor")
			interceptor.clear_lock(change.lock_filepath)
		end

		vim.notify(string.format("Applied change %d/%d", change.index or 1, #review_state.changes), vim.log.levels.INFO)

		-- If this was the only change (auto-review mode), finish
		if #review_state.changes == 1 then
			M.finish_review()
		else
			next_change()
		end
	else
		vim.notify("Failed to apply change", vim.log.levels.ERROR)
	end
end

-- Reject current change and move to next
local function reject_current()
	if not review_state.changes or review_state.current_index > #review_state.changes then
		return
	end

	local change = review_state.changes[review_state.current_index]

	if reject_change(change) then
		-- Clear the virtual text immediately after rejecting
		if review_state.active_bufnr then
			clear_extmarks(review_state.active_bufnr)
		end

		-- Clean up lock file if this was intercepted from lock
		if change.lock_filepath then
			local interceptor = require("ncc.interceptor")
			interceptor.clear_lock(change.lock_filepath)
		end

		-- File is already showing original content, no need to revert
		vim.notify(string.format("Rejected change %d/%d", change.index or 1, #review_state.changes), vim.log.levels.INFO)

		-- If this was the only change (auto-review mode), finish
		if #review_state.changes == 1 then
			M.finish_review()
		else
			next_change()
		end
	end
end

-- Setup keymaps for review
local function setup_keymaps(bufnr)
	local conf = config.get()
	local opts = { buffer = bufnr, noremap = true, silent = true }

	-- Store the keymaps so we can clean them up later
	local maps = {
		{ conf.keymaps.accept, accept_current, "Accept current change" },
		{ conf.keymaps.reject, reject_current, "Reject current change" },
		{ conf.keymaps.next_change, next_change, "Next change" },
		{ conf.keymaps.prev_change, prev_change, "Previous change" },
		{ conf.keymaps.quit, M.finish_review, "Quit review" },
	}

	for _, map in ipairs(maps) do
		vim.keymap.set("n", map[1], map[2], vim.tbl_extend("force", opts, { desc = map[3] }))
	end

	review_state.keymaps_set[bufnr] = maps
end

-- Clear keymaps after review
local function clear_keymaps(bufnr)
	if not review_state.keymaps_set[bufnr] then
		return
	end

	local conf = config.get()
	for _, map in ipairs(review_state.keymaps_set[bufnr]) do
		pcall(vim.keymap.del, "n", map[1], { buffer = bufnr })
	end

	review_state.keymaps_set[bufnr] = nil
end

-- Finish the review session
function M.finish_review()
	-- Clear extmarks
	if review_state.active_bufnr then
		clear_extmarks(review_state.active_bufnr)
		clear_keymaps(review_state.active_bufnr)
	end

	-- Reset state
	review_state = {
		changes = nil,
		current_index = 1,
		namespace_id = review_state.namespace_id, -- Keep namespace
		active_bufnr = nil,
		keymaps_set = {},
	}

	vim.notify("Review finished", vim.log.levels.INFO)
end

-- Intercept a change detected via lock file
function M.intercept_change(bufnr, filepath)
	log("intercept_change called for bufnr=" .. bufnr .. " filepath=" .. filepath)
	local interceptor = require("ncc.interceptor")

	-- Read lock file
	local lock_data = interceptor.read_lock(filepath)
	if not lock_data then
		log("ERROR: Failed to read lock file for: " .. filepath)
		vim.notify("NCC: Failed to read lock file for: " .. filepath, vim.log.levels.ERROR)
		return
	end
	log("Lock data read successfully")

	-- File currently has Claude's NEW content (from disk)
	-- We need to replace it with ORIGINAL content
	local original_lines = vim.split(lock_data.original_file, "\n")
	vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, original_lines)
	vim.bo[bufnr].modified = false

	-- Create change object for diff display
	local change = {
		filepath = filepath,
		type = lock_data.tool_type,
		old_content = lock_data.old_content,
		new_content = lock_data.new_content,
		original_file = lock_data.original_file,
		tool = lock_data.tool_name,
		session_id = lock_data.session_id,
		applied = false,
		reviewed = false,
	}

	-- Parse change to compute hunks and line positions
	log("Calling parser.parse_change")
	local parsed = parser.parse_change(change)
	log(string.format("Parsed change: start_line=%s, end_line=%s, hunks=%d",
		tostring(parsed.start_line), tostring(parsed.end_line), #(parsed.hunks or {})))

	-- Add reference to lock data for cleanup
	parsed.lock_filepath = filepath

	-- Set up review state
	review_state.changes = { parsed }
	review_state.current_index = 1
	review_state.active_bufnr = bufnr

	-- Show the diff UI
	log("Calling show_change_inline")
	local shown = show_change_inline(parsed)
	log(string.format("show_change_inline returned: %s", tostring(shown)))
	if shown then
		log("Setting up keymaps and showing notification")
		setup_keymaps(bufnr)
		vim.notify("NCC: Claude Code made a change - review it now", vim.log.levels.INFO)
	else
		log("ERROR: show_change_inline returned false, UI not displayed")
	end
end


-- Setup autocmds to intercept file changes
function M.enable_auto_review()
	log("enable_auto_review called")
	if autocmd_id then
		log("Auto-review already enabled")
		vim.notify("NCC auto-review already enabled", vim.log.levels.WARN)
		return
	end

	local interceptor = require("ncc.interceptor")

	-- Clean up old locks on startup
	log("Cleaning up old locks")
	interceptor.cleanup_old_locks()

	local group = vim.api.nvim_create_augroup("NccAutoReview", { clear = true })
	log("Created autocmd group NccAutoReview")

	-- Handler for both cases: buffer loaded or just opened
	local function handle_potential_change(bufnr, filepath)
		log("handle_potential_change: bufnr=" .. bufnr .. " filepath=" .. filepath)
		if interceptor.has_pending_change(filepath) then
			log("Pending change detected, scheduling intercept_change")
			vim.schedule(function()
				M.intercept_change(bufnr, filepath)
			end)
		else
			log("No pending change detected")
		end
	end

	-- Case 1: File is already loaded when Claude writes (external change detected)
	vim.api.nvim_create_autocmd("FileChangedShellPost", {
		group = group,
		callback = function(args)
			log("FileChangedShellPost triggered for buffer " .. args.buf)
			local filepath = vim.api.nvim_buf_get_name(args.buf)
			log("FileChangedShellPost filepath: " .. filepath)
			handle_potential_change(args.buf, filepath)
		end,
	})
	log("Created FileChangedShellPost autocmd")

	-- Case 2: File opened after Claude wrote it
	vim.api.nvim_create_autocmd("BufReadPost", {
		group = group,
		callback = function(args)
			log("BufReadPost triggered for buffer " .. args.buf)
			local filepath = vim.api.nvim_buf_get_name(args.buf)
			log("BufReadPost filepath: " .. filepath)
			handle_potential_change(args.buf, filepath)
		end,
	})
	log("Created BufReadPost autocmd")

	-- Case 3: Prevent user from saving during active review
	vim.api.nvim_create_autocmd("BufWritePre", {
		group = group,
		callback = function(args)
			-- Check if this buffer has an active review
			if review_state.active_bufnr == args.buf and review_state.changes then
				vim.notify(
					"NCC: Please accept or reject the change first (or press 'q' to quit review)",
					vim.log.levels.WARN
				)
				-- Cancel the write
				return true -- This prevents the write
			end
		end,
	})

	autocmd_id = true
	log("Auto-review enabled successfully")
end

-- Disable auto-review
function M.disable_auto_review()
	if not autocmd_id then
		vim.notify("NCC auto-review not enabled", vim.log.levels.WARN)
		return
	end

	vim.api.nvim_del_augroup_by_name("NccAutoReview")
	autocmd_id = nil
	vim.notify("NCC auto-review disabled", vim.log.levels.INFO)
end

return M
