#!/usr/bin/env bash
# NCC (Neo Claude Code) Setup Script
# Easily configure and enable NCC hooks for Claude Code

set -e

# Default configuration
NCC_REPO_DIR="${HOME}/rithwik/projects/neocode"
PENDING_DIR="${HOME}/.ncc/pending"
LOG_FILE="${NCC_REPO_DIR}/neocode.log"
HOOK_DIR="${NCC_REPO_DIR}/hook"

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Print colored message
print_msg() {
    local color=$1
    shift
    echo -e "${color}$@${NC}"
}

# Show usage
show_usage() {
    cat << EOF
NCC Setup Script - Configure Claude Code hooks for Neovim integration

Usage: $0 [command] [options]

Commands:
    install             Install/update NCC hooks in Claude Code
    uninstall          Remove NCC hooks from Claude Code
    status             Show current hook configuration
    clean              Clean up pending lock files
    logs               Show recent log entries
    config             Show current configuration
    help               Show this help message

Options:
    --pending-dir DIR  Set pending directory (default: ${PENDING_DIR})
    --log-file PATH    Set log file path (default: ${LOG_FILE})
    --repo-dir DIR     Set NCC repository directory (default: ${NCC_REPO_DIR})

Examples:
    $0 install                          # Install hooks with defaults
    $0 install --pending-dir ~/.ncc/p   # Install with custom pending dir
    $0 clean                            # Clean up lock files
    $0 logs                             # Show recent logs

Configuration:
    The hook script reads these environment variables:
    - PENDING_DIR: Where lock files are stored
    - LOG_FILE: Where debug logs are written
    - SESSION_ID: Optional session identifier

EOF
}

# Parse command line arguments
COMMAND=""
while [[ $# -gt 0 ]]; do
    case $1 in
        install|uninstall|status|clean|logs|config|help)
            COMMAND=$1
            shift
            ;;
        --pending-dir)
            PENDING_DIR="$2"
            shift 2
            ;;
        --log-file)
            LOG_FILE="$2"
            shift 2
            ;;
        --repo-dir)
            NCC_REPO_DIR="$2"
            HOOK_DIR="${NCC_REPO_DIR}/hook"
            shift 2
            ;;
        *)
            print_msg "$RED" "Unknown option: $1"
            show_usage
            exit 1
            ;;
    esac
done

# Default to help if no command
if [ -z "$COMMAND" ]; then
    show_usage
    exit 0
fi

# Check if Claude Code config exists
CLAUDE_CONFIG_DIR="${HOME}/.config/claude-code"
SETTINGS_FILE="${CLAUDE_CONFIG_DIR}/settings.json"

check_claude_code() {
    if [ ! -d "$CLAUDE_CONFIG_DIR" ]; then
        print_msg "$RED" "Error: Claude Code config directory not found: $CLAUDE_CONFIG_DIR"
        print_msg "$YELLOW" "Make sure Claude Code is installed and has been run at least once."
        exit 1
    fi
}

# Install hooks
install_hooks() {
    print_msg "$BLUE" "Installing NCC hooks..."

    check_claude_code

    # Create directories
    mkdir -p "$PENDING_DIR"
    mkdir -p "$(dirname "$LOG_FILE")"
    touch "$LOG_FILE"

    # Check if hook script exists
    if [ ! -f "${HOOK_DIR}/pre_capture.sh" ]; then
        print_msg "$RED" "Error: Hook script not found: ${HOOK_DIR}/pre_capture.sh"
        exit 1
    fi

    # Make hook executable
    chmod +x "${HOOK_DIR}/pre_capture.sh"

    # Update settings.json
    if [ ! -f "$SETTINGS_FILE" ]; then
        # Create new settings file
        cat > "$SETTINGS_FILE" << EOF
{
  "hooks": {
    "preToolUse": "${HOOK_DIR}/pre_capture.sh"
  }
}
EOF
        print_msg "$GREEN" "✓ Created new settings file with NCC hooks"
    else
        # Check if jq is available for JSON manipulation
        if ! command -v jq &> /dev/null; then
            print_msg "$YELLOW" "Warning: jq not found. Please manually add this to ${SETTINGS_FILE}:"
            print_msg "$YELLOW" "  \"hooks\": { \"preToolUse\": \"${HOOK_DIR}/pre_capture.sh\" }"
            exit 1
        fi

        # Update existing settings file
        TMP_FILE=$(mktemp)
        jq --arg hook_path "${HOOK_DIR}/pre_capture.sh" \
           '.hooks.preToolUse = $hook_path' \
           "$SETTINGS_FILE" > "$TMP_FILE"
        mv "$TMP_FILE" "$SETTINGS_FILE"
        print_msg "$GREEN" "✓ Updated settings file with NCC hooks"
    fi

    print_msg "$GREEN" "✓ NCC hooks installed successfully!"
    print_msg "$BLUE" "Configuration:"
    print_msg "$BLUE" "  Hook script: ${HOOK_DIR}/pre_capture.sh"
    print_msg "$BLUE" "  Pending dir: ${PENDING_DIR}"
    print_msg "$BLUE" "  Log file: ${LOG_FILE}"
    print_msg "$YELLOW" "\nRestart Claude Code for changes to take effect."
}

# Uninstall hooks
uninstall_hooks() {
    print_msg "$BLUE" "Uninstalling NCC hooks..."

    check_claude_code

    if [ ! -f "$SETTINGS_FILE" ]; then
        print_msg "$YELLOW" "No settings file found. Nothing to uninstall."
        exit 0
    fi

    if ! command -v jq &> /dev/null; then
        print_msg "$YELLOW" "Warning: jq not found. Please manually remove hooks from ${SETTINGS_FILE}"
        exit 1
    fi

    # Remove hook from settings
    TMP_FILE=$(mktemp)
    jq 'del(.hooks.preToolUse)' "$SETTINGS_FILE" > "$TMP_FILE"
    mv "$TMP_FILE" "$SETTINGS_FILE"

    print_msg "$GREEN" "✓ NCC hooks uninstalled successfully!"
    print_msg "$YELLOW" "Restart Claude Code for changes to take effect."
}

# Show status
show_status() {
    print_msg "$BLUE" "NCC Hook Status:"

    if [ ! -f "$SETTINGS_FILE" ]; then
        print_msg "$YELLOW" "Claude Code settings file not found"
        return
    fi

    if ! command -v jq &> /dev/null; then
        print_msg "$YELLOW" "jq not found - showing raw settings:"
        grep -A2 "hooks" "$SETTINGS_FILE" || print_msg "$YELLOW" "No hooks configured"
        return
    fi

    HOOK_PATH=$(jq -r '.hooks.preToolUse // empty' "$SETTINGS_FILE")

    if [ -z "$HOOK_PATH" ]; then
        print_msg "$RED" "✗ No hooks configured"
    else
        print_msg "$GREEN" "✓ Hook configured: $HOOK_PATH"
        if [ -f "$HOOK_PATH" ]; then
            print_msg "$GREEN" "✓ Hook script exists"
            if [ -x "$HOOK_PATH" ]; then
                print_msg "$GREEN" "✓ Hook script is executable"
            else
                print_msg "$RED" "✗ Hook script is not executable"
            fi
        else
            print_msg "$RED" "✗ Hook script not found"
        fi
    fi

    # Check directories
    if [ -d "$PENDING_DIR" ]; then
        LOCK_COUNT=$(ls -1 "$PENDING_DIR"/*.lock 2>/dev/null | wc -l)
        print_msg "$GREEN" "✓ Pending directory exists: $PENDING_DIR ($LOCK_COUNT lock files)"
    else
        print_msg "$YELLOW" "! Pending directory not found: $PENDING_DIR"
    fi

    if [ -f "$LOG_FILE" ]; then
        LOG_SIZE=$(du -h "$LOG_FILE" | cut -f1)
        print_msg "$GREEN" "✓ Log file exists: $LOG_FILE ($LOG_SIZE)"
    else
        print_msg "$YELLOW" "! Log file not found: $LOG_FILE"
    fi
}

# Clean up lock files
clean_locks() {
    print_msg "$BLUE" "Cleaning up lock files..."

    if [ ! -d "$PENDING_DIR" ]; then
        print_msg "$YELLOW" "Pending directory not found: $PENDING_DIR"
        exit 0
    fi

    LOCK_COUNT=$(ls -1 "$PENDING_DIR"/*.lock 2>/dev/null | wc -l)

    if [ "$LOCK_COUNT" -eq 0 ]; then
        print_msg "$YELLOW" "No lock files to clean"
    else
        rm -f "$PENDING_DIR"/*.lock
        print_msg "$GREEN" "✓ Cleaned up $LOCK_COUNT lock files"
    fi
}

# Show recent logs
show_logs() {
    if [ ! -f "$LOG_FILE" ]; then
        print_msg "$YELLOW" "Log file not found: $LOG_FILE"
        exit 0
    fi

    print_msg "$BLUE" "Recent log entries (last 50 lines):"
    tail -n 50 "$LOG_FILE"
}

# Show configuration
show_config() {
    print_msg "$BLUE" "NCC Configuration:"
    print_msg "$BLUE" "  Repository: $NCC_REPO_DIR"
    print_msg "$BLUE" "  Hook directory: $HOOK_DIR"
    print_msg "$BLUE" "  Pending directory: $PENDING_DIR"
    print_msg "$BLUE" "  Log file: $LOG_FILE"
    print_msg "$BLUE" "  Settings file: $SETTINGS_FILE"
}

# Execute command
case $COMMAND in
    install)
        install_hooks
        ;;
    uninstall)
        uninstall_hooks
        ;;
    status)
        show_status
        ;;
    clean)
        clean_locks
        ;;
    logs)
        show_logs
        ;;
    config)
        show_config
        ;;
    help)
        show_usage
        ;;
    *)
        print_msg "$RED" "Unknown command: $COMMAND"
        show_usage
        exit 1
        ;;
esac
