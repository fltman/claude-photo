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

- Appen startar om sig själv via `open`. Startad direkt från en terminal får den inte fokus, och utan fokus fyller macOS inte i Continuity Camera-raden.
- Bildväljaren (PHPicker) kräver ingen behörighet till biblioteket. Den lämnar ut bara de bilder du väljer, och HEIC levereras som JPEG.
