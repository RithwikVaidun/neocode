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

-- Filesystem watcher for lock files
local lock_watcher = nil

-- State for current review
local review_state = {
	changes = nil,
	current_index = 1,
	namespace_id = nil,
	active_bufnr = nil,
	keymaps_set = {},
	is_processing = false, -- Guard against re-entry
}

-- Visited buffers cache (similar to avante.nvim)
-- Tracks which buffers have pending changes and their state
local visited_buffers = setmetatable({}, {
	__index = function(t, k)
		if type(k) == "number" then
			return t[vim.api.nvim_buf_get_name(k)]
		end
	end,
})

-- Debounce timers per buffer
local debounce_timers = {}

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

-- Add a buffer to the visited buffers cache
local function add_visited_buffer(bufnr, filepath, change)
	local name = filepath or vim.api.nvim_buf_get_name(bufnr)
	visited_buffers[name] = {
		bufnr = bufnr,
		tick = vim.b[bufnr].changedtick,
		change = change,
		filepath = name,
	}
	log("Added buffer to visited cache: " .. name)
end

-- Remove a buffer from the visited buffers cache
local function remove_visited_buffer(bufnr)
	local name = vim.api.nvim_buf_get_name(bufnr)
	visited_buffers[name] = nil
	log("Removed buffer from visited cache: " .. name)
end

-- Check if buffer needs processing (tick changed)
local function needs_processing(bufnr)
	local name = vim.api.nvim_buf_get_name(bufnr)
	local cached = visited_buffers[name]
	if not cached then
		return false
	end
	-- Check if buffer changed since last processing
	return cached.tick ~= vim.b[bufnr].changedtick
end

-- Update buffer tick after processing
local function update_buffer_tick(bufnr)
	local name = vim.api.nvim_buf_get_name(bufnr)
	if visited_buffers[name] then
		visited_buffers[name].tick = vim.b[bufnr].changedtick
	end
end

-- Debounce wrapper to prevent rapid-fire autocmd cascades
local function debounce(bufnr, func, delay)
	local conf = config.get()
	delay = delay or conf.debounce_delay or 100 -- use config or default to 100ms
	local name = vim.api.nvim_buf_get_name(bufnr)

	-- Cancel existing timer for this buffer
	if debounce_timers[name] then
		debounce_timers[name]:stop()
		debounce_timers[name] = nil
	end

	-- Create new timer
	debounce_timers[name] = vim.defer_fn(function()
		debounce_timers[name] = nil
		func()
	end, delay)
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

-- Show a change inline in the buffer (now called from decoration provider)
local function show_change_inline(change)
	if not change.start_line then
		vim.notify("Could not locate change in file: " .. (change.filepath or change.file or "unknown"), vim.log.levels.WARN)
		return false
	end

	-- Schedule buffer operations to avoid blocking UI
	vim.schedule(function()
		-- Check if buffer is still valid
		if not change.filepath or change.filepath == "" then
			log("ERROR: Invalid filepath in show_change_inline")
			return
		end

		-- Open the file in a buffer
		local bufnr = vim.fn.bufnr(change.filepath, true)

		-- Only switch to buffer if not already current
		if vim.api.nvim_get_current_buf() ~= bufnr then
			vim.api.nvim_set_current_buf(bufnr)
		end

		-- Load file if not loaded
		if not vim.api.nvim_buf_is_loaded(bufnr) then
			vim.api.nvim_buf_call(bufnr, function()
				vim.cmd("edit " .. vim.fn.fnameescape(change.filepath))
			end)
		end

		review_state.active_bufnr = bufnr

		-- Clear previous extmarks
		clear_extmarks(bufnr)

		-- Render the diff UI
		render_diff_ui(bufnr, change)

		-- Move cursor to the change location
		local line = math.min(change.start_line, vim.api.nvim_buf_line_count(bufnr) - 1)
		vim.api.nvim_win_set_cursor(0, { line + 1, 0 })

		-- Center the view
		vim.cmd("normal! zz")
	end)

	return true
end

-- Render diff UI for a buffer (called by show_change_inline and decoration provider)
function render_diff_ui(bufnr, change)
	if not vim.api.nvim_buf_is_valid(bufnr) then
		return
	end

	local ns = get_namespace()
	local conf = config.get()

	-- Clear previous extmarks first
	clear_extmarks(bufnr)

	-- Highlight the region being changed
	for i = change.start_line, change.end_line do
		if i < vim.api.nvim_buf_line_count(bufnr) then
			vim.api.nvim_buf_add_highlight(bufnr, ns, conf.highlights.change, i, 0, -1)
		end
	end

	-- Add virtual text showing the diff
	local virt_lines = format_diff_lines(change)
	local line = math.min(change.start_line, vim.api.nvim_buf_line_count(bufnr) - 1)

	-- Use config option for virt_lines placement
	vim.api.nvim_buf_set_extmark(bufnr, ns, line, 0, {
		virt_lines = virt_lines,
		virt_lines_above = conf.virt_lines_above,
	})

	update_buffer_tick(bufnr)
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
		remove_visited_buffer(review_state.active_bufnr)
	end

	-- Reset state
	review_state = {
		changes = nil,
		current_index = 1,
		namespace_id = review_state.namespace_id, -- Keep namespace
		active_bufnr = nil,
		keymaps_set = {},
		is_processing = false,
	}

	vim.notify("Review finished", vim.log.levels.INFO)
end

-- Intercept a change detected via lock file (refactored with scheduling)
function M.intercept_change(bufnr, filepath)
	-- Guard against re-entry
	if review_state.is_processing then
		log("WARN: Already processing a change, skipping")
		return
	end

	review_state.is_processing = true
	log("intercept_change called for bufnr=" .. bufnr .. " filepath=" .. filepath)

	-- Schedule I/O operations to avoid blocking UI
	vim.schedule(function()
		local interceptor = require("ncc.interceptor")

		-- Read lock file (I/O operation)
		local lock_data = interceptor.read_lock(filepath)
		if not lock_data then
			log("ERROR: Failed to read lock file for: " .. filepath)
			vim.notify("NCC: Failed to read lock file for: " .. filepath, vim.log.levels.ERROR)
			review_state.is_processing = false
			return
		end
		log("Lock data read successfully")

		-- Schedule buffer manipulation separately
		vim.schedule(function()
			-- Check buffer is still valid
			if not vim.api.nvim_buf_is_valid(bufnr) then
				log("ERROR: Buffer no longer valid")
				review_state.is_processing = false
				return
			end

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

			-- Add to visited buffers cache
			add_visited_buffer(bufnr, filepath, parsed)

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
				vim.schedule(function()
					vim.notify("NCC: Claude Code made a change - review it now", vim.log.levels.INFO)
				end)
			else
				log("ERROR: show_change_inline returned false, UI not displayed")
			end

			review_state.is_processing = false
		end)
	end)
end


-- Setup decoration provider for lazy rendering (similar to avante.nvim)
function setup_decoration_provider()
	local ns = get_namespace()

	vim.api.nvim_set_decoration_provider(ns, {
		on_win = function(_, _, bufnr, _, _)
			-- Only process buffers in the visited cache
			local name = vim.api.nvim_buf_get_name(bufnr)
			local cached = visited_buffers[name]

			if not cached then
				return false -- No decoration for this buffer
			end

			-- Check if buffer needs re-processing (tick changed)
			if needs_processing(bufnr) then
				log("Decoration provider: buffer tick changed, re-rendering")
				-- Re-render the diff UI
				if cached.change then
					render_diff_ui(bufnr, cached.change)
				end
			end

			return true -- We handled this buffer
		end,
	})

	log("Decoration provider set up")
end

-- Handle a detected lock file
local function handle_lock_file(lock_filename)
	log("handle_lock_file called for: " .. lock_filename)

	local interceptor = require("ncc.interceptor")
	local lock_path = vim.fn.expand("~/.ncc/pending") .. "/" .. lock_filename

	-- Read the lock file to get the actual filepath
	vim.schedule(function()
		local lock_data = interceptor.read_lock_by_path(lock_path)
		if not lock_data then
			log("ERROR: Could not read lock file: " .. lock_path)
			return
		end

		local filepath = lock_data.filepath
		log("Lock file is for: " .. filepath)

		-- Check if we have a buffer for this file
		local bufnr = vim.fn.bufnr(filepath)

		if bufnr ~= -1 and vim.api.nvim_buf_is_loaded(bufnr) then
			-- Buffer is loaded - handle it immediately
			log("Buffer is loaded (bufnr=" .. bufnr .. "), intercepting change")
			M.intercept_change(bufnr, filepath)
		else
			-- Buffer not loaded yet - mark for intercept on next load
			log("Buffer not loaded yet, marking for pending intercept")
			visited_buffers[filepath] = {
				pending_intercept = true,
				lock_path = lock_path,
			}
		end
	end)
end

-- Setup filesystem watcher for lock files
function setup_lock_watcher()
	local lock_dir = vim.fn.expand("~/.ncc/pending")

	-- Ensure directory exists
	vim.fn.mkdir(lock_dir, "p")

	-- Create filesystem watcher
	lock_watcher = vim.uv.new_fs_event()

	local function on_change(err, filename, events)
		if err then
			log("ERROR: Filesystem watcher error: " .. tostring(err))
			return
		end

		-- Filter for .lock files only
		if filename and filename:match("%.lock$") then
			log("Lock file event detected: " .. filename)
			-- Debounce: filesystem can fire multiple events for one file
			debounce(0, function()
				handle_lock_file(filename)
			end, 50) -- 50ms debounce for filesystem events
		end
	end

	-- Start watching the directory
	lock_watcher:start(lock_dir, {}, vim.schedule_wrap(on_change))

	log("Filesystem watcher started for: " .. lock_dir)
end

-- Setup autocmds to intercept file changes (refactored with debouncing)
function M.enable_auto_review()
	log("enable_auto_review called")
	if autocmd_id then
		log("Auto-review already enabled")
		vim.notify("NCC auto-review already enabled", vim.log.levels.WARN)
		return
	end

	local interceptor = require("ncc.interceptor")

	-- Clean up old locks on startup (scheduled to avoid blocking)
	log("Cleaning up old locks")
	vim.schedule(function()
		interceptor.cleanup_old_locks()
	end)

	local group = vim.api.nvim_create_augroup("NccAutoReview", { clear = true })
	log("Created autocmd group NccAutoReview")

	-- Handler for both cases: buffer loaded or just opened (with debouncing)
	local function handle_potential_change(bufnr, filepath)
		log("handle_potential_change: bufnr=" .. bufnr .. " filepath=" .. filepath)

		-- Debounce to prevent rapid-fire autocmd cascades
		debounce(bufnr, function()
			-- Check if interceptor has pending change (scheduled to avoid I/O blocking)
			vim.schedule(function()
				if interceptor.has_pending_change(filepath) then
					log("Pending change detected, calling intercept_change")
					M.intercept_change(bufnr, filepath)
				else
					log("No pending change detected")
				end
			end)
		end) -- Use config debounce_delay
	end

	-- Case 1: File changed externally (fallback for edge cases)
	vim.api.nvim_create_autocmd("FileChangedShell", {
		group = group,
		callback = function(args)
			log("FileChangedShell triggered for buffer " .. args.buf)
			local filepath = vim.api.nvim_buf_get_name(args.buf)
			log("FileChangedShell filepath: " .. filepath)

			-- Check if there's a pending change (lock file exists)
			if interceptor.has_pending_change(filepath) then
				log("Lock file exists, auto-reloading buffer")
				-- Tell nvim to reload the file automatically
				vim.v.fcs_choice = "reload"
				return
			end
		end,
	})
	log("Created FileChangedShell autocmd")

	-- Case 2: File opened after Claude wrote it (check for pending intercepts)
	vim.api.nvim_create_autocmd("BufReadPost", {
		group = group,
		callback = function(args)
			log("BufReadPost triggered for buffer " .. args.buf)
			local filepath = vim.api.nvim_buf_get_name(args.buf)
			log("BufReadPost filepath: " .. filepath)

			-- Check if this file has a pending intercept from filesystem watcher
			local cached = visited_buffers[filepath]
			if cached and cached.pending_intercept then
				log("Found pending intercept, triggering immediately")
				M.intercept_change(args.buf, filepath)
			else
				-- Fallback: check if lock file exists
				handle_potential_change(args.buf, filepath)
			end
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

	-- Case 4: Clean up visited buffers cache when buffer is deleted
	vim.api.nvim_create_autocmd("BufDelete", {
		group = group,
		callback = function(args)
			local name = vim.api.nvim_buf_get_name(args.buf)
			if visited_buffers[name] then
				log("BufDelete: Removing buffer from visited cache: " .. name)
				visited_buffers[name] = nil
				-- Also clean up debounce timer
				if debounce_timers[name] then
					debounce_timers[name]:stop()
					debounce_timers[name] = nil
				end
			end
		end,
	})

	-- Case 5: Graceful cleanup on exit
	vim.api.nvim_create_autocmd("VimLeavePre", {
		group = group,
		callback = function()
			-- Stop filesystem watcher before exiting
			if lock_watcher then
				lock_watcher:stop()
				log("Stopped filesystem watcher on exit")
			end
		end,
	})

	-- Set up decoration provider (lazy rendering)
	setup_decoration_provider()

	-- Set up filesystem watcher (event-driven, no polling!)
	setup_lock_watcher()

	autocmd_id = true
	log("Auto-review enabled successfully")
end

-- Disable auto-review
function M.disable_auto_review()
	if not autocmd_id then
		vim.notify("NCC auto-review not enabled", vim.log.levels.WARN)
		return
	end

	-- Stop filesystem watcher
	if lock_watcher then
		lock_watcher:stop()
		lock_watcher = nil
		log("Stopped filesystem watcher")
	end

	vim.api.nvim_del_augroup_by_name("NccAutoReview")
	autocmd_id = nil
	vim.notify("NCC auto-review disabled", vim.log.levels.INFO)
end

return M
