# WORLDS – Immersion & Living World Masterplan

**Status:** Planungsdokument (30.11.2026), ergänzend zum Master-Prompt. Ändert weder die Phasenreihenfolge noch die Freigaberegeln ([ROADMAP.md](ROADMAP.md)).
**Zweck:** Die Vision einer lebendigen, glaubwürdigen, persistenten Welt so konkret beschreiben, dass spätere Arbeitsaufträge direkt darauf aufbauen können.
**Leitsatz:** Kein Feature steht für sich. Jedes System liest aus der gemeinsamen Weltzeit, der Geografie und dem Ereignisstrom und schreibt seine Wirkung wieder dorthin zurück.

Legende Status: ✅ vorhanden · 🟡 Grundlage vorhanden · ⬜ nicht begonnen.

---

## 0. Ausgangslage (was die Welt heute schon kann)
| Grundlage | Stand | Datei/Doku |
|---|---|---|
| Persistente Weltzeit, Zeitzonen, Sonnenmodell | ✅ | `GameClock`, `docs/LIVING_WORLD.md` |
| Planet Aurel: Kontinente, 157 Regionen mit Klima, Gelände, Wasser, Rohstoffen | ✅ | `docs/GEOGRAPHY_SYSTEM.md` |
| Weltautorität mit Befehlen, Snapshots, Hash; Stufen S0–S3 | ✅ (lokal) | `docs/SIMULATION_ARCHITECTURE.md` |
| NPC: Persönlichkeit, Bedürfnisse, Tagesabläufe, Berufe, Gesundheit, Utility AI | ✅ | `docs/LIVING_WORLD.md`, `docs/NPC_SYSTEM.md` |
| Siedlungsgründung, Versorgung, Demografie, Verwaltung | ✅ | `docs/SETTLEMENT_SYSTEM.md` |
| Sozialleben: Beziehungen, Familien, Vereine, Erinnerungen, Ziele, Dialoge | ✅ | `docs/SOCIAL_SYSTEM.md`, `docs/DIALOG_SYSTEM.md` |
| Living Assets: Zustände (Abnutzung, Schaden, Brand, Bewuchs, Schnee) | 🟡 (Grafik + Laufzeitstruktur, noch nicht an Wetter/Zeit gekoppelt) | `docs/living_assets/` |
| Innenräume: Generator v2 nach Grundriss, Concordium handgemacht | ✅ | `docs/INTERIOR_STANDARD.md` |
| Concordium, Ratssaal mit 1182 Plätzen | ✅ (Begehbarkeit, Sitze); Politik ⬜ | `docs/WORLD_COUNCIL*.md` |
| Audio | ⬜ (keine Ausgabe) | – |
| Wetter, Jahreszeiten, Ökosysteme | ⬜ (Klimadaten der Regionen vorhanden) | – |
| Verkehr | 🟡 Straßen, Bushaltestelle, Fahrzeug-Sprites (Penzilla, theodd1in) | – |

---

## TEIL A – Die 16 Bereiche

Jeder Bereich hat dieselbe Gliederung:
- Ziel,
- Bausteine,
- Daten und Ereignisse,
- Kopplungen,
- Plattform,
- Assets,
- Einordnung.

### 1. Dynamic World Audio Engine
**Ziel:** Man soll die Welt hören, bevor man sie sieht. Geräusche entstehen aus dem Zustand der Welt, nicht aus festen Schleifen.

**Bausteine**
1. **Klangquellen aus dem Weltzustand** (`AudioSourceRegistry`): Quellen werden nicht von Hand platziert, sondern aus Daten abgeleitet:
   - Gewässer, Brunnen, Bäume, Gebäude (Typ, Betrieb offen/geschlossen), NPC (Tätigkeit, Gespräch), Fahrzeuge und Wetter.
   - Jede Quelle hat: Kategorie, Position, Lautheit, Reichweite, Zeitprofil und Zustandsbedingung.
2. **Akustische Zonen** (`AcousticZone`): z. B. Natur offen, Wald, Siedlung, Marktplatz, Industrie, Hafen, Innenraum klein/groß/Halle, Rotunde.
   - Jede Zone hat: Hall-Preset, Dämpfung, Grundteppich (Ambience-Bett) und Übergangszeit.
   - Übergänge werden über 0,5–2 s überblendet.
3. **Ambience-Betten:** bis zu 3 Schichten gleichzeitig: Region × Tageszeit × Wetter, z. B. „gemäßigte Küste / Morgen / leichter Regen“. Dazu kommen zufällige Einzelereignisse wie Vogelruf, Hundebellen oder Türenschlagen, mit Mindestabstand, damit nichts mechanisch wirkt.
4. **Positionsaudio:**
   - In Godot wird `AudioStreamPlayer2D` verwendet, mit Dämpfungskurve und `max_distance`.
   - **Hartes Limit:** z. B. 12 gleichzeitige 2D-Stimmen, mobil 8. Leise und weit entfernte Quellen werden zu Zonen-Betten zusammengefasst („Stadtgemurmel“ statt 40 Einzelstimmen).
5. **Verdeckung:**
   - Hindernisse dämpfen über einen günstigen Strahltest im Navigationsraster: Wand −6 dB + Tiefpass, geschlossene Tür −10 dB, offene Tür 0 dB.
   - Innen und außen sind getrennte Busse. Beim Betreten eines Gebäudes wird der Außen-Bus gedämpft und tiefpassgefiltert.
6. **Busse:**
   - `Master → Music | Ambience | World(SFX) | Voices | UI`.
   - Effekte (Hall, Tiefpass) liegen auf den Bussen, nie pro Quelle (Leistung).
7. **Schritte:** Untergrund aus der Kachel unter der Figur (Gras, Erde, Stein, Holz, Asphalt, Schnee, Pfütze), 4–6 Varianten je Untergrund, Tonhöhe ±5 %.
8. **Stimmen von NPC:**
   - Ohne Sprachsynthese und ohne KI: Laute in Kunstsprache („Gibberish“), passend zu Alter und Stimmlage, nur im Nahbereich.
   - Lautstärke und Stimmung folgen dem Dialog-Kontext (fröhlich, müde, ärgerlich).

**Adaptive Musik**
- **Schichten statt Tracks:** je Stimmung ein Satz aus 3–5 Stems (Basis, Harmonie, Melodie, Rhythmus, Akzent), synchron in Takten. Ein-/Ausblenden folgt der „Intensität“.
- **Stimmungen:** Natur, Siedlung ruhig, Stadt lebendig, öffentlicher Platz, Fest, politisches Ereignis (Concordium, Abstimmung), Gedenken, historischer Moment (Gründung, Friedensschluss), Nacht.
- **Regeln gegen Dauerbeschallung:**
  - Musik ist **ereignis- und ortsgebunden**. Danach folgen Stille-Phasen von 2–6 min, in denen nur die Welt klingt.
  - Innenräume spielen standardmäßig keine Musik, Ausnahmen sind Feste und Konzerte.
  - Der Spieler kann jede Ebene getrennt regeln.
- **Steuerung:** `MusicDirector` liest Ereignisse (`FestivalStarted`, `CouncilSessionOpened`, `SettlementFounded`) und Ort/Zeit und wählt Stimmung und Intensität.
- **Technik:** `AudioStreamSynchronized` (Godot 4.3+) für Stems, Ogg Vorbis 96–128 kbit/s.

**Daten/Ereignisse:**
- Liest: `WeatherChanged`, `TimeOfDayChanged`, `ZoneEntered`, `BuildingOpened/Closed`, `VehicleMoved`, `FestivalStarted`.
- Daten in `data/audio/sources.json`, `zones.json`, `music.json`.

**Plattform:**
- iOS Safari startet Audio erst nach einer Berührung. Der erste Tipp im Spiel entsperrt den `AudioContext`, mit sichtbarem Hinweis.
- Streams werden lazy geladen; für Ambience wird gestreamt, nicht dekomprimiert gehalten.
- Budget: ≤ 6 MB Audio im ersten Download, der Rest wird nachgeladen.

**Assets:**
- Freesound (nur **CC0** oder **CC BY** mit Nennung, **kein NC**), Sonniss GDC-Bundles (lizenzfrei, auch kommerziell), OpenGameArt (CC0/CC BY), Pixabay (Pixabay-Lizenz, Weitergabe der Rohdateien als Sammlung nicht erlaubt → nur eingebaut).
- Jede Datei kommt in `data/audio/credits.json` mit: Quelle-URL, Autor, Lizenz, Format, Länge, Größe, Bearbeitung und Prüfdatum.
- Kein Kauf ohne Zustimmung.

**Einordnung:** eigenständiger Querschnittsbereich „Audio“.
- Grundlage (Busse, Zonen, Schritte, Ambience) kann **jederzeit** zwischen Phasen eingeschoben werden, weil sie keine Spielregeln ändert. Freigabe als eigener Auftrag.
- Musik und Ereignisse folgen den Phasen der Ereignisse (Feste 5-Erweiterung/6, Politik 9/10).

### 2. Dynamisches Wetter- und Klimasystem
**Ziel:** Wetter entsteht aus Geografie und Jahreszeit, ist für alle Spieler einer Region gleich und hat sichtbare und spielerische Folgen.

**Modell (deterministisch, serverfähig)**
- **Klimanormale je Region** (vorhanden: Klimazone, Breite, Höhe, Küstennähe): Monatsmittel und Streuung für Temperatur, Niederschlag, Wind, Bewölkung und Luftfeuchte.
- **Wetterzustand je Region und Stunde:** Temperatur, Luftfeuchte, Niederschlag (Art und Menge), Windgeschwindigkeit und -richtung, Bewölkung, Sichtweite, Luftdruck, Bodenfeuchte und Schneehöhe.
- **Erzeugung:**
  - Wetterlagen (Hoch/Tief/Front) als großräumige Felder, die über den Planeten ziehen, berechnet aus Seed + Weltzeit (Rauschen in Zeit und Raum).
  - Lokale Werte = Klimanormale + Wetterlage + Geländeeinfluss (Luv/Lee, Küste, Höhe).
  - So ist jede Stunde **ohne Nachsimulieren** berechenbar (analytisches Fortschreiben, wie S3).
- **Zustandsspeicher, die Zeit brauchen:** Bodenfeuchte, Schneedecke, Pegel und Dürreindex.
  - Sie werden täglich je Region fortgeschrieben (S2/S3-Tagesschritt) und als Schnappschuss gespeichert.
- **Ereignisse aus Schwellen:**
  - Gewitter: feucht + warm + labil.
  - Hagel: Gewitter + kalte Höhe.
  - Eisregen: Regen bei Boden < 0 °C.
  - Nebel: feucht + windstill + Abkühlung.
  - Sturm/Orkan: Druckgradient.
  - Hitzewelle/Dürre: Temperatur bzw. Bodenfeuchte über mehrere Tage.
  - Überschwemmung: Pegel aus Niederschlag + Schmelze.
  - Sandsturm: Wüste + Wind.

**Darstellung (WebGL2-tauglich)**
- **Niederschlag:**
  - `GPUParticles2D` ist in der Compatibility-Darstellung eingeschränkt → `CPUParticles2D` mit Obergrenzen (z. B. 300/150/60 Teilchen je Qualitätsstufe) oder ein **Bildschirm-Shader** mit gekachelten Regen-/Schneestreifen (sehr günstig).
- **Nässe:** Shader-Parameter `wetness` auf Boden- und Dachmaterial: dunkler, glänzender Rand, Pfützen-Maske aus vorberechneten Mulden der Kacheln.
- **Schnee:** Living-Assets-Schneeüberlagerungen (vorhanden) je Gebäude und Kachel nach Schneehöhe; Fußspuren als kurzlebige Decals.
- **Wind:** Vegetation über einen Vertex-Sway-Shader (Stärke aus Wind), Rauch und Fahnen in Windrichtung.
- **Wasser:** Wellenstärke, Farbe und Schaum nach Wind.
- **Sicht:** Nebel als Tiefen-Farbverlauf (Y-Position), Bildschirm-Tönung bei Gewitter, Blitz als kurzer Helligkeitsimpuls + Donner mit Verzögerung nach Entfernung.

**Kopplungen:**
- Audio (Regen, Wind, Donner, gedämpfte Vögel),
- Beleuchtung (Bewölkung dämpft Sonne),
- Verkehr (langsamer, Ausfälle),
- Landwirtschaft (Ertrag aus Bodenfeuchte, Temperatur, Frost),
- NPC (Schirme, drinnen bleiben, Stimmung, Gesprächsthema „Wetter“),
- Gesundheit (Hitze, Kälte),
- Katastrophen (Flut, Sturmschäden → Living Assets),
- Energie (Wind/Sonne).

**Daten/Ereignisse:**
- Ereignisse: `WeatherChanged{region, state}`, `WeatherWarning{kind, level}`, `ExtremeWeatherStarted/Ended`.
- Daten: `data/climate/*.json`.

**Einordnung:**
- Eigenständiger Bereich „Umwelt“ (Wetter + Jahreszeiten + Ökosysteme).
- Grundlage (Modell + Darstellung + NPC-Reaktion) ist ein **eigenes Paket**. Für die Wirtschaft (Landwirtschaft, Phase 6) ist es Voraussetzung für realistische Erträge. Bis dahin arbeitet Phase 6 mit Klimamitteln.

### 3. Jahreszeiten
- **Kalender:** Jahreslänge aus der Weltzeit, wie heute `days_per_year`. Die Jahreszeit hängt von **Breite und Halbkugel** ab: Auf der Südhalbkugel ist sie gespiegelt, in den Tropen gibt es Regen- und Trockenzeit statt vier Jahreszeiten.
- **Tageslänge:** aus dem Sonnenmodell (vorhanden) – Sonnenauf- und -untergang je Breite und Datum.
- **Vegetation:** Phänologie-Index je Region (Austrieb, Blüte, Vollgrün, Färbung, Laubfall, Ruhe) aus Temperatursumme statt fester Daten. So kommt der Frühling im Norden später.
  - Grafik: Paletten-Varianten der Pflanzen-Sprites (Shader-Farbtabelle statt neuer Sprites; spart Speicher), Blüten- und Laub-Overlays, Laubhaufen.
- **Tiere:** Aktivität je Art und Jahreszeit (Zugvögel, Winterruhe, Brutzeit) – siehe §4.
- **Landwirtschaft:** Aussaat, Wachstum und Ernte nach Jahreszeit und Wetter (Phase 6/7).
- **Veranstaltungen:** saisonale Feste aus der regionalen Kultur (§9, §14).
- **Ereignisse:** `SeasonChanged{region, season}`, `PhenologyStage{region, stage}`.
- **Einordnung:** mit Wetter im Bereich „Umwelt“.

### 4. Flora, Fauna und Ökosysteme
- **Ökozonen je Region:** aus Klima, Boden und Wasser (vorhanden) mit Werten für Biodiversität, Bodenqualität, Wasserqualität, Waldanteil und Belastung.
- **Pflanzen:**
  - Einzelpflanzen nur im Nahbereich.
  - Bestände als Zellen-Felder: Dichte, Alter, Art.
  - Wachstum, Alterung, Ausbreitung (Samen auf Nachbarzellen) und Rückgang (Dürre, Rodung, Brand) im Tagesschritt.
  - Gefällte Bäume wachsen nach.
- **Tiere** als drei Ebenen:
  1. **Ambient** (rein darstellend, nur S0): Vögel, Schmetterlinge, Fische, Insekten, Frösche. Kleine Schwärme mit Boids-Regeln; erscheinen nach Ökozone, Tageszeit, Wetter und Jahreszeit. Kosten fast nichts.
  2. **Wildtiere** (Populationen je Region, S2): Bestand, Wachstum, Nahrung, Lebensraum. Einzeltiere nur in der Nähe des Spielers, aus der Population abgeleitet.
  3. **Nutz- und Haustiere** (gehören jemandem, persistent): Hund, Katze, Huhn, Kuh, Schaf. Mit Bedürfnissen und Produkten (Eier, Milch, Wolle → Wirtschaft).
- **Wirkungen:**
  - Bodenqualität → Ernte,
  - Wasserqualität → Gesundheit/Fischerei,
  - Biodiversität → Bestäubung → Erträge,
  - Belastung durch Industrie → Gesundheit, politische Themen (Naturschutzgebiete, Phase 9).
- **Ereignisse:** `PopulationChanged`, `HabitatLost`, `PollutionThresholdReached`.
- **Einordnung:**
  - Ambient-Tiere: kleines, frühes Paket (reine Immersion).
  - Populationen und Nutztiere: mit Landwirtschaft (Phase 6/7).
  - Naturschutz: Phase 9.

### 5. Lebendige NPC-Gesellschaft (Erweiterung)
**Vorhanden:**
- Identität, Persönlichkeit, Tagesabläufe, Beruf, Gesundheit,
- Beziehungen, Familien, Vereine, Erinnerungen, Ziele,
- Dialoge mit Kontext.

**Ausbau**
- **Biografie:** Lebenslauf aus Ereignissen (Geburt, Umzug, Arbeit, Partnerschaft, Kinder, Krankheit, Erfolge), als Kurzfassung in der Personenansicht.
- **Familiengeschichte über Generationen:** Stammbaum aus Familienkanten; Erbe von Besitz und Ruf (Phase 6/7).
- **Wissen statt Allwissen (Kern):**
  - Jede Person hat ein **Wissensinventar** aus Fakten mit Quelle, Zeitpunkt und Vertrauen, z. B. „Bäckerei schließt“, „Wahl am Sonntag“, „Familie X zieht weg“.
  - Fakten verbreiten sich über Kanäle mit eigener Geschwindigkeit und Verzerrung:
    - Gespräche (Beziehungsgraph),
    - Arbeitsplatz,
    - Verein,
    - Reisen,
    - Medien (Aushang, Zeitung, später Radio).
  - **Gerüchte** sind Fakten mit niedrigem Vertrauen; sie können sich als falsch herausstellen.
  - Umsetzung als begrenzte Ausbreitung im Tagesschritt: Je Person höchstens N Fakten, die ältesten und unwichtigsten fallen heraus.
- **NPC↔NPC-Gespräche sichtbar:**
  - Im Nahbereich stehen zwei Personen zusammen. Sprechblasen-Symbole zeigen das Thema (Wetter, Arbeit, Gerücht).
  - Aus der Nähe ist ein Satz aus der Dialog-Engine lesbar, mit demselben Regelwerk wie Spielergespräche.
- **Reaktionen auf Wetter und Ereignisse:**
  - Schirm, Unterstellen, Feste besuchen, Trauer.
  - Utility-AI-Faktoren aus Wetter und Ereignissen.
- **Gesellschaftliche Entwicklungen:** Kennzahlen je Siedlung (Zufriedenheit, Zusammenhalt, Vertrauen in Institutionen) aus aggregierten Stimmungen und Beziehungen → Politik (Phase 9).
- **Regel:** ausschließlich regelbasiert. Keine generative KI pro NPC, keine dauerhafte externe KI-Abhängigkeit.
- **Einordnung:**
  - Wissen/Gerüchte als 5-Erweiterung, Voraussetzung für Nachrichten (§10) und Politik (9).
  - Biografie: jederzeit.
  - Erbe: Phase 6/7.

### 6. Individuelle Stadtidentität und Stadtviertel
- **Identitätsvektor je Siedlung:** Lage (Küste, Fluss, Gebirge), Klima, Gründungsgeschichte, vorherrschende Berufe, Wohlstand, Bevölkerungsstruktur, Traditionen und politische Richtung.
  - Der Vektor bestimmt: Architekturstil (Dachformen, Materialien, Farbpaletten – Living-Assets-Materialkarte vorhanden), Feste, Namen von Straßen und Plätzen, Musikstimmung und Ambience.
- **Viertel:** zusammenhängende Flächen mit Nutzungsart:
  - Wohnen, Geschäft, Altstadt, Industrie, Hafen, Verwaltung, Park.
  - Je Viertel: Regeln für Bauart, Lärm, Verkehr, NPC-Dichte und Klangzone.
  - Viertel entstehen aus Bauzonen (Phase 7) und wachsen.
- **Sichtbare Entwicklung:**
  - Gebäude altern (Living Assets).
  - Wohlstand zeigt sich an Fassaden, Gärten und Straßenmöblierung.
  - Historische Gebäude bekommen Plaketten (Chronik, §10).
- **Einordnung:**
  - Identitätsvektor: Phase 7/8.
  - Viertel: Phase 7 (Urbanisierung).
  - Stilvarianten der Assets: über die Asset-Pipeline (Anhang A).

### 7. Verkehr und Infrastruktur
**Ziel:** Fahrzeuge existieren wirklich, sind sichtbar, nutzbar und haben wirtschaftliche Wirkung.

**Bausteine**
- **Straßengraph:** aus den Straßenkacheln (vorhanden), mit Spuren, Kreuzungen, Haltestellen, Parkplätzen, Rad- und Fußwegen.
- **Fahrzeugtypen:**
  - Auto, Lieferwagen, Lkw, Bus, Taxi, Polizei, Krankenwagen, Feuerwehr, Müllabfuhr (Penzilla City Builder, 2 Ansichten × gespiegelt = 4 Richtungen, Rad- und Lichtanimationen),
  - weitere Typen aus den theodd1in-Voxel-Paketen (CC BY-SA 4.0), im Penzilla-Stil gerendert,
  - Fahrrad (eigenes Asset, Anhang A),
  - später Zug, Schiff, Flugzeug (Penzilla: Fähre, Containerschiff, Fischerboot, Ruderboot, Flugzeug vorhanden).
- **Spieler fährt:**
  - Einsteigen an einem eigenen oder freigegebenen Fahrzeug.
  - Steuerung wie die Figur (Joystick/Tasten), aber auf Fahrbahnen; Kollision mit Gebäuden und Fahrzeugen.
  - Kamera folgt mit leichtem Vorlauf, Aussteigen an der Seite.
  - Fahrrad auch auf Radwegen.
- **NPC-Verkehr:**
  - **S0:** einzelne Fahrzeuge folgen dem Graphen (Pfad, Abstand, Vorfahrt).
  - **S1:** Fahrten als Daten (Abfahrt, Ankunft) – das Fahrzeug erscheint nur, wenn es durch den sichtbaren Bereich fährt.
  - **S2/S3:** Verkehrsströme als Raten zwischen Siedlungen (Güter, Pendler).
- **Öffentlicher Verkehr:**
  - Buslinien mit Fahrplan; Haltestellen sind vorhanden.
  - NPC nutzen den Bus im Tagesablauf (Reisezeit).
  - Später: Regionalbahn, Fernbahn, Häfen, Flughäfen (Phase 8).
- **Wirkung:**
  - Erreichbarkeit → Wohnortwahl, Arbeitsmarkt, Preise (Transportkosten), Lärm.
  - Unfälle selten und ohne Strafen-Spirale (§12).
- **Leistung:**
  - Höchstens z. B. 12 sichtbare Fahrzeuge mobil, keine Physik-Engine, Bewegung kinematisch auf Pfaden.
  - Sprites in Atlanten (eine Textur je Fahrzeugfamilie).
- **Ereignisse:** `VehicleDeparted`, `VehicleArrived`, `TrafficJam`, `RouteClosed`.
- **Einordnung:**
  - Fahrzeuge in der Siedlung (sichtbarer Verkehr, selbst fahren): auf Wunsch des Projektinhabers seit 30.11.2026 in Arbeit (siehe ROADMAP „Offene Funktionen“).
  - Kauf/Besitz von Fahrzeugen: mit Phase 6.
  - Straßenbau: Phase 7.
  - Überregionaler Verkehr: Phase 8.

### 8. Wirtschaft und Versorgung
**Grundsatz:** jede Preis- oder Mengenänderung hat eine nachvollziehbare Ursache im Protokoll („Brotpreis +12 %: Mehl knapp, weil Mühle zwei Tage zu“).

**Bausteine (Phase 6 und folgende)**
- **Güter:** Kategorien, Haltbarkeit, Gewicht/Volumen.
- **Ketten:** Rohstoff (Region, vorhanden) → Verarbeitung → Lager → Transport → Handel → Verbrauch.
- **Unternehmen:** Personal, Rezepte, Lager, Kasse, Preise, Kapazität, Entwicklung (wachsen, Filiale, Krise, Schließung).
- **Arbeitsmarkt:** Stellen (vorhanden), Löhne aus Qualifikation und Knappheit, Ausbildung (Schule, §15).
- **Versorgung:** Energie, Wasser, Nahrung und Baumaterial als Netze bzw. Bestände. Ausfälle sind Krisen (§12).
- **Krisen mit Ursachen:** Missernte (Wetter), Lieferausfall (Verkehr), Nachfrageeinbruch (Abwanderung), Preisblase (Spekulation – nur mit Grenzen).
- **Serverautorität:** doppelte Buchführung, unveränderliches Transaktionsprotokoll, Clients senden nur Absichten (ECONOMY_SYSTEM §6).
- **Einordnung:**
  - Kern: **Phase 6**.
  - Grundstücke/Immobilien: Phase 7.
  - Handel zwischen Siedlungen: Phase 8.
  - Steuern: Phase 9.

### 9. Kultur, Politik und Diplomatie
- **Kultur:** regionale Traditionen und Feiertage aus dem Identitätsvektor (§6), Kunst und Architektur (Stilfamilien), kulturelle Veranstaltungen (§14).
- **Medien:** regionale Aushänge/Zeitung, internationale Nachrichten (§10).
- **Diplomatie:** Beziehungen zwischen Siedlungen und Staaten (Werte für Vertrauen, Handel, Spannungen), Handelsverträge, Bündnisse, internationale Organisationen, Friedensverhandlungen, politische Chroniken.
- **Concilium Mundi und Concordium** bleiben der politische Kern:
  - jährliche Weltversammlung (24. Juni), Delegierte, Resolutionen, Sitzverteilung durch Institutionen.
  - Die Plätze mit Reservierung und Vertretung sind vorhanden.
- **Einordnung:**
  - Kultur/Feiertage: 5-Erweiterung bzw. 9.
  - Politik: 9.
  - Weltgremien: 10.
  - Konflikte und Friedensschlüsse: 11.

### 10. Weltchronik und Informationsverbreitung
- **Chronik** (`WorldChronicle`): dauerhaftes, unveränderliches Protokoll wichtiger Ereignisse.
  - Inhalte: Gründungen, Staatsgründungen, Wahlen, Gesetze, Resolutionen, Konflikte, Friedensschlüsse, Katastrophen, Bauwerke und Persönlichkeiten.
  - Jeder Eintrag hat: Zeit, Ort, Beteiligte, Ursachen (Verweise auf frühere Einträge) und Wichtigkeit.
  - Herkunft: Die Siedlungsprotokolle (vorhanden) liefern die lokale Ebene. Die Chronik übernimmt nur Ereignisse über einer Wichtigkeitsschwelle.
- **Nachrichten:**
  - Aus der Chronik und dem Ereignisstrom entstehen Meldungen über Textbausteine (wie die Dialog-Engine).
  - Regional: sofort. International: mit Verzögerung und nach Wichtigkeit.
  - NPC kennen nur, was sie gehört oder gelesen haben (§5).
- **Spielerereignisse:** nachvollziehbar dokumentiert, z. B. „Gründung von Lichtfeld durch …“ (pseudonymisiert nach Kontolöschung, Phase-4-Regel).
- **Einordnung:**
  - Chronik-Grundlage: früh vorzubereiten (Ereignisformat, siehe Teil B), weil jede spätere Phase Einträge liefert.
  - Nachrichten-UI: mit Phase 8/9.

### 11. Dynamische Beleuchtung und Atmosphäre
**Vorhanden:** Sonnenmodell (Sonnenstand je Breite und Datum), Tageslicht-Tönung, Laternen mit Licht.

**Ausbau**
- **Tageslicht-Rampe:** Farbtabellen für Morgendämmerung, Sonnenaufgang (warm), Tag, goldene Stunde, Sonnenuntergang, blaue Stunde und Nacht. Bewölkung entsättigt und dunkelt ab (Wetter).
- **Nachtlichter:**
  - Straßenlaternen und Fensterlicht aus dem Betriebszustand: Wohnung bewohnt und wach → Fenster hell; Laden offen → Schaufenster.
  - Fahrzeuglichter (Penzilla-Lichtanimationen), Feuerstellen mit Flackern.
- **Technik (WebGL2/Compatibility):**
  - Keine echten dynamischen Schatten.
  - Licht als additive `PointLight2D` mit Obergrenze (mobil ≤ 8) **oder** günstiger: vorberechnete Lichtsprites + eine Lichtmaske (eine `SubViewport`-Textur in halber Auflösung), multipliziert über die Szene.
  - Schatten sind gebacken (Sprites) und werden je Sonnenstand nur in Richtung und Länge per Shader verzerrt.
- **Innenräume:** Lampen, Kerzen und Fensterlicht von außen (Tageszeit).
- **Einordnung:**
  - Lichtmaske und Fensterlicht: früh möglich (reine Darstellung, kein Regelwechsel), sinnvoll zusammen mit Wetter.
  - Fahrzeuglicht: mit Verkehr.

### 12. Katastrophen und Krisenmanagement
- **Arten:** Brand, Überschwemmung, Sturm, Dürre, Versorgungsausfall, technischer Unfall, Gesundheitskrise.
- **Entstehung:** nur aus Ursachen, z. B.:
  - Dürre + Hitze + Wind → Brandrisiko,
  - Starkregen + Pegel → Flut,
  - veraltete Anlage → Unfall,
  - schlechte Wasserqualität → Krankheit.
  - Keine willkürlichen Strafen.
- **Ablauf:** Warnung → Ereignis → Ausbreitung (Zellen, Gebäude-Zustände der Living Assets: brennend, verbrannt, beschädigt) → Einsatz → Wiederaufbau.
- **Dienste:** Feuerwehr, Rettungsdienst, Arzt/Klinik (Gebäude vorhanden; Notfallstation), Katastrophenschutz. NPC-Einsatzkräfte fahren mit Fahrzeugen (§7). Spieler können helfen.
- **Fairness:**
  - Abwesende Spieler werden nicht ruiniert: Versicherung und öffentliche Hilfe.
  - Schäden sind begrenzt und wieder aufbaubar.
  - Es gibt Vorwarnzeiten.
- **Einordnung:**
  - Brand/Gesundheit mit Dienstleistungen: Phase 6/7.
  - Naturkatastrophen: nach Wetter.
  - Politik der Vorsorge: Phase 9.

### 13. Bau- und Architektursystem
**Vorhanden:** Grundriss-Daten, Innenraumgenerator v2 (L/U/T, Flügel, Stockwerke, Höfe), Materialkarte.

**Ausbau**
- **Spielerbau:** Grundriss zeichnen (Raster), Fassade, Dach, Material, Stockwerke, Innenhof, Fenster und Türen, Außenanlagen.
- **Gebäudebeschreibung als Daten:** daraus entstehen Außenansicht (Asset-Pipeline, Baukasten-Teile im Penzilla-Stil) und Innenraum (Generator).
- **Geometrieänderung:** Der Innenraum wird neu erzeugt. Möbel bleiben erhalten, wenn ein Raum gleicher Art an ähnlicher Stelle wieder Platz bietet; sonst kommen sie ins Lager.
- **Bauphasen:** Baustelle → Rohbau → Dach → Ausbau → fertig. Sichtbar über Living-Assets-Zustände `structure`. Dauer aus Material, Arbeitskraft und Wetter.
- **Einordnung:** **Phase 7**.

### 14. Veranstaltungen und gemeinschaftliche Aktivitäten
- **Allgemeines Ereignismodell:** `Event{type, ort, beginn, ende, veranstalter, teilnahme, voraussetzungen, wirkung}`.
  - Typen: Stadtfest, Markt, Konzert, Sport, Ausstellung, Versammlung, Gedenken, Eröffnung, internationale Veranstaltung.
- **NPC-Teilnahme:** über Utility AI (Interessen, Vereine, Freunde, Wetter) und Wissen (sie müssen davon erfahren haben, §5).
- **Spieler organisieren:** Ort buchen, Genehmigung (Phase 9), Stände und Deko (Phase 6/7), Einladungen (Sozialsystem).
- **Wirkung:** Stimmung, Beziehungen (neue Bekanntschaften), Umsatz, Chronik-Eintrag bei großen Festen, Musikstimmung „Fest“.
- **Einordnung:**
  - Ereignismodell + NPC-Teilnahme: 5-Erweiterung (Vereinstreffen sind die Vorstufe).
  - Märkte: 6.
  - Genehmigungen: 9.
  - Internationale Veranstaltungen: 10.

### 15. Persönliche Entwicklung und soziale Identität
- **Fähigkeiten:** handwerklich, sozial, Verwaltung, Handel, Kunst. Sie wachsen durch Tätigkeit, ohne Grind-Zwang (abnehmender Ertrag je Tag, wie bei Gesprächen).
- **Qualifikationen:** Abschlüsse von Schulen und Kursen → Zugang zu Berufen.
- **Besitz:** Wohnung, Möbel, Fahrzeuge, Unternehmen, Anteile.
- **Ruf:** getrennt nach Bereichen (beruflich, sozial, politisch), aus Taten und Gerede (§5).
- **Lebensziele** wie bei NPC (System vorhanden), Erfolge, persönliche Chronik.
- **Gleichwertige Spielweisen:** Nachbar:in, Handwerker:in, Künstler:in, Händler:in, Politiker:in, Gründer:in.
  - Jede Rolle hat eigene Ziele und Anerkennung.
  - Niemand muss gründen oder regieren.
  - Keine täglichen Login-Pflichten.
- **Einordnung:** Fähigkeiten/Qualifikation: 6; Besitz: 6/7; Ruf/Einfluss: 9.

### 16. Benutzeroberfläche und Informationsarchitektur
**Eine Navigation, neun Bereiche:**
- Weltatlas (Globus, vorhanden),
- Sozialübersicht,
- Siedlungsverwaltung (vorhanden: Admin-Karte),
- Wirtschaft,
- Politik,
- Weltkalender (Feste, Sitzungen, Fristen, Versprechen),
- Nachrichten,
- Weltchronik,
- Profil.

**Regeln:**
- Mobil zuerst: Daumen-Zone unten, höchstens 2 Ebenen tief.
- Jede Ansicht braucht weniger als 100 ms zum Öffnen; Listen werden virtualisiert.
- Die gleiche Karte (Interactable-Panel, vorhanden) für Personen, Gebäude und Fahrzeuge.

**Technik:**
- Daten kommen aus Snapshots der Weltautorität, nicht aus der Simulation direkt.
- So funktioniert alles später auch serverseitig.

---

## TEIL B – Technische Grundprinzipien

### B1. Zentrale Weltzeit
- Eine Weltzeit (`GameClock`, UTC-Sekunden) für alles. Lokale Zeit = Weltzeit + Zeitzone der Siedlung (vorhanden).
- Kein System führt eine eigene Uhr. Alle Raten werden aus Zeitdifferenzen berechnet (analytisches Fortschreiben).
- **Entwicklerzeitraffer** (Anhang B) verschiebt nur eine Entwickler-Weltzeit in einer **abgetrennten Testwelt**, nie die echte.

### B2. Ereignisbasierte Architektur
- **Zwei Ebenen:**
  1. **`EventBus`** (vorhanden, Signale): nur für die Darstellung und die Bedienoberfläche im Client.
  2. **`WorldEvents`** (Simulation): typisierte, serialisierbare Ereignisse `{id, type, t, scope (settlement/region/world), source, payload, causes[]}`.
     - Sie werden von der Weltautorität erzeugt, im Protokoll gespeichert, an Abonnenten verteilt und gehen auszugsweise in die Chronik.
- **Abonnenten:** per Typ und Bereich registriert (Audio, Musik, Chronik, Nachrichten, NPC-Wissen, Wirtschaft). Kein System ruft ein anderes direkt.
- **Katalog (Auswahl):**
  - `WeatherChanged`, `SeasonChanged`,
  - `NpcRelationshipChanged`, `NpcMoved`, `NpcBorn`, `NpcDied`,
  - `BuildingConstructed`, `BuildingDamaged`, `BuildingOpened`/`Closed`,
  - `VehicleDeparted`, `VehicleArrived`,
  - `MarketOpened`, `PriceChanged`, `BusinessFounded`, `BusinessClosed`,
  - `SettlementFounded`, `CouncilDecisionPassed`, `WorldEventStarted`, `FestivalStarted`, `DisasterStarted`.
- **Heute vorhanden:** Siedlungsprotokolle (`core.events`) mit Typ und Zeit. Sie sind die Keimzelle; die Umstellung auf das typisierte Format gehört zur ersten Aufgabe der Chronik.

### B3. Simulationsstufen
| Stufe | Bereich | Detail | Takt |
|---|---|---|---|
| S0 Nahbereich | sichtbarer Bereich | Einzel-NPC, Fahrzeuge, Tiere (ambient), Audioquellen, Wetter-Partikel | Frame / 10 Hz |
| S1 Siedlung | geöffnete Siedlung | NPC als Daten, Fahrten als Fahrplan, Wetter stündlich | Minute |
| S2 Region | Region des Spielers | Kohorten, Raten, Populationen, Wetterzustand | Stunde/Tag |
| S3 Welt | Rest | Schnappschuss + Raten + geplante Ereignisse | bei Zugriff/täglich |

Hoch- und Herabstufen sind deterministisch (Seeds). Wichtige Individualdaten bleiben erhalten (vorhanden).

### B4. Persistenz und Mehrspieler
- Alle spielrelevanten Zustände sind Teil des Weltzustands und werden über Befehle der Weltautorität verändert: Wetter-Speicher, Populationen, Wirtschaft, Bauten, Chronik, Fahrzeugbesitz.
- Clients senden nur Absichten (vorhanden: `WorldAuthority`/`WorldClient`).
- **Firebase/Firestore** ist **Speicher und Synchronisation, kein Simulationsserver**. Die autoritative Simulation (Tagesschritte, Ereignisse, Wirtschaftsbuchungen) braucht einen eigenen Dienst: Cloud Run oder einen kleinen VPS, Entscheidung in Phase 12, mit Zustimmung zu Kosten.
- Reine Darstellung (Ambient-Tiere, Partikel, Musikwahl) ist **clientseitig** und deterministisch aus dem gemeinsamen Zustand. So sehen alle dasselbe Wetter, aber jedes Gerät berechnet seine Regentropfen selbst.

### B5. Leistung (Godot 4.7.2, GDScript, WebAssembly/WebGL2, iOS Safari)
- **Budget je Frame (iPhone-Ziel 60 fps, mindestens 30):** Simulation S0 ≤ 4 ms, Darstellung ≤ 8 ms.
- **Obergrenzen je Qualitätsstufe (vorhanden: Grafikprofile):** NPC-Knoten, Fahrzeuge, Lichter, Audio-Stimmen, Partikel.
- **Keine** Echtzeit-Schatten, keine Physik-Engine für Verkehr, keine `GPUParticles` als Pflicht, kein Pfad-Tracing für Audio.
- **Datenhaltung:** kompakte Arrays statt Knoten für alles außerhalb von S0. Tagesschritte sind messbar (heute ca. 12 ms Phase 4 + 11 ms Phase 5 je Tag).
- **Ladegrößen:** Audio und große Atlanten werden nachgeladen; das erste Laden bleibt klein.

---

## TEIL C – Roadmap, Abhängigkeiten, Prioritäten

### C1. Einordnung in die bestehenden Phasen (Reihenfolge unverändert)
| Bereich | Schon abgedeckt durch | Erweiterung von | Eigenständiger Bereich |
|---|---|---|---|
| 1 Audio | – | – | **Querschnitt „Audio“** (jederzeit einschiebbar, keine Regeländerung) |
| 2 Wetter/Klima | Klimadaten (Phase 2) | – | **„Umwelt“** |
| 3 Jahreszeiten | Sonnenmodell (Phase 1/2) | – | „Umwelt“ |
| 4 Ökosysteme | Regionen, Rohstoffe (2) | Landwirtschaft (6/7), Naturschutz (9) | „Umwelt“ (Ambient-Tiere früh) |
| 5 NPC-Gesellschaft | Phase 3, 5 | **5-Erweiterung** (Wissen, Gerüchte, Biografie) | – |
| 6 Stadtidentität/Viertel | – | **7** (Urbanisierung), 8 | – |
| 7 Verkehr | Straßen (1/4) | **7** (Straßenbau), **8** (überregional) | Fahrzeuge in der Siedlung: Wunsch Projektinhaber 30.11.2026 |
| 8 Wirtschaft | – | **6** (Kern), 7, 8, 9 | – |
| 9 Kultur/Politik/Diplomatie | Concordium (Erweiterung World Council) | **9, 10, 11** | – |
| 10 Chronik/Nachrichten | Siedlungsprotokolle (4) | 8/9 (Nachrichten) | Chronik-Format früh |
| 11 Beleuchtung | Sonnenmodell, Laternen (1) | – | Querschnitt „Darstellung“ |
| 12 Katastrophen | Gesundheit (3), Living Assets | 6/7 (Dienste), 9 | nach „Umwelt“ |
| 13 Bau | Generator v2; **Phase 7 umgesetzt 0.14.0** (Baukatalog, Baustellen, Urbanisierung, CONSTRUCTION_SYSTEM.md) | **7** | Dach/Ausbau-Stufen, Umbau |
| 14 Veranstaltungen | Vereinstreffen (5) | **5-Erweiterung**, 6, 9, 10 | – |
| 15 Persönliche Entwicklung | Ziele (5) | **6** (Qualifikation, Besitz), 7, 9 | – |
| 16 UI/Informationsarchitektur | HUD, Karten, Globus | jede Phase bringt ihre Ansicht | Rahmen früh |

### C2. Früh vorzubereitende technische Grundlagen
1. **`WorldEvents`-Format + Protokoll + Abonnenten** (B2). Ohne sie kann nichts lose gekoppelt werden.
2. **Chronik-Schema** (§10): unveränderliche Einträge mit Ursachenverweisen.
3. **Umwelt-Zustand je Region** (Wetter-Speicher, Jahreszeit) als Teil des Weltzustands. Zunächst nur Klimamittel, damit Phase 6 (Landwirtschaft) und Audio darauf zugreifen können.
4. **Audio-Busse und Zonen-Infrastruktur** (ohne viele Sounds): Platzhalterfrei, nur die Technik.
5. **Lichtmaske** (Darstellung): spätere Fenster-, Fahrzeug- und Feuerlichter kosten dann fast nichts.
6. **Qualitätsprofile** um Grenzen für Fahrzeuge, Lichter, Stimmen und Partikel erweitern.
7. **Entwickler-Testwelt** (Anhang B), damit Alterung, Jahreszeiten und Wetter sichtbar geprüft werden können.

### C3. Abhängigkeiten (Auszug)
```
WorldEvents ─┬─> Chronik ─> Nachrichten ─> NPC-Wissen/Gerüchte ─> Politik (9)
             ├─> Audio/Musik
             └─> Veranstaltungen ─> Märkte (6) ─> Genehmigungen (9)
Klima ─> Wetter ─┬─> Darstellung (Nässe, Schnee, Wind)
                 ├─> Audio (Regen, Wind)
                 ├─> Landwirtschaft (6/7) ─> Preise (6)
                 ├─> Verkehr (Verzögerung)
                 └─> Katastrophen (Flut, Brand) ─> Dienste (6/7)
Jahreszeiten ─> Vegetation ─> Ökosysteme ─> Landwirtschaft, Naturschutz (9)
Straßengraph ─> NPC-Verkehr ─> Transportkosten (6) ─> Handel zwischen Siedlungen (8)
Grundriss-Daten ─> Bau (7) ─> Innenraumgenerator (vorhanden) ─> Viertel (7)
```

### C4. Priorisierung
Skala 1–5. „Komplexität“, „Leistung“ und „Aufwand“: 5 = hoch, also ungünstig. „Score“ = Immersion + Gameplay − (Komplexität + Leistung + Aufwand) / 3, gerundet.

| Vorhaben | Immersion | Gameplay | Komplexität | Leistung | Abhängigkeiten | Aufwand | Score | Horizont |
|---|---|---|---|---|---|---|---|---|
| Fahrzeuge in der Siedlung + selbst fahren | 5 | 4 | 3 | 2 | Straßen ✅ | 3 | 6 | **kurz** (in Arbeit) |
| Audio-Grundlage (Busse, Zonen, Schritte, Ambience) | 5 | 2 | 2 | 2 | keine | 2 | 5 | **kurz** |
| Lichtmaske + Fensterlicht | 4 | 1 | 2 | 2 | keine | 2 | 3 | **kurz** |
| Ambient-Tiere | 4 | 1 | 2 | 1 | Ökozonen ✅ | 2 | 3 | **kurz** |
| WorldEvents + Chronik-Schema | 2 | 3 | 3 | 1 | keine | 2 | 3 | **kurz** (Fundament) |
| Entwickler-Testwelt | 1 | 1 | 2 | 1 | keine | 2 | 1 | **kurz** (Werkzeug) |
| Wetter (Modell + Darstellung + NPC) | 5 | 3 | 4 | 3 | Klima ✅ | 4 | 4 | mittel |
| Jahreszeiten + Vegetation | 4 | 2 | 3 | 2 | Wetter | 3 | 3 | mittel |
| NPC-Wissen, Gerüchte, NPC-Gespräche | 4 | 4 | 4 | 2 | WorldEvents | 3 | 5 | mittel |
| Veranstaltungen | 4 | 4 | 3 | 2 | WorldEvents, 6 | 3 | 5 | mittel |
| Adaptive Musik | 4 | 1 | 3 | 2 | Audio, Ereignisse | 3 | 2 | mittel |
| Wirtschaft Kern (Phase 6) | 3 | 5 | 4 | 2 | – | 5 | 4 | **freigegeben** |
| Bau (Phase 7) | 4 | 5 | 5 | 3 | 6 | 5 | 5 | **umgesetzt 0.14.0**, Abnahme offen |
| Katastrophen | 3 | 3 | 4 | 3 | Wetter, Dienste | 4 | 2 | lang |
| Ökosystem-Populationen | 3 | 2 | 4 | 2 | Jahreszeiten | 4 | 2 | lang |
| Überregionaler Verkehr | 3 | 4 | 4 | 2 | 8 | 4 | 4 | gemäß Phasen |
| Diplomatie/Weltgremien | 3 | 4 | 5 | 1 | 9/10 | 5 | 3 | gemäß Phasen |

**Kurzfristig** (die nächsten Aufträge, ohne Phasenreihenfolge zu ändern):
- Phase 6 Kern (freigegeben),
- Fahrzeuge (Wunsch Projektinhaber),
- Entwickler-Testwelt,
- danach auf Freigabe: Audio-Grundlage, Lichtmaske, Ambient-Tiere, WorldEvents/Chronik-Schema.

**Mittelfristig:**
- Wetter, Jahreszeiten, Musik, NPC-Wissen/Gerüchte, Veranstaltungen (als „Umwelt“ bzw. 5-Erweiterung, jeweils auf Freigabe),
- Phase 7.

**Langfristig:**
- Katastrophen, Populationen, Diplomatie,
- Phasen 8–13.

### C5. Nur konzeptionell dokumentieren (vorerst nicht umsetzen)
- Internationale Organisationen,
- Friedensverhandlungen,
- Flugverkehr,
- Fernbahn,
- Gesundheitskrisen (Epidemien),
- Medien jenseits von Aushang/Zeitung,
- Unternehmensanteile und Börse.

### C6. Erst nach stabiler technischer Grundlage
- **Mehrspieler-Synchronisierung** von Wetter, Verkehr und Wirtschaft: erst mit dem Simulationsdienst (Phase 12).
- **Große Städte:** über 300 sichtbare Objekte erst nach Atlanten und Messungen auf echten iPhones.
- **Katastrophen mit Ausbreitung:** erst nach Wetter und Diensten.

---

## TEIL D – Verbindliche Regeln für die weitere Entwicklung
1. **Fertig oder gar nicht:** Was umgesetzt wird, funktioniert vollständig und ohne Platzhalter. Was nicht fertig wird, bleibt im Plan und wird nicht halb eingebaut.
2. Die Phasenplanung und ihre Freigaberegeln bleiben bestehen. Eigenständige Bereiche (Audio, Umwelt, Darstellung) werden **als eigene Aufträge freigegeben**.
3. Kein Kernsystem des Master-Prompts geht verloren.
4. Jede neue Idee wird mit der Architektur abgeglichen: Weltzeit, Weltautorität, Stufen, Ereignisse, Persistenz.
5. **Modular:** Daten in `data/…`, Regeln in Kern-Modulen ohne Szenenabhängigkeit, Darstellung getrennt.
6. **Keine generative KI** als Voraussetzung für NPC-Verhalten, Dialoge oder Weltprozesse.
7. **Keine kostenpflichtigen Assets** ohne ausdrückliche Zustimmung.
8. **Kostenlose Assets nur nach Lizenzprüfung.** Lizenz, Quelle, Autor, Format, Größe und Bearbeitung werden dokumentiert, Lizenzdateien bleiben erhalten. Kein „NC“ für ein Projekt mit möglicher kommerzieller Zukunft.
9. Die Art-Direction bleibt erhalten:
   - Penzilla-Kamera, Konturfarbe, Dreiton-Schattierung.
   - Fremde Assets werden über die Pipeline angeglichen oder nicht verwendet.
10. **iPhone/PWA zuerst:** Jede Entscheidung nennt ihre Kosten für Frame, Speicher und Download.
11. **Die Welt lebt weiter, ohne Abwesende zu bestrafen:** Fristen nur bei freiwillig übernommenen Pflichten, Schutz bei Katastrophen, keine täglichen Login-Pflichten.
12. **Kopplung ist Pflicht:** Jedes System nennt, welche Ereignisse es liest und schreibt. Ein Feature ohne Wirkung auf die Welt wird nicht gebaut.

---

## TEIL E – Noch nicht umgesetzte Anforderungen aus diesem Dokument
| # | Anforderung | Status |
|---|---|---|
| 1 | Audio-Engine (Quellen, Zonen, Busse, Verdeckung, Schritte, Stimmen) | ⬜ |
| 1a | Adaptive Musik in Schichten | ⬜ |
| 1b | Audio-Bibliothek mit Lizenzdokumentation | ⬜ |
| 2 | Wettermodell, Wetterdarstellung, Wetterkopplungen | ⬜ |
| 3 | Jahreszeiten (regional), Vegetationsphasen | ⬜ (Tageslänge ✅) |
| 4 | Ambient-Tiere, Populationen, Nutz-/Haustiere, Ökowerte | ⬜ |
| 5 | NPC-Wissen, Gerüchte, Biografie, Generationen, NPC↔NPC-Gespräche sichtbar | ⬜ |
| 6 | Stadtidentität, Viertel | ⬜ |
| 7 | Fahrzeuge in der Siedlung, Spieler fährt, Busse mit Fahrplan | ✅ umgesetzt (0.13.0) |
| 7a | Bahn, Häfen, Flughäfen, Güterverkehr zwischen Siedlungen | ⬜ (Phase 8) |
| 8 | Wirtschaft Phase 6 | ✅ umgesetzt (0.12.0) |
| 8a | Krisen mit Ursachenprotokoll, Versorgungsnetze | ⬜ |
| 9 | Kultur/Feiertage, Medien, Diplomatie, Weltgremien | ⬜ (Phasen 9–11) |
| 10 | WorldEvents, Chronik, Nachrichten | ⬜ (Siedlungsprotokolle ✅) |
| 11 | Lichtmaske, Fenster-/Fahrzeug-/Feuerlicht, Tageslicht-Rampe | ⬜ (Sonnenmodell, Laternen ✅) |
| 12 | Katastrophen und Dienste | ⬜ |
| 13 | Spielerbau mit Bauphasen | ⬜ (Generator v2 ✅) |
| 14 | Veranstaltungsmodell, Spieler-Veranstaltungen | ⬜ (Vereinstreffen ✅) |
| 15 | Fähigkeiten, Qualifikationen, Besitz, Ruf | ⬜ |
| 16 | Einheitliche Navigation mit 9 Bereichen | ⬜ (Globus, Karten ✅) |

Die Liste wird bei jedem Auftrag fortgeschrieben. Die Phasenliste mit den übrigen offenen Funktionen steht in [ROADMAP.md](ROADMAP.md#offene-funktionen-übersicht).

---

## Anhang A – Asset-Pipeline im Penzilla-Stil
**Ziel:** Der Projektinhaber nennt nur Anzahl und Art der Assets. Daraus entstehen viele neue Assets, alle im Penzilla-Stil, prüfbar und reproduzierbar.

### A1. Werkzeuge (in dieser Umgebung nutzbar)
| Werkzeug | Eignung | Stand |
|---|---|---|
| **Eigener Renderer `tools/art/isorender.py`** (numpy/scipy) | Exakte Penzilla-Kamera (Raute 512 × 292, 34,8°/45°), Dreiton-Flächen, Pflaumen-Kontur `#2b0f2a`, prozedurale Oberflächen; auch gerade 3/4-Innenraumprojektion | ✅ – damit sind Concordium, Türen und Innenraum-Möbel entstanden |
| **Voxel-Import (`.vox` MagicaVoxel)** | Voxel → Quader-Volumen → derselbe Renderer. Ideal für Fahrzeuge, Möbel, Requisiten; Quelle für Zuschnitte | ✅ `tools/art/voxel.py`, `voxel_vehicles.py` (0.13.0) |
| **Paletten-Abgleich** | Farben werden auf die Penzilla-Palette (128–200 Töne, vorhanden) gezogen, kein Fremdfarbton | ✅ (Charakterpalette, Living Assets) |
| **Automatische QA** (Kanten, Anker, Palette, Spielgröße, Kontaktbögen) | Prüft jedes Asset gegen die Regeln | ✅ (Living Assets G3) |
| **Blender (headless, `blender -b -P`)** | Komplexe organische Formen, Sculpting, echte Meshes | ⬜ – `pip install bpy` wurde in dieser Umgebung abgelehnt. Installation (z. B. über apt) nur mit Zustimmung des Projektinhabers. Für den Penzilla-Look ist es **nicht nötig**: Der Stil lebt von klaren Grundkörpern, Kontur und Dreiton-Schattierung, die der eigene Renderer exakt trifft. Blender lohnt sich erst für Figuren oder Tiere mit Animation. |
| ImageMagick (`convert`) | Atlanten, Zuschnitt, Skalierung | ✅ installiert |

**Empfehlung:** kein Blender als Pflicht. Die Pipeline baut auf dem eigenen Renderer auf:
1. Modelle als **Daten** (Grundkörper + Materialien + Teile) oder als **Voxel** (`.vox`),
2. Rendern mit Penzilla-Kamera,
3. Penzilla-Nachbearbeitung,
4. QA,
5. Import in Godot.

Das ist vollständig in der Kommandozeile reproduzierbar, auch aus der iPhone-App, weil die Arbeit im Cloud-Container läuft.

### A2. Ablauf
1. **Auftrag:** `data/art_orders/<datum>.json`, z. B. `{"kategorie":"bank","anzahl":6,"varianten":["holz","metall"],"stil":"Siedlung gemäßigt"}`.
2. **Spezifikation je Kategorie** (`tools/art/specs/<kategorie>.py`): Maße in Metern (Penzilla-Maßstab: 1 Kachel = 2 m), Teile, Materialien, erlaubte Variation (Farben aus der Palette, Proportionen ± x %, Zusatzteile).
3. **Erzeugen:** Seeds je Variante (reproduzierbar) → Modell → Render in 1, 2, 4 oder 8 Richtungen. Außen in Penzilla-Iso, innen in 3/4-Ansicht.
4. **Nachbearbeitung:** Palette einrasten, Kontur 2 px außen / 1 px Falten, Kanten ohne Halbtransparenz, Anker (Fußpunkt) setzen, Living-Assets-Zustände automatisch ableiten (Abnutzung, Schnee, Schaden).
5. **QA:**
   - Automatisch: Palette, Größe im Spiel, Anker, Kantenreinheit, Lesbarkeit bei Zoom 0,5.
   - Kontaktbogen neben echten Penzilla-Assets **zur Sichtprüfung**: Ich prüfe jedes Blatt selbst; der Projektinhaber gibt frei.
6. **Import:** Atlas je Kategorie, `credits.json`-Eintrag (eigene Arbeit oder Quelle + Lizenz), Godot-Import, Test im Spiel (Screenshot in der echten Szene).

### A3. Modell und Effort-Stufe
- **Pipeline aufbauen, neue Kategorien entwerfen, Sichtprüfung der Kontaktbögen:**
  - Opus-Modell (Opus 5.5) mit hohem Effort.
  - Hier zählt Urteilsvermögen bei Form, Proportion und Stilnähe.
- **Serienproduktion bekannter Kategorien** (weitere Varianten eines geprüften Generators):
  - Sonnet-Modell (Sonnet 5.5) mit mittlerem Effort genügt.
  - Die Qualität sichern dann Spezifikation und automatische QA. Die Sichtprüfung des Kontaktbogens bleibt Pflicht.
- **Nicht empfohlen:** generative Bild-KI für Assets. Sie trifft Kamera, Kontur und Palette nicht zuverlässig, und die Rechte an den Ergebnissen sind unklar.

---

## Anhang B – Entwickler-Testwelt (nur für den Projektinhaber)
**Zweck:** Zeit raffen und Systeme künstlich verändern, um Alterung, Jahreszeiten, Wetter, Wirtschaft oder Demografie sichtbar zu prüfen, **ohne** die echte Welt zu verändern.

- **Zugang:**
  - Nur über einen Entwicklerschalter im Menü, der erst nach Eingabe eines **lokal gesetzten Entwickler-Codes** erscheint.
  - Der Code wird nicht im Repository gespeichert. Gespeichert wird nur sein Hash (Salt + SHA-256), den der Projektinhaber selbst setzt.
  - Im Mehrspieler übernimmt eine Server-Rolle „developer“ diese Prüfung (Phase 12).
- **Getrennte Welt:**
  - Eigener Speicherstand (`user://dev_world.json`, wie die Tests mit `use_storage`).
  - Eigener Zeitversatz (`dev_time_offset`).
  - Wird beim Verlassen nicht in die echte Welt übernommen.
- **Werkzeuge:**
  - Zeitraffer: +1 h / +1 Tag / +1 Woche / +1 Monat / +1 Jahr, oder kontinuierlich ×60 / ×3600. Die Tagesschritte laufen dabei wirklich, mit Fortschrittsanzeige.
  - Datum und Uhrzeit setzen (Tag/Nacht, Jahreszeit).
  - Visuelle Zustände erzwingen: Abnutzung, Schaden, Brand, Bewuchs, Schnee (Living Assets) je Gebäude oder global.
  - Später Wetter erzwingen.
  - Systemwerte setzen: Vorräte, Bedürfnisse, Stimmung, Beziehungen, Preise, Bevölkerung (+/− NPC).
  - Leistungsanzeige (vorhanden) und Ereignisprotokoll live.
- **Sicherheit:** Keine Entwicklerfunktion ist in der normalen Bedienung sichtbar oder ohne Code erreichbar. Befehle der Testwelt gehen nie an die echte Weltautorität.
- **Einordnung:** Werkzeug, keine Spielmechanik. **Umgesetzt in 0.13.0** ([DEV_TOOLS.md](DEV_TOOLS.md)).
