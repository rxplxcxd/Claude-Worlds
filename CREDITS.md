# Mitwirkende & Lizenzen

Diese Datei spiegelt `data/credits.json` (im Spiel: Menü → *Mitwirkende & Lizenzen*). Die Penzilla Standard Licence verlangt die Namensnennung **„Graphics created by Penzilla Design“** und die vollständige Liste aller Bearbeitungen neben dieser Nennung. Details: [docs/living_assets/LICENSES.md](docs/living_assets/LICENSES.md).

## Grafik

- **Graphics created by Penzilla Design** – https://penzilla.itch.io
- Pakete: Giant City Builder (Isometric City Builder Pack), Isometric RPG Buildings, Ultimate Protagonist (Isometric RPG Hero Creator), Giant Basic GUI Bundle, Top-Down Retro Interior.

## Bearbeitungen der Penzilla-Grafiken (vollständige Liste)

1. Verkleinert: alle Spielgrafiken auf 50 %, Oberflächen-Symbole auf 25 % (Lanczos-Filter).
2. Isometric RPG Buildings: die Ebenen der Läden (Wände, Balken, Fenster, Dach, Markise, Schild) und des Zelts zu je einem Bild zusammengesetzt und an das Raster von Giant City Builder angepasst (Breite auf eine Kachel skaliert, senkrecht leicht gestaucht).
3. Ultimate Protagonist: Einzelbilder der Animationsblätter je Animation auf den genutzten Bereich zugeschnitten; Haut- und Haarfarben durch Einfärben der weißen „Blank“-Ebene mit Penzillas eigenen Farbwerten, Kleidungsfarben aus einer eigenen Palette (Farbe aus der Palette, Schattierung aus der Helligkeit der „Blank“-Ebene, Kontur unverändert); Ebenen einer Figur zur Laufzeit zusammengesetzt; eigene Bewegungsabläufe („Clips“) aus den Original-Einzelbildern zusammengestellt (Reihenfolge, Gesichtsausdruck, leichte Kopf-/Körperverschiebung).
4. Straßenlaternen: Mast, Ausleger und Leuchte aus Giant-City-Builder-Teilen zusammengesetzt und einzeln skaliert (Mast auf realistische Höhe vergrößert).
5. Darstellung im Spiel: Tag-/Nacht-Einfärbung, weiche Durchsicht (Transparenz) wenn die Spielfigur hinter einem Gebäude steht.
6. Living Assets (im Spiel für Gebäudezustände aus der Simulation – Abnutzung, Brand, Verfall verlassener Siedlungen – und in Testgalerien): abgeleitete Zustandsbilder – Verschmutzung, abblätternder Putz, Risse, zerbrochene/vernagelte Fenster, Dachschäden, Brand- und Rußspuren, Teileinsturz, Ruine, Schutt, Bewuchs, Reparaturspuren, Schnee, Wetter auf Böden, trockene/abgestorbene/verbrannte Pflanzen, umgestürzte/zerbrochene Objekte, Fahrzeugwracks, abgenutzte Möbel – als separate Dateien; die Originale bleiben unverändert.
7. Türen: aus den Gebäudegrafiken die Türflächen ausgeschnitten und daraus Öffnungsbilder erzeugt (Türblatt um das Scharnier eingeschwenkt bzw. verschoben/hochgerollt, dahinter ein dunkler Innenraum).
8. Top-Down Retro Interior: Boden-, Wand-, Tür- und Fensterflächen werden im Spiel auf isometrische Flächen projiziert (verzerrt) und gekachelt; Möbel unverändert, verkleinert/vergrößert.
9. Umland der Siedlung: Giant-City-Builder-Bodenkacheln eingefärbt (Sand, Schnee, Fels, Wiese) und gestapelt (Hügel, Berge).

## Weitere Inhalte

- Hintergrund des Figuren-Editors: Stylized Grass & Dirt (Hersteller im Paket nicht angegeben; vom Projektinhaber bereitgestellt).
- Geprüfte, derzeit nicht verwendete Innenraum-Pakete: Kenney „Furniture Kit“, Kenney „Roguelike Indoors“, OpenGameArt-Sammlung (alle CC0, gemeinfrei).
- Eigene Effekte (Feuer, Rauch, Wetter, Funken, Belohnung): WORLDS-Projekt.
- Innenraum-Ergänzungen (80 Möbel, 9 Böden/Wände, u. a. Betten, Bad, Läden, Concordium-Ausstattung): eigene Pixelgrafik des WORLDS-Projekts in der Perspektive der Penzilla-Innenraumtafeln.
- Concordium (Weltratssitz): eigene Grafik des WORLDS-Projekts, mit einem eigenen isometrischen Renderer im Stil der Penzilla-Außenwelt erzeugt (keine Fremd- oder Penzilla-Pixel). Inschriften gesetzt in Liberation Serif (SIL Open Font License).
- Schrift und Engine: Godot Engine (MIT-Lizenz).

## Fahrzeuge (Voxel)
- **Voxel vehicles by theodd1in**:
  - https://theodd1in.itch.io/vehicles,
  - „More Simple Voxel Art Vehicles“,
  - https://theodd1in.itch.io/vehicles2.
- **Lizenz:** CC BY-SA 4.0 (https://creativecommons.org/licenses/by-sa/4.0/).
- **Bearbeitet für WORLDS:**
  - mit eigenem Renderer in der Penzilla-Isometrie gerendert (2 Ansichten),
  - auf Penzilla-Fahrzeuggröße skaliert,
  - Farben angeglichen (Scheiben hellblau, Reifen pflaumengrau, Karosserie heller),
  - Kontur ergänzt.
- Die bearbeiteten Bilder stehen ebenfalls unter **CC BY-SA 4.0**; Details in `assets/vehicles/vox/LICENSE.md`.
- Die Originaldateien (`.vox`/`.obj`) liegen nicht im Repository.

## Eigene Fahrzeuge
- Fahrrad: eigene Grafik (`tools/art/vehicles.py`) im Penzilla-Stil.

## Effekte (Bewertung, nicht im veröffentlichten Spiel)

- Cooked FX – Cozy Chunky (The Cooked Works) wird geprüft; falls verwendet: „Effects: Cooked FX by The Cooked Works“ (freiwillig). Siehe [COOKED_FX_EVALUATION.md](docs/living_assets/COOKED_FX_EVALUATION.md).
