# claude-drop

[![Support me on Patreon](https://img.shields.io/badge/Patreon-Support%20my%20work-FF424D?style=flat&logo=patreon&logoColor=white)](https://www.patreon.com/AndersBjarby)

Get photos from your iPhone straight into a [Claude Code](https://claude.com/claude-code) project. You don't have to AirDrop them, convert HEIC files or copy anything by hand.

Type **`/foto`** in Claude Code. A menu opens at the mouse pointer:

- **Take Photo**, **Scan Documents**, **Add Sketch**: your iPhone's camera wakes up. Use the photo on the phone, and it lands in `./photos/` in the project.
- **Choose from photos …**: the macOS Photos picker, with your iCloud photos and multiple selection.

Claude then looks at the images, so you can go straight on to what you wanted them for. You can also just say *"import the photo I took yesterday"* or *"put it in assets"*.

It's the same Continuity Camera feature you get from right-clicking the desktop and choosing *Import from iPhone*, made into a command.

## Install

macOS 14 or later, with the Xcode command line tools for `swiftc`. The iPhone needs to be signed in to the same Apple Account as the Mac, with Wi-Fi and Bluetooth on. It does not need to be unlocked.

```sh
git clone https://github.com/fltman/claude-drop.git
cd claude-drop
./install.sh
```

This builds `build/ClaudeDrop.app`, links `claude-drop` into `~/.local/bin` and links the skill into `~/.claude/skills/foto`.

## Command line

```sh
claude-drop photo [--many]      # menu: take a photo, scan, sketch or choose from photos
claude-drop pick                # Photos picker directly, multiple selection
claude-drop scan                # like photo, but scans are kept as PDF
claude-drop airdrop [minutes]   # collect what was AirDropped to ~/Downloads (default: last 15 min)
#   --to DIR                    # somewhere other than ./photos
#   --timeout SEC               # how long to wait for the phone (default 300)
```

Each saved file is printed as an absolute path on its own line. The exit code is 0 when at least one image was saved, 1 when cancelled or nothing was found, and 2 on errors.

The output format is:

- Photos are saved as JPEG.
- Scans are saved as PDF.
- Sketches are saved as PNG.
- HEIC, TIFF and DNG files from the picker or from AirDrop are converted to JPEG, keeping orientation and metadata.

Continuity Camera delivers photos at about 1440 × 1920. If you need full resolution, take the photo as usual and use *Choose from photos …*.

Swedish aliases work too: `foto`, `skanna`, `välj`, `--till`, `--flera`.

## How it works, and a caveat

Apps get Continuity Camera through the documented menu identifier `NSMenuItem.importFromDeviceIdentifier`. AppKit only fills that item in when it sits in the app's main menu. `claude-drop` is a background helper without a main menu, so the camera menu relies on undocumented parts of macOS:

1. **Building the menu item.** AppKit's private `+[NSMenuItem standardImportFromDeviceMenuItem]` creates the *Import from iPhone* item with a submenu of devices.
2. **Enabling the device items.** The items belong to SidecarUI's `SidecarMenuController`. They stay disabled until it is told which responder receives the image, through `updateMenu:withEvent:withFlags:withResponder:`.
3. **Receiving the image.** Sidecar only enables the items when that responder is a text insertion view. The receiver is therefore an invisible `NSTextView` that takes the image off the pasteboard before anything is inserted.
4. **Reaching the phone.** Clicking a device item in a hand-built context menu doesn't reach the phone. Each item carries a `SidecarServiceAction`, and calling its `invokeWithResponder:` does.

A future macOS update can break this. The Photos picker (`PHPicker`) and the AirDrop mode use only public APIs. The picker also needs no access to your library: it hands over only the photos you pick.

There is one more workaround. An app started from a terminal is not allowed to take focus, and without focus the Continuity menu stays empty. `claude-drop` therefore relaunches itself through `open` and passes the output back to the terminal.

To debug, run with `CLAUDE_DROP_DEBUG=1`. It logs the menu's device items and what was received to stderr.

## License

MIT
