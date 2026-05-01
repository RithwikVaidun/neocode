-- NCC (Neo Claude Code) - Main Plugin Entry Point

local config = require("ncc.config")
local diff = require("ncc.diff")

local M = {}

-- Setup function called by user in their config
function M.setup(opts)
	opts = opts or {}

	-- Initialize configuration
	config.setup(opts)

	-- Create commands
	M.create_commands()

	-- Enable auto-review by default (unless explicitly disabled)
	if opts.enabled ~= false then
		vim.notify("NCC: Auto-review enabled", vim.log.levels.INFO)
		diff.enable_auto_review()
	else
		vim.notify("NCC: Auto-review disabled (enabled=false)", vim.log.levels.WARN)
	end
end

-- Create user commands
function M.create_commands()
	-- :NccStart - Show status (auto-review is enabled by default)
	vim.api.nvim_create_user_command("NccStart", function()
		vim.notify("NCC auto-review is already enabled by default", vim.log.levels.INFO)
	end, {
		desc = "NCC auto-review status (enabled by default)",
	})

	-- :NccStop - Stop auto-review mode
	vim.api.nvim_create_user_command("NccStop", function()
		diff.disable_auto_review()
	end, {
		desc = "Disable NCC auto-review mode",
	})

	-- :NccDebug - Show debug info
	vim.api.nvim_create_user_command("NccDebug", function()
		local interceptor = require("ncc.interceptor")
		local logger = require("ncc.logger")
		local current_file = vim.api.nvim_buf_get_name(0)

		print("NCC Debug Info:")
		print("Current file: " .. current_file)
		print("Lock path: " .. interceptor.get_lock_path(current_file))
		print("Has pending change: " .. tostring(interceptor.has_pending_change(current_file)))

		-- List all lock files
		local conf = config.get()
		local locks = vim.fn.glob(conf.pending_dir .. "/*.lock", false, true)
		print("Lock files found: " .. #locks)
		for _, lock in ipairs(locks) do
			print("  - " .. lock)
		end

		-- Show log file location
		print("\nLog file:")
		print("  " .. logger.get_log_path())
	end, {
		desc = "Show NCC debug information",
	})
end

return M
