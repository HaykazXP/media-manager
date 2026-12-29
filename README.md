# Media Manager

A small, native Mac app that finds the photos, videos and audio scattered across your Mac and helps you put them in order, one file at a time.

![The Organize tab](docs/organize.png)

## Vision

Media piles up in Downloads, on the Desktop and on old drives, and most of it never gets a proper name or place. Media Manager aims to make sorting it simple:

- **You decide.** The app finds files. You choose what to keep, where it goes and what it's called.
- **Your files stay yours.** They remain normal files in normal folders, not locked inside a library.
- **Private.** Everything stays on your Mac: no account, no uploads, no tracking.
- **Simple.** Three tabs, and nothing to set up.

## Features

- **Scanner:** scan the whole Mac or one folder, or repeat the last scan every 15 minutes in the background.
- **Organize:** preview each new file, rename it, tag it, then keep it, move it or put it in the Trash. The date and time are added as a tag automatically.
- **Search:** find files by name, tag or date (`2024-07` and `july 2024` both work). With nothing typed, it shows recent files.

## Install

You need macOS 14 or later and Apple's Command Line Tools (`xcode-select --install`). Full Xcode is not required.

```bash
git clone https://github.com/HaykazXP/media-manager.git
cd media-manager
./build.sh
```

This creates `Media Manager.app` in the same folder. Drag it to Applications and open it.

## How to use

1. In **Scanner**, click **Scan Folder…** or **Scan Whole Mac**. macOS asks for access to your folders the first time.
2. In **Organize**, go through the files. **Save & Next** (⌘ Return) saves and moves on; the arrows skip.
3. In **Search**, click a file to edit it, or right-click to open it, show it in Finder or delete it.

## Good to know

- Saving changes the real file: a new name renames it, and **Move to** moves it. Other files are never overwritten.
- Deleted files go to the Trash. Their tags are not kept.
- "Whole Mac" means your home folder, the shared folder and connected drives. System files, hidden folders and the Photos library are skipped.
- Tags live in the app's own index at `~/Library/Application Support/Media Manager`. They are not written into the files.

## Status

This is an early version (0.1). There is no undo for renaming or moving yet. Bug reports and ideas are welcome in [Issues](https://github.com/HaykazXP/media-manager/issues).

## License

[MIT](LICENSE)
