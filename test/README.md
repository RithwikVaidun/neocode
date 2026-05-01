# NCC Testing System

Test the NCC (Neo Claude Code) change review system without actually invoking Claude Code.

## Quick Start

### 1. Configure nvim to use test directory

Add this to your NCC setup (when testing in the neocode project):

```lua
require("ncc").setup({
  pending_dir = vim.fn.getcwd() .. "/test/pending",
  -- ... other options
})
```

This uses a local `test/pending` directory, keeping test locks completely separate from real Claude Code locks.

### 2. Run the full test scenario
```bash
./test/run_test_scenario.sh
```

This will walk you through 3 scenarios:
1. Adding a function (Edit operation)
2. Adding another function sequentially (tests that previous changes are preserved)
3. Full file replacement (Write operation)

### 3. Create individual test changes

```bash
python3 test/create_test_change.py \
  --start-file test/fixtures/calc_v1.py \
  --target-file test/fixtures/calc_v2.py \
  --output-file test/calculator.py
```

Then open `test/calculator.py` in nvim to see the diff UI.

## How It Works

The test system simulates what Claude Code does:

1. **Before Claude writes**: A lock file is created in `test/pending/` with:
   - Original file content
   - Old content (section being replaced)
   - New content (replacement section)

2. **Claude's write**: The target file is written to disk

3. **NCC intercepts**: Neovim detects the lock file and shows the diff UI

**Note**: Test scripts use `test/pending/` (local to the project) to avoid polluting the real `~/.ncc/pending/` directory.

## Test Fixtures

Located in `test/fixtures/`:

- `calc_v1.py` - Original (add + subtract functions)
- `calc_v2.py` - With multiply added
- `calc_v3.py` - With multiply + divide added

## Commands

### Create a test change (Edit mode)
```bash
python3 test/create_test_change.py \
  --start-file <original> \
  --target-file <desired> \
  --output-file <where-to-write>
```

### Create a test change (Write mode - full file replacement)
```bash
python3 test/create_test_change.py \
  --start-file <original> \
  --target-file <desired> \
  --output-file <where-to-write> \
  --write
```

### Clean up test locks
```bash
rm -rf test/pending
```

### View logs
```bash
tail -f ~/rithwik/projects/neocode/neocode.log
```

## Testing Scenarios

### Scenario 1: Single change
Test that a single change can be accepted/rejected correctly.

```bash
python3 test/create_test_change.py \
  --start-file test/fixtures/calc_v1.py \
  --target-file test/fixtures/calc_v2.py \
  --output-file test/calculator.py
```

### Scenario 2: Sequential changes (critical!)
Test that accepting change #1, then showing change #2 preserves change #1.

```bash
# Change 1: v1 → v2 (add multiply)
python3 test/create_test_change.py \
  --start-file test/fixtures/calc_v1.py \
  --target-file test/fixtures/calc_v2.py \
  --output-file test/calculator.py

# Accept it in nvim, then:

# Change 2: v2 → v3 (add divide)
python3 test/create_test_change.py \
  --start-file test/fixtures/calc_v2.py \
  --target-file test/fixtures/calc_v3.py \
  --output-file test/calculator.py
```

**Expected**: After rejecting change #2, the multiply function from change #1 should still be there!

### Scenario 3: Write mode
Test full file replacement.

```bash
python3 test/create_test_change.py \
  --start-file test/fixtures/calc_v1.py \
  --target-file test/fixtures/calc_v3.py \
  --output-file test/calculator.py \
  --write
```

## Creating Custom Test Cases

1. Create fixture files in `test/fixtures/`
2. Use `create_test_change.py` to generate locks
3. Open the output file in nvim with NCC enabled

## Troubleshooting

**Lock file not detected?**
- Check that NCC is configured to use test dir: `pending_dir = vim.fn.getcwd() .. "/test/pending"`
- Check that NCC auto-review is enabled (`:lua require("ncc.diff").enable_auto_review()`)
- Check logs: `tail -f ~/rithwik/projects/neocode/neocode.log`

**Diff not showing correctly?**
- Verify lock file exists: `ls test/pending/`
- Check lock file content: `cat test/pending/*.lock | jq`
- Verify nvim config uses correct directory

**Multiple locks showing up?**
- Clean up old locks: `rm -rf test/pending`
