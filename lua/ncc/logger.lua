-- NCC Unified Logger Module
-- Single log file for all NCC operations

local M = {}

-- Get log file path from config
local function get_log_file()
	local config = require("ncc.config")
	local conf = config.get()
	return conf.log_file
end

-- Log a message with module prefix
function M.log(module_name, message)
	local log_file = get_log_file()
	local timestamp = os.date("%Y-%m-%d %H:%M:%S")
	local log_line = string.format("[%s] [%s] %s\n", timestamp, module_name, message)

	-- Ensure log directory exists
	local log_dir = vim.fn.fnamemodify(log_file, ":h")
	vim.fn.mkdir(log_dir, "p")

	-- Append to log file
	local file = io.open(log_file, "a")
	if file then
		file:write(log_line)
		file:close()
	end
end

-- Convenience wrappers for specific modules
function M.interceptor(msg)
	M.log("INTERCEPTOR", msg)
end

function M.diff(msg)
	M.log("DIFF", msg)
end

function M.parser(msg)
	M.log("PARSER", msg)
end

function M.init(msg)
	M.log("INIT", msg)
end

-- Get log file path (for external scripts)
function M.get_log_path()
	return get_log_file()
end

return M
