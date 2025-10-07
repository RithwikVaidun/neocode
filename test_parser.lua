-- Test script to debug the parser issue
local parser = require("ncc.parser")

-- Simulate the lock file data
local change = {
	filepath = "/tmp/test_calc.py",
	type = "edit",
	old_content = [[def subtract(a, b):
    """Subtract b from a."""
    return a - b]],
	new_content = [[def subtract(a, b):
    """Subtract b from a."""
    return a - b


def divide(a, b):
    """Divide a by b."""
    return a / b]],
	original_file = [[def add(a, b):
    """Add two numbers."""
    return a + b


def subtract(a, b):
    """Subtract b from a."""
    return a - b]],
}

print("=== Testing Parser ===")
local parsed = parser.parse_change(change)

print(string.format("start_line: %s", tostring(parsed.start_line)))
print(string.format("end_line: %s", tostring(parsed.end_line)))

if parsed.start_line then
	print(string.format("\nShould replace lines %d to %d (0-indexed)",
		parsed.start_line, parsed.start_line + vim.split(change.old_content, "\n")))

	local old_lines = vim.split(change.old_content, "\n")
	local new_lines = vim.split(change.new_content, "\n")
	print(string.format("Old content: %d lines", #old_lines))
	print(string.format("New content: %d lines", #new_lines))
	print(string.format("\nReplacing lines %d-%d with %d new lines",
		parsed.start_line, parsed.start_line + #old_lines - 1, #new_lines))
end
