# MancosShale

Generative Badlands in Processing (Java), nach Luftbildern des Mancos Shale in Utah.
Schwesterprojekt von [ErosionsRelief](https://github.com/H3153nb3rg/ErosionsRelief), mit gleicher Bedienung und gleichem Export.

| Relief | Linien |
|---|---|
| ![Relief](examples/relief.jpg) | ![Linien](examples/linien.jpg) |
| **Papercut** | **Linien auf Papercut** |
| ![Papercut](examples/papercut.jpg) | ![Kombination](examples/kombination.jpg) |

Alle vier Bilder zeigen dieselbe Landschaft (Seed 501, Startwerte).

## Start

    git clone https://github.com/H3153nb3rg/MancosShale

Dann `MancosShale.pde` in Processing öffnen. Der Ordner muss `MancosShale` heißen.

## Idee

Tonstein bekommt seine Form aus zwei Gegenspielern: Hangkriechen rundet die Kämme,
Wasser schneidet scharfe Kerben.

    dz/dt = U - K * sqrt(A) * S + D * Laplace(z)

1. **Rücken:** wenige breite Rücken und Haupttäler, von grob nach fein gerechnet
2. **Rillen:** kurze zweite Phase mit wenig Hangkriechen, dichte Rillen quer zum Kamm
3. **Licht:** tiefe Sonne, Schlagschatten, Kämme und Mulden ergeben den Tonwert

## Darstellungen

| Taste | Name | Ergebnis | SVG |
|---|---|---|---|
| 1 | Relief | fotonah, mit Bodenkorn, Gesteinsbändern und Brocken | nein |
| 2 | Linien | Falllinien und Talkerben, im Schatten dicht und kräftig | ja |
| 3 | Papercut | gestapelte Papierformen aus Licht oder Höhe | ja |

Unter *Linien > Untergrund* lassen sich Linien und Papercut kombinieren.

## Tasten

- Auf/Ab Parameter, Links/Rechts ändern (Shift x10), Tab nächste Gruppe
- R neuer Seed, E neu berechnen, Leertaste Pause, H HUD
- T TIFF, P PNG, S SVG, M Höhenkarte, X alles (landet in `export/`)

## Wichtigste Regler

- **Rückenbreite:** klein = viele verzweigte Rücken, groß = wenige runde Kuppen
- **Steilheit** und **Sonnenhöhe:** steuern, wie viel im Schatten liegt
- **Rillentiefe / Rillenabstand:** Feinzeichnung der Hänge
- **Kammrichtung / Streckung:** Ausrichtung der Rücken
- **Mäander:** wie stark Täler und Wash pendeln, 0 = aus, höher = unruhiger
- **Vereinfachung mm** (Papercut): höher = ruhigere, abstraktere Formen
- **Raster:** 1536 ist Standard. Zum Ausprobieren 768, für den A2-Druck des Reliefs 2048

Das Rauschen ist selbst implementiert: Ein Seed ergibt überall dasselbe Bild.
