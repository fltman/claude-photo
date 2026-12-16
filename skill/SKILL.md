---
name: foto
description: Hämta bilder från användarens iPhone rakt in i det aktuella projektet — ta ett nytt foto med mobilen (Continuity Camera), skanna ett dokument, eller välja bland redan tagna bilder i Bilder-biblioteket (iCloud). HEIC blir JPEG automatiskt. Använd när användaren säger /foto, "ta ett foto", "ta en bild med mobilen", "importera bilder", "hämta bilden från telefonen", "skanna dokumentet", "jag airdroppade en bild", "bilden jag just tog".
allowed-tools: Bash(/Users/andersbj/Projekt/claude-drop/build/ClaudeDrop.app/Contents/MacOS/claude-drop:*), Read
---

# /foto — bilder från iPhone in i projektet

Verktyget: `~/Projekt/claude-drop/build/ClaudeDrop.app/Contents/MacOS/claude-drop`
(saknas det: kör `~/Projekt/claude-drop/build.sh` först).

## Välj läge efter vad användaren sa

| Användaren vill … | Kommando |
|---|---|
| ta ett nytt foto / skanna / generellt "/foto" | `claude-drop foto` — meny vid muspekaren: Ta bild · Skanna dokument · Lägg till skiss · **Välj bland tagna bilder …** |
| ha en redan tagen bild ("bilden jag tog i går", "importera bilder") | `claude-drop välj` — Bilder-väljaren direkt, flerval |
| skanna ett dokument | `claude-drop skanna` — samma meny, sparar skanningen som PDF |
| ta flera bilder i rad | lägg till `--flera` (menyn kommer tillbaka tills man väljer Klar) |
| har redan AirDroppat | `claude-drop airdrop [minuter]` — plockar bilder från ~/Downloads (standard 15 min) |

Standardmålet är `./foton/` i projektet. Nämner användaren en plats ("lägg den i assets") → `--till assets`.

## Körning

- Kör med Bash **timeout 600000** — användaren ska hinna ta bilden.
- Stdout = en absolut sökväg per sparad fil. Exitkod 1 = avbrutet eller inget hittat (inget fel — säg bara det kort).
- Står det "Ingen iPhone/iPad hittades" på stderr: föreslå `claude-drop välj` (redan tagna bilder) eller AirDrop + `claude-drop airdrop`.

## Efteråt

1. Läs varje sparad bild med Read så att du ser den (PDF:er också).
2. Säg kort vad som sparades och var (relativ sökväg), och fortsätt med det användaren ville göra med bilden.
3. Är `foton/` ny i ett git-repo: fråga om den ska in i `.gitignore` eller committas — gör inte det på eget bevåg.
