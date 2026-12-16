# claude-drop

Bilder från iPhone rakt in i ett Claude Code-projekt: ingen AirDrop, ingen HEIC-konvertering och ingen kopiering för hand.

- **`/foto`** i Claude Code öppnar en meny vid muspekaren: *Ta bild*, *Skanna dokument*, *Lägg till skiss* (Continuity Camera) eller *Välj bland tagna bilder …* (Bilder-biblioteket / iCloud).
- Bilden hamnar i `./foton/` som JPEG (skanningar som PDF), och Claude tittar på den direkt.

```sh
./build.sh                      # bygger build/ClaudeDrop.app
claude-drop foto [--flera]      # ta bild med mobilen
claude-drop välj                # redan tagna bilder, flerval
claude-drop skanna              # dokumentskanning → PDF
claude-drop airdrop [minuter]   # plocka upp det som AirDroppats till ~/Downloads
#   --till DIR                  # annan målkatalog än ./foton
```

Skillen ligger i `skill/` och är symlänkad till `~/.claude/skills/foto`.

## Bra att veta

- Continuity-valen (*Take Photo* m.fl.) kommer från SidecarUI, inte från AppKit. Menyvalet skapas med AppKits privata `+[NSMenuItem standardImportFromDeviceMenuItem]` och knyts till mottagaren med `-[SidecarMenuController updateMenu:withEvent:withFlags:withResponder:]`. Mottagaren måste vara en **textvy** (`NSTextView`), annars förblir valen gråa. Den publika identifieraren `NSMenuItem.importFromDeviceIdentifier` fylls bara i när valet sitter i en huvudmeny, och en bakgrundsapp har ingen huvudmeny.
- Felsökning: `CLAUDE_DROP_DEBUG=1` loggar menyns innehåll och valideringen till stderr.
- Appen startar om sig själv via `open`. Startad direkt från en terminal får den inte fokus, och utan fokus fyller macOS inte i Continuity Camera-raden.
- Bildväljaren (PHPicker) kräver ingen behörighet till biblioteket. Den lämnar ut bara de bilder du väljer, och HEIC levereras som JPEG.
