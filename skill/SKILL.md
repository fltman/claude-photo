---
name: foto
description: Get photos from the user's iPhone straight into the current project — take a new photo with the phone (Continuity Camera), scan a document, add a sketch, or pick photos already taken from the Photos library (iCloud). HEIC becomes JPEG automatically. Use when the user says /foto, "take a photo", "snap a picture with my phone", "import photos", "get the picture from my phone", "scan this document", "I just AirDropped a picture" — or in Swedish "ta ett foto", "ta en bild med mobilen", "importera bilder", "hämta bilden från telefonen", "skanna dokumentet", "bilden jag just tog".
allowed-tools: Bash(claude-drop:*), Read
---

# /foto — photos from the iPhone into the project

Tool: `claude-drop` (installed by `install.sh` in the claude-drop repo into `~/.local/bin`).

## Pick the mode from what the user said

| The user wants … | Command |
|---|---|
| a new photo / a scan / just "/foto" | `claude-drop photo` — menu at the mouse pointer: Take Photo · Scan Documents · Add Sketch · **Choose from photos …** |
| a photo already taken ("the picture I took yesterday", "import photos") | `claude-drop pick` — the Photos picker directly, multiple selection |
| to scan a document | `claude-drop scan` — same menu, the scan is saved as PDF |
| several photos in a row | add `--many` (the menu comes back until they choose Done) |
| already AirDropped | `claude-drop airdrop [minutes]` — collects images from ~/Downloads (default 15 min) |

The default destination is `./photos/` in the project. If the user names a place ("put it in assets") → `--to assets`.

## Running

- Run with Bash **timeout 600000** — the user needs time to take the photo.
- Stdout = one absolute path per saved file. Exit code 1 = cancelled or nothing found (not an error — just say so briefly).
- If stderr says "No iPhone or iPad found": suggest `claude-drop pick` (photos already taken) or AirDrop + `claude-drop airdrop`.

## Afterwards

1. Read every saved image with Read so you see it (PDFs too).
2. Say briefly what was saved and where (relative path), and carry on with what the user wanted to do with it.
3. If `photos/` is new in a git repo: ask whether it should go into `.gitignore` or be committed — don't decide on your own.
