# DiskSpaceFinder Context

## Domain Terms

- **Scan root**: The folder or volume selected by the user as the top-level analysis target.
- **Disk usage item**: A scanned file, directory, or symbolic link shown in the results tree.
- **Allocated size**: The disk space reported by macOS as allocated for the item. For directories, this includes descendant allocated sizes.
- **Direct size**: The allocated size of the item itself, excluding descendant items.
- **Skipped item**: A filesystem entry that could not be inspected, usually because of permissions or transient filesystem errors.
- **Delete**: In the app UI, deletion means moving an item to the macOS Trash, not permanently unlinking it.
- **Bounded parallel scan**: Directory children are scanned with a per-directory concurrency limit. The limit improves large-tree performance without creating a task for every child in a single directory at once.

## Safety Decisions

- The scan root is not deletable from the results. To remove that directory, scan its parent and delete the directory from there.
- Symbolic links are not followed during scanning. This keeps traversal bounded and prevents cycles.
- Parallel scanning preserves cancellation behavior and continues to count unreadable entries as skipped items.
