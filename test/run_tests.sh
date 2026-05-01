#!/bin/bash
# Test runner for NCC with configurable file paths

#=============================================================================
# CONFIGURATION - Edit these paths as needed
#=============================================================================

# Test fixtures directory
TEST_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# File paths for test scenarios
START_FILE="fixtures/calc_v1.py"
TARGET_FILE="fixtures/calc_v2.py"
OUTPUT_FILE="output.py"

# Test mode: "edit" or "write"
TEST_MODE="edit"

#=============================================================================
# Script
#=============================================================================

set -e  # Exit on error

echo "======================================"
echo "NCC Test Runner"
echo "======================================"
echo ""
echo "Configuration:"
echo "  Start file:  ${START_FILE}"
echo "  Target file: ${TARGET_FILE}"

# Validate files exist
if [[ ! -f "${START_FILE}" ]]; then
    echo "Error: Start file not found: ${START_FILE}"
    exit 1
fi

if [[ ! -f "${TARGET_FILE}" ]]; then
    echo "Error: Target file not found: ${TARGET_FILE}"
    exit 1
fi

# Initialize output file with start file content
cp "${START_FILE}" "${OUTPUT_FILE}"

# Run the test
echo "Running create_test_change.py..."
echo ""

if [[ "${TEST_MODE}" == "write" ]]; then
    python3 "${TEST_DIR}/create_test_change.py" \
        --start-file "${START_FILE}" \
        --target-file "${TARGET_FILE}" \
        --output-file "${OUTPUT_FILE}" \
        --write
else
    python3 "${TEST_DIR}/create_test_change.py" \
        --start-file "${START_FILE}" \
        --target-file "${TARGET_FILE}" \
        --output-file "${OUTPUT_FILE}"
fi

echo ""
echo "======================================"
echo "Test complete!"
echo "Open ${OUTPUT_FILE} in nvim to see the diff UI"
echo "======================================"
