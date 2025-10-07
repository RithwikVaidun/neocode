# #!/usr/bin/env bash
# # NCC (Neo Claude Code) - PostToolUse Hook
# # Captures Edit/Write/NotebookEdit operations from Claude Code
#
# set -e
#
# # Get session ID from environment or generate one
# SESSION_ID="${NCC_SESSION:-$(date +%Y%m%d-%H%M%S)-$$}"
# SESSION_DIR="${HOME}/.ncc/sessions"
# SESSION_FILE="${SESSION_DIR}/${SESSION_ID}.json"
# LOG_FILE="${HOME}/.ncc/neocode.log"
#
# # Create session directory if it doesn't exist
# mkdir -p "${SESSION_DIR}"
#
# # Read JSON input from Claude Code via stdin
# INPUT=$(cat)
#
#
# # Extract tool information using jq (if available) or basic parsing
# if command -v jq &> /dev/null; then
#     TOOL_NAME=$(echo "$INPUT" | jq -r '.tool_name')
#     FILE_PATH=$(echo "$INPUT" | jq -r '.tool_input.file_path')
#
#     # Capture original file content (before Claude's changes)
#     ORIGINAL_FILE=$(echo "$INPUT" | jq -r '.tool_response.originalFile // ""')
#
#     # Handle different tool types
#     case "$TOOL_NAME" in
#         "Edit")
#             OLD_STRING=$(echo "$INPUT" | jq -r '.tool_input.old_string')
#             NEW_STRING=$(echo "$INPUT" | jq -r '.tool_input.new_string')
#             CHANGE_TYPE="edit"
#             echo "[HOOK] POST: Edit $FILE_PATH" >> "$LOG_FILE"
#             ;;
#         "Write")
#             NEW_STRING=$(echo "$INPUT" | jq -r '.tool_input.content')
#             OLD_STRING=""
#             CHANGE_TYPE="write"
#             echo "[HOOK] POST: Write $FILE_PATH" >> "$LOG_FILE"
#             ;;
#         "NotebookEdit")
#             NEW_STRING=$(echo "$INPUT" | jq -r '.tool_input.new_source')
#             OLD_STRING=""
#             CHANGE_TYPE="notebook"
#             echo "[HOOK] POST: NotebookEdit $FILE_PATH" >> "$LOG_FILE"
#             ;;
#         *)
#             exit 0
#             ;;
#     esac
# else
#     # Fallback: basic grep parsing (less reliable)
#     TOOL_NAME=$(echo "$INPUT" | grep -o '"tool_name":"[^"]*"' | cut -d'"' -f4)
#     FILE_PATH=$(echo "$INPUT" | grep -o '"file_path":"[^"]*"' | cut -d'"' -f4)
#
#     # For simplicity, just store the raw input
#     CHANGE_TYPE="unknown"
#     OLD_STRING=""
#     NEW_STRING=""
# fi
#
# # Create change entry
# TIMESTAMP=$(date +%s)
# CHANGE_ENTRY=$(cat <<EOF
# {
#   "timestamp": $TIMESTAMP,
#   "tool": "$TOOL_NAME",
#   "type": "$CHANGE_TYPE",
#   "file": "$FILE_PATH",
#   "old_content": $(echo "$OLD_STRING" | jq -Rs .),
#   "new_content": $(echo "$NEW_STRING" | jq -Rs .),
#   "original_file": $(echo "$ORIGINAL_FILE" | jq -Rs .),
#   "applied": false,
#   "reviewed": false
# }
# EOF
# )
#
# # Initialize session file if it doesn't exist
# if [ ! -f "$SESSION_FILE" ]; then
#     echo '{"session_id":"'"$SESSION_ID"'","started_at":'"$TIMESTAMP"',"changes":[]}' > "$SESSION_FILE"
# fi
#
# # Append change to session file
# if command -v jq &> /dev/null; then
#     # Use jq to properly append to the changes array
#     TMP_FILE=$(mktemp)
#     jq ".changes += [$CHANGE_ENTRY]" "$SESSION_FILE" > "$TMP_FILE"
#     mv "$TMP_FILE" "$SESSION_FILE"
# else
#     # Fallback: manual append (less safe)
#     # This is a simple implementation and may not handle all edge cases
#     sed -i.bak 's/\]$/,'"$(echo "$CHANGE_ENTRY" | tr -d '\n')"']/' "$SESSION_FILE"
#     rm -f "${SESSION_FILE}.bak"
# fi
#
# # Update current session pointer
# echo "$SESSION_ID" > "${SESSION_DIR}/.current"
#
# # DO NOT clean up lock file here!
# # The lock file should persist so Neovim can detect it
# # Neovim will clean it up when user accepts/rejects the change
# # Only automatic cleanup happens via the 1-hour TTL in interceptor.cleanup_old_locks()
#
# echo "[HOOK] POST: Change saved to session" >> "$LOG_FILE"
#
# exit 0
