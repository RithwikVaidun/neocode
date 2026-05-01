#!/usr/bin/env bash
# NCC (Neo Claude Code) - PreToolUse Hook
# Creates lock file BEFORE Claude Code writes to enable interception

set -e

# Skip if we're in the neocode repo itself (except test folder)
if [[ "$(pwd)" == *"/neocode"* && "$(pwd)" != *"/neocode/test"* ]]; then
	exit 0
fi

# Get session ID from environment or generate one
SESSION_ID="${NCC_SESSION:-$(date +%Y%m%d-%H%M%S)-$$}"
PENDING_DIR="${HOME}/.ncc/pending"
LOG_FILE="$HOME/rithwik/projects/neocode/neocode.log"

# Create directories
mkdir -p "${PENDING_DIR}"

# Read JSON input from Claude Code via stdin
INPUT=$(cat)
#log this
echo "[HOOK] PRE: Input received: $(echo "$INPUT" | jq -c .)" >> "$LOG_FILE"

# Check if jq is available
if ! command -v jq &> /dev/null; then
	echo "[HOOK] ERROR: jq not found" >> "$LOG_FILE"
	exit 0  # Don't fail the hook, just skip
fi

# Parse tool information
TOOL_NAME=$(echo "$INPUT" | jq -r '.tool_name')
FILE_PATH=$(echo "$INPUT" | jq -r '.tool_input.file_path')

# Skip if no file path (not a file operation)
if [ "$FILE_PATH" = "null" ] || [ -z "$FILE_PATH" ]; then
	exit 0
fi

# Make file path absolute
if [ -f "$FILE_PATH" ]; then
	FILE_PATH=$(cd "$(dirname "$FILE_PATH")" && pwd)/$(basename "$FILE_PATH")
elif [ -d "$(dirname "$FILE_PATH")" ]; then
	# File doesn't exist yet, but directory does
	FILE_PATH=$(cd "$(dirname "$FILE_PATH")" && pwd)/$(basename "$FILE_PATH")
fi

# Read CURRENT file content (before Claude's write)
if [ -f "$FILE_PATH" ]; then
	ORIGINAL_FILE=$(cat "$FILE_PATH")
else
	ORIGINAL_FILE=""
fi

# Extract old/new content based on tool type
case "$TOOL_NAME" in
	"Edit")
		OLD_CONTENT=$(echo "$INPUT" | jq -r '.tool_input.old_string')
		NEW_CONTENT=$(echo "$INPUT" | jq -r '.tool_input.new_string')
		TOOL_TYPE="edit"
		echo "[HOOK] PRE: Edit $FILE_PATH" >> "$LOG_FILE"
		;;
	"Write")
		OLD_CONTENT=""
		NEW_CONTENT=$(echo "$INPUT" | jq -r '.tool_input.content')
		TOOL_TYPE="write"
		echo "[HOOK] PRE: Write $FILE_PATH" >> "$LOG_FILE"
		;;
	"NotebookEdit")
		OLD_CONTENT=""
		NEW_CONTENT=$(echo "$INPUT" | jq -r '.tool_input.new_source')
		TOOL_TYPE="notebook"
		echo "[HOOK] PRE: NotebookEdit $FILE_PATH" >> "$LOG_FILE"
		;;
	*)
		exit 0
		;;
esac

# Create lock file name (hash of filepath)
# Try md5sum first (Linux), then md5 (macOS)
if command -v md5sum &> /dev/null; then
	LOCK_NAME=$(echo -n "$FILE_PATH" | md5sum | cut -d' ' -f1)
elif command -v md5 &> /dev/null; then
	LOCK_NAME=$(echo -n "$FILE_PATH" | md5 | cut -d' ' -f1)
else
	# Fallback to sha256
	LOCK_NAME=$(echo -n "$FILE_PATH" | shasum -a 256 | cut -d' ' -f1 | cut -c1-32)
fi

LOCK_FILE="${PENDING_DIR}/${LOCK_NAME}.lock"

# Create lock file with all data
TIMESTAMP=$(date +%s)
cat > "$LOCK_FILE" <<EOF
{
  "filepath": $(echo -n "$FILE_PATH" | jq -Rs .),
  "timestamp": $TIMESTAMP,
  "tool_name": "$TOOL_NAME",
  "tool_type": "$TOOL_TYPE",
  "original_file": $(echo -n "$ORIGINAL_FILE" | jq -Rs .),
  "old_content": $(echo -n "$OLD_CONTENT" | jq -Rs .),
  "new_content": $(echo -n "$NEW_CONTENT" | jq -Rs .)
}
EOF

echo "[HOOK] PRE: Lock created" >> "$LOG_FILE"

exit 0
