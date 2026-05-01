-- NCC Interceptor Module - Lock file management for detecting Claude Code writes

local M = {}

-- Get the lock directory path
local function get_lock_dir()
	local config = require("ncc.config")
	return config.get().pending_dir
end

-- Get lock file path for a given filepath
function M.get_lock_path(filepath)
	-- Normalize to absolute path
	local abs_path = vim.fn.fnamemodify(filepath, ":p")

	-- Create hash using md5 (via shell command since Lua doesn't have built-in md5)
	local hash = vim.fn.system("echo -n " .. vim.fn.shellescape(abs_path) .. " | md5sum | cut -d' ' -f1"):gsub("\n", "")

	-- Fallback to sha256 if md5sum not available (macOS uses md5 not md5sum)
	if hash == "" or hash:match("command not found") then
		-- Try macOS md5
		hash = vim.fn.system("echo -n " .. vim.fn.shellescape(abs_path) .. " | md5"):gsub("\n", "")
	end

	local lock_path = get_lock_dir() .. "/" .. hash .. ".lock"

	-- Return lock path
	return lock_path
end

-- Check if a file has a pending Claude Code write
function M.has_pending_change(filepath)
	local lock_path = M.get_lock_path(filepath)
	local exists = vim.fn.filereadable(lock_path) == 1
	return exists
end

-- Read and parse lock file
function M.read_lock(filepath)
	local lock_path = M.get_lock_path(filepath)

	if vim.fn.filereadable(lock_path) == 0 then
		return nil
	end

	local content = table.concat(vim.fn.readfile(lock_path), "\n")
	local ok, data = pcall(vim.fn.json_decode, content)

	if not ok then
		-- Corrupted lock file
		vim.notify("NCC: Corrupted lock file: " .. lock_path, vim.log.levels.WARN)
		return nil
	end

	return data
end

-- Read lock file by direct path (for filesystem watcher)
function M.read_lock_by_path(lock_path)
	if vim.fn.filereadable(lock_path) == 0 then
		return nil
	end

	local content = table.concat(vim.fn.readfile(lock_path), "\n")
	local ok, data = pcall(vim.fn.json_decode, content)

	if not ok then
		-- Corrupted lock file
		vim.notify("NCC: Corrupted lock file: " .. lock_path, vim.log.levels.WARN)
		return nil
	end

	return data
end

-- Delete lock file after handling
function M.clear_lock(filepath)
	local lock_path = M.get_lock_path(filepath)
	if vim.fn.filereadable(lock_path) == 1 then
		vim.fn.delete(lock_path)
	end
end

-- Clean up orphaned locks (older than 1 hour)
function M.cleanup_old_locks()
	local lock_dir = get_lock_dir()

	-- Create directory if it doesn't exist
	vim.fn.mkdir(lock_dir, "p")

	local locks = vim.fn.glob(lock_dir .. "/*.lock", false, true)
	local now = os.time()
	local max_age = 3600 -- 1 hour

	for _, lock_path in ipairs(locks) do
		local ok, content = pcall(function()
			return table.concat(vim.fn.readfile(lock_path), "\n")
		end)

		if ok then
			local parse_ok, data = pcall(vim.fn.json_decode, content)

			if parse_ok and data.timestamp then
				if (now - data.timestamp) > max_age then
					vim.fn.delete(lock_path)
				end
			end
		end
	end
end

return M
