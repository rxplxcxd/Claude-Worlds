# SETTLEMENT_IDENTITY – Gestalt und Dekoration der Siedlungen

**Status: umgesetzt (technisch 0.14.0).**

Siedlungen sollen sich unterscheiden, und zwar durch ihren Zustand (Wohlstand, Größe, Klima), nicht durch Zufall. Grundlage sind ausschließlich lizenzierte **Penzilla**-Grafiken.

## 1. Baustil (`PropertyCore.style_variant`)
- **Wohnhäuser:** 20 Penzilla-Haustypen × 3 Farben.
  - Wohlhabendere Orte (Wohlstand ≥ 0,55) wählen aus den größeren, aufwendigeren Typen 8–20, ärmere aus 1–12.
  - Warme Regionen (Breite < 35°) bevorzugen helle Farben: weiß, gelb, rosa.
- **Wohnblöcke:** Die Stockwerksstufe (1–3) steigt mit Wohlstand und Größe (über 90 Einwohner).
- **Varianten allgemein:** Sie werden deterministisch aus Siedlung, Bauart und laufender Nummer gewählt. Nachbarn wiederholen sich deshalb selten, und der Stand ist auf allen Geräten gleich (wichtig für den Server).

## 2. Dekoration (`scripts/construction/decor_planner.gd`)
Wenn ein Gebäude fertig wird, belegt der DecorPlanner freie Grasfelder um das Gebäude, die sichtbare Vorderseite zuerst. Die Entscheidung fällt einmal und wird mit dem Gebäude gespeichert.

| Gebäude | Dekoration |
|---|---|
| Häuser, Spielerhaus | Garten: Büsche, Pflanzkübel, Zaun nach Wohlstand (Lattenzaun ≥ 0,62, Hecke ≥ 0,38, sonst einfacher Zaun). Der Zaun läuft parallel zur Hausseite. |
| Wohnblöcke | Garten und große Mülltonne |
| Café, Restaurant, Kneipe | Terrasse: Tischgruppen mit Sonnenschirm |
| Läden, Stände, Post, Kino | Pflanzkübel, Papierkorb |
| Park | Bänke und Papierkorb. Die Bänke sind **Freizeitorte der Bewohner** (`park_building_types` im NavGrid). |
| Schule | Schaukel, Pflanzkübel |
| Bibliothek, Museum, Theater, Rathaus | Skulptur, sobald der Ort ≥ 45 Einwohner hat und Wohlstand ≥ 0,35 |
| Polizei, Krankenhaus, Werkstatt | Mülltonnen, Pflanzkübel |

**Gründungsgebäude:** Die Gebäude der Vorlage (Spielerhaus, Rathaus, Praxis, Handelsposten) bekommen ihre Dekoration einmalig, wenn Phase 7 in einen bestehenden Spielstand kommt (`template_decor`).

**Platzregeln:**
- Dekoration blockiert keine Tür und keinen Weg.
- Sie hat Kollisionsradien wie andere Requisiten (`Prop.SOLID_RADIUS`).

## 3. Klima
Die Streuvegetation folgt der Breite der Siedlung (`DecorPlanner.climate_tree`):

| Breite | Vegetation |
|---|---|
| unter 26° | Palmen |
| über 46° | einzelne Kiefern |
| über 56° | überwiegend Kiefern |
| dazwischen | Laubbäume |

## 4. Verwendete Penzilla-Grafiken
- **142 Gebäude-Sprites** im Baukatalog: 139 Varianten und 3 Baustellen.
- **61 Dekorations-Sprites:**
  - Hecken, Lattenzäune, Zäune,
  - Tischgruppen, Sonnenschirme, Skulpturen, Schaukeln, große Mülltonnen, Pflanzkübel, Büsche,
  - Palmen, Kiefern, Container, Bretter, Erdhaufen.
- Weitere Baum-Varianten: `tree_x1..6`.

Alle Dateien kommen wie bisher nur im Build über `tools/assets/penzilla_selection.json` hinzu und liegen nicht im Repository (Lizenz, ASSET_INVENTORY.md).

**Eigene Grafik:** Das Gerüst der Rohbau-Stufe wird im Spiel gezeichnet (`SiteNode._draw`).

## 5. Grenzen
- Viertel mit eigenen Regeln (Lärm, Dichte, Klangzonen) sind noch nicht umgesetzt (Masterplan §5). Heute gibt es zwei Zonen: Gewerbe am Markt und Wohnen außen.
- Regionale Architektur innerhalb der Siedlung beschränkt sich auf Farbe und Haustyp. Andere Bauformen je Klima (Lehm, Holz) würden neue Penzilla-Pakete oder eigene Assets brauchen.
