# NCC (Neo Claude Code)

**Cursor-style diff review for CLI coding agents in Neovim**

NCC gives you granular control over changes made by Claude Code and other CLI agents. Instead of automatically applying changes, NCC captures them and lets you review, accept, or reject each change inline—just like Cursor's diff interface.

## Features

- 🎯 **Inline diff review** - See changes directly in your buffers with virtual text
- ✅ **Accept/reject control** - Approve changes one at a time or reject what you don't want
- 📝 **Session tracking** - Group all changes from a single agent run
- 🔍 **Syntax highlighting** - Clear visual distinction between additions and deletions
- ⚡ **Works with any terminal** - Run Claude Code in tmux, your terminal, anywhere
- 🔌 **Zero dependencies** - Pure Lua, no external requirements

## How It Works

1. **PreToolUse hook** - Captures file state BEFORE Claude writes and creates lock file
2. **Claude writes** - File is modified on disk
3. **Automatic detection** - Neovim detects the change and shows diff UI automatically
4. **Accept or reject** - Press `<leader>a` to accept, `<leader>r` to reject
5. **PostToolUse hook** - Records change in session history and cleans up

**No manual `:NccReview` needed!** Changes are intercepted automatically as Claude makes them.

## Installation

### Using [lazy.nvim](https://github.com/folke/lazy.nvim)

```lua
{
  dir = "/path/to/ncc",  -- Update this path
  config = function()
    require("ncc").setup({
      -- Optional configuration
      keymaps = {
        accept = "<leader>a",
        reject = "<leader>r",
        next_change = "]c",
        prev_change = "[c",
        quit = "q",
      },
    })
  end,
}
```

### Using [packer.nvim](https://github.com/wbthomason/packer.nvim)

```lua
use {
  "/path/to/ncc",  -- Update this path
  config = function()
    require("ncc").setup()
  end,
}
```

### Manual Installation

1. Clone or copy this repo to your Neovim plugin directory:
   ```bash
   git clone https://github.com/yourusername/ncc ~/.config/nvim/pack/plugins/start/ncc
   ```

2. Add to your `init.lua`:
   ```lua
   require("ncc").setup()
   ```

## Setup

### 1. Configure Claude Code Hooks

Add **both** PreToolUse and PostToolUse hooks to your Claude Code settings (`~/.config/claude/settings.json`):

```json
{
  "hooks": {
    "PreToolUse": [
      {
        "matcher": "Edit|Write|NotebookEdit",
        "hooks": [
          {
            "type": "command",
            "command": "/path/to/ncc/hook/pre_capture.sh"
          }
        ]
      }
    ],
    "PostToolUse": [
      {
        "matcher": "Edit|Write|NotebookEdit",
        "hooks": [
          {
            "type": "command",
            "command": "/path/to/ncc/hook/capture_changes.sh"
          }
        ]
      }
    ]
  }
}
```

**Important:**
- Update both paths to where you installed NCC
- Both hooks are required for automatic interception to work
- PreToolUse captures state before Claude writes
- PostToolUse records the change in session history

### 2. Install jq (Recommended)

The hook script works best with `jq` for JSON parsing:

```bash
# macOS
brew install jq

# Ubuntu/Debian
sudo apt-get install jq

# Arch
sudo pacman -S jq
```

The hook has a fallback if `jq` is not available, but `jq` is strongly recommended.

### 3. Set Session ID (Optional)

For better session tracking, set the `NCC_SESSION` environment variable before running Claude Code:

```bash
export NCC_SESSION=$(date +%Y%m%d-%H%M%S)
claude chat "add error handling to main.rs"
```

If not set, the hook will auto-generate a session ID.

## Usage

### Basic Workflow

1. **Open Neovim in your project:**
   ```bash
   cd your-project
   nvim
   ```

2. **In another terminal, run Claude Code:**
   ```bash
   export NCC_SESSION=$(date +%Y%m%d-%H%M%S)
   claude chat "refactor the authentication module"
   ```

3. **Claude makes changes** - The diff UI appears automatically in Neovim!

4. **Review and accept/reject:**
   - `<leader>a` - Accept current change
   - `<leader>r` - Reject current change
   - `]c` - Next change (if reviewing multiple)
   - `[c` - Previous change (if reviewing multiple)
   - `q` - Quit review

**No manual `:NccReview` needed!** The diff UI appears automatically when Claude modifies files.

### Commands

- `:NccReview [session_id]` - Manually review changes from a session (automatic by default)
- `:NccSessions` - List all available sessions
- `:NccCurrent` - Show current session info
- `:NccStop` - Disable automatic change detection (rarely needed)
- `:NccStart` - Show auto-review status (enabled by default)

### Example Session

```bash
# Terminal 1: Neovim running
$ cd my-project
$ nvim src/main.rs

# Terminal 2: Run Claude Code
$ export NCC_SESSION=20250103-143022
$ claude chat "add logging to all functions"

# Claude makes changes to 3 files...
✓ Edited src/main.rs   # ← Diff UI appears immediately in Neovim!
✓ Edited src/lib.rs
✓ Edited src/utils.rs
```

```vim
" In Neovim - diff appears automatically!
" You'll see inline diffs like:
" ━━━ NCC Change 1/1 ━━━
" - fn process_data() {
" + fn process_data() {
" +     log::info!("Processing data");
"
" [a]ccept [r]eject [n]ext [p]rev [q]uit

" Press 'a' to accept, 'r' to reject
" Next file opens automatically if multiple files changed
```

## Configuration

### Default Configuration

```lua
require("ncc").setup({
  -- Directory where session logs are stored
  session_dir = "~/.ncc/sessions",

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

  -- Show notifications when changes are detected
  notify_on_changes = true,
})
```

### Custom Keymaps Example

```lua
require("ncc").setup({
  keymaps = {
    accept = "<C-y>",      -- Ctrl+y to accept
    reject = "<C-n>",      -- Ctrl+n to reject
    next_change = "<Tab>", -- Tab for next
    prev_change = "<S-Tab>", -- Shift+Tab for previous
  },
})
```

## Advanced Usage

### Review Specific Session

```vim
:NccSessions  " Shows list of all sessions
" Press <CR> on a session to review it

" Or directly:
:NccReview 20250103-143022-12345
```

### Multiple Terminal Workflow (tmux)

```bash
# Pane 1: Run Claude Code
$ export NCC_SESSION=$(date +%Y%m%d-%H%M%S)
$ claude chat "implement new feature"

# Pane 2: Neovim
:NccReview
```

## Troubleshooting

### Changes not being captured

1. Verify hook is configured correctly in `~/.config/claude/settings.json`
2. Make sure hook script is executable: `chmod +x hook/capture_changes.sh`
3. Check hook script path is absolute, not relative
4. Verify `~/.ncc/sessions/` directory exists

### "No current session found" error

1. Set `NCC_SESSION` environment variable before running Claude Code
2. Or specify session ID explicitly: `:NccReview <session-id>`

### jq not found warning

Install `jq` for better JSON parsing (see Setup section). The hook will work without it but may be less reliable.

## How It Works (Technical)

1. **PreToolUse Hook** - Runs BEFORE Claude writes, captures original file content, creates lock file at `~/.ncc/pending/{hash}.lock`
2. **Claude Writes** - File is modified on disk by Claude Code
3. **Neovim Detection** - FileChangedShellPost (if buffer open) or BufReadPost (if opening file) autocmds fire
4. **Lock Check** - Neovim checks if lock file exists for the changed file
5. **Interception** - If lock exists, buffer is reverted to original content from lock file
6. **Diff UI** - Uses extmarks and virtual text to show inline diff
7. **Apply/Reject** - On accept, applies changes and deletes lock. On reject, keeps original and deletes lock
8. **PostToolUse Hook** - Records change in session log at `~/.ncc/sessions/<session-id>.json` and cleans up any remaining locks

## Roadmap

- [x] Auto-detect new changes and notify in Neovim ✅
- [ ] Support for more CLI agents (Aider, GPT-Engineer, etc.)
- [ ] Undo/redo for applied changes
- [ ] Diff algorithm improvements (better line matching)
- [ ] Export session as patch file
- [ ] Web UI for reviewing sessions
- [ ] Batch accept/reject multiple changes
- [ ] Preview mode without applying

## Contributing

Contributions welcome! This is an early-stage project.

## License

MIT

## Credits

Inspired by [Cursor](https://cursor.sh)'s inline diff interface.
