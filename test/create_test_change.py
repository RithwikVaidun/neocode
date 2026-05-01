#!/usr/bin/env python3
"""
Create a test change for NCC without invoking Claude Code.

This script:
1. Takes a start file (original) and target file (desired state)
2. Computes the diff to extract old_content and new_content
3. Generates a lock file in ~/.ncc/pending/ with proper md5 naming
4. Writes the target content to the output file (simulating Claude's write)
"""

import argparse
import json
import time
import os
import hashlib
import difflib
from pathlib import Path


def compute_md5_hash(filepath):
    """Compute md5 hash of filepath (same as pre_capture.sh)."""
    return hashlib.md5(filepath.encode()).hexdigest()


def find_diff_section(original_lines, target_lines):
    """
    Find the changed section between original and target.
    Returns (old_content, new_content, start_line_in_original).

    Mimics Claude Code's Edit tool by including context for the change.
    For additions, includes surrounding context as the anchor.
    """
    # Use unified diff to find changes with context
    diff = list(difflib.unified_diff(original_lines, target_lines, lineterm='', n=3))

    if len(diff) <= 2:  # No changes (just headers)
        return "", "", 0

    # Parse the diff to find first change hunk
    old_start = None
    old_count = 0
    new_start = None
    new_count = 0

    for line in diff:
        if line.startswith('@@'):
            # Parse hunk header: @@ -old_start,old_count +new_start,new_count @@
            import re
            match = re.match(r'@@ -(\d+)(?:,(\d+))? \+(\d+)(?:,(\d+))? @@', line)
            if match:
                old_start = int(match.group(1)) - 1  # Convert to 0-indexed
                old_count = int(match.group(2)) if match.group(2) else 1
                new_start = int(match.group(3)) - 1
                new_count = int(match.group(4)) if match.group(4) else 1
                break

    if old_start is None:
        return "", "", 0

    # For Claude Code compatibility, include context
    # Extract the actual changed section with surrounding context
    context_lines = 3  # lines of context to include

    # Expand the range to include context
    context_old_start = max(0, old_start - context_lines)
    context_old_end = min(len(original_lines), old_start + old_count + context_lines)

    context_new_start = max(0, new_start - context_lines)
    context_new_end = min(len(target_lines), new_start + new_count + context_lines)

    # Extract content with context
    old_content = ''.join(original_lines[context_old_start:context_old_end])
    new_content = ''.join(target_lines[context_new_start:context_new_end])

    return old_content, new_content, context_old_start


def create_test_change(start_file, target_file, output_file, write_mode=False):
    """
    Create a test change by generating lock file and writing target content.

    Args:
        start_file: Path to original file content
        target_file: Path to desired file content
        output_file: Where to write the target content (simulates Claude's write)
        write_mode: If True, treat as Write operation (entire file replacement)

    Note: Always uses test/pending directory (local to project) to avoid polluting real locks.
    """
    # Read files
    with open(start_file, 'r') as f:
        original_content = f.read()

    with open(target_file, 'r') as f:
        target_content = f.read()

    # Get absolute path of output file
    output_path = os.path.abspath(output_file)

    # Compute diff
    if write_mode:
        # Write operation: entire file is new_content
        tool_name = "Write"
        tool_type = "write"
        old_content = ""
        new_content = target_content
    else:
        # Edit operation: find the changed section
        tool_name = "Edit"
        tool_type = "edit"

        original_lines = original_content.splitlines(keepends=True)
        target_lines = target_content.splitlines(keepends=True)

        old_content, new_content, start_line = find_diff_section(original_lines, target_lines)

        print(f"Found change at line {start_line}")
        print(f"Old content ({len(old_content)} chars):")
        print(f"  {repr(old_content[:100])}...")
        print(f"New content ({len(new_content)} chars):")
        print(f"  {repr(new_content[:100])}...")

    # Create lock data
    lock_data = {
        "filepath": output_path,
        "timestamp": int(time.time()),
        "tool_name": tool_name,
        "tool_type": tool_type,
        "original_file": original_content,
        "old_content": old_content,
        "new_content": new_content
    }

    # Generate lock file name using md5 hash
    lock_hash = compute_md5_hash(output_path)

    # Use ~/.ncc/pending directory (where NCC expects lock files)
    pending_dir = os.path.expanduser("~/.ncc/pending")
    os.makedirs(pending_dir, exist_ok=True)

    lock_path = os.path.join(pending_dir, f"{lock_hash}.lock")

    # Write lock file
    with open(lock_path, 'w') as f:
        json.dump(lock_data, f, indent=2)

    print(f"\n✓ Lock file created: {lock_path}")
    print(f"  Tool: {tool_name} ({tool_type})")
    print(f"  Target file: {output_path}")

    # Wait to ensure lock file is detected by file watcher first
    # This needs to be long enough for nvim's file watcher to pick up the lock file
    # before we modify the actual file
    time.sleep(0.5)

    # Write target content to output file (simulate Claude's write)
    os.makedirs(os.path.dirname(output_path), exist_ok=True)
    with open(output_path, 'w') as f:
        f.write(target_content)

    print(f"✓ Target content written to: {output_path}")
    print(f"\nNow open the file in nvim to see the diff UI!")


def main():
    parser = argparse.ArgumentParser(
        description="Create a test change for NCC without invoking Claude Code"
    )
    parser.add_argument(
        '--start-file',
        required=True,
        help='Path to original file content'
    )
    parser.add_argument(
        '--target-file',
        required=True,
        help='Path to desired file content'
    )
    parser.add_argument(
        '--output-file',
        required=True,
        help='Where to write the change (will be modified)'
    )
    parser.add_argument(
        '--write',
        action='store_true',
        help='Treat as Write operation (entire file replacement)'
    )

    args = parser.parse_args()

    # Validate files exist
    if not os.path.exists(args.start_file):
        print(f"Error: Start file not found: {args.start_file}")
        return 1

    if not os.path.exists(args.target_file):
        print(f"Error: Target file not found: {args.target_file}")
        return 1

    create_test_change(
        args.start_file,
        args.target_file,
        args.output_file,
        write_mode=args.write
    )

    return 0


if __name__ == '__main__':
    exit(main())
