# DiskSpaceFinder

Show disk usage on MacOS.

DiskSpaceFinder is a native macOS SwiftUI app for scanning a folder or volume, sorting disk usage by allocated size, and moving selected files or directories to the macOS Trash.

## Run

```sh
swift run DiskSpaceFinder
```

## Package

Build a distributable app bundle and DMG:

```sh
./scripts/package_app.sh
```

Outputs:

- `dist/DiskSpaceFinder.app`
- `dist/DiskSpaceFinder-0.1.0.dmg`

By default, the app is ad-hoc signed. This is fine for local use, but other Macs may still show Gatekeeper warnings. To sign with a paid Apple Developer ID certificate:

```sh
SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" ./scripts/package_app.sh
```

## Behavior

- Scans start from a user-selected folder or volume.
- Directories are shown as a size-sorted tree.
- Directory contents are scanned concurrently with bounded per-directory parallelism for better performance on large trees.
- File and directory sizes use allocated disk size, which better reflects disk space consumed than logical byte length.
- Symbolic links are listed but not followed, avoiding repeated traversal and cycles.
- Deletion moves the selected item to Trash after confirmation. The scan root itself cannot be deleted from the results.
- Items that cannot be read because of permissions or other filesystem errors are counted as skipped.
