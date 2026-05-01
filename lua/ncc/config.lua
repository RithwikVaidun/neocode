-- NCC Configuration Module

local M = {}

-- Default configuration
M.defaults = {
	-- Lock file directory (where Claude Code writes pending changes)
	-- Can be overridden for testing (e.g., "./test/pending")
	pending_dir = vim.fn.expand("~/.ncc/pending"),

	-- Keymaps for diff review
	keymaps = {
		accept = "<leader>a",
		reject = "<leader>r",
		next_change = "]c",
		prev_change = "[c",
		quit = "q",
	},

	-- Highlight groups for diff display
	highlights = {
		delete = "DiffDelete",
		add = "DiffAdd",
		change = "DiffChange",
		text = "DiffText",
	},

	-- Auto-open review after detecting changes
	auto_review = false,

	-- Show notifications when changes are detected
	notify_on_changes = true,

	-- Notification level
	notify_level = vim.log.levels.INFO,

	-- Debounce delay for autocmd handlers (milliseconds)
	-- Prevents rapid-fire autocmd cascades that can freeze nvim
	debounce_delay = 100,

	-- Use virtual lines below instead of above (more stable)
	virt_lines_above = false,
}

-- Current configuration (merged with user config)
M.options = {}

-- Setup function to merge user config with defaults
function M.setup(user_config)
	M.options = vim.tbl_deep_extend("force", M.defaults, user_config or {})

	return M.options
end

-- Get current configuration
function M.get()
	if vim.tbl_isempty(M.options) then
		return M.setup()
	end
	return M.options
end

return M
