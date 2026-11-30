# BUILD_AND_DEPLOYMENT

## 1. Werkzeuge [IMPLEMENTIERT]
- **Godot 4.7.2 Stable** (offizielles Release von GitHub). Kein C#, keine Plugins.
- Export-Templates: nur `web_nothreads_release.zip` / `web_nothreads_debug.zip` werden benötigt.

## 2. Lokaler Build
```bash
# optional: gekaufte Penzilla-Assets holen und verarbeiten (Link = privat!)
pip install pillow requests cryptography
python3 -I tools/assets/fetch_mega_folder.py "$MEGA_ASSETS_URL" /tmp/penzilla_src --only GiantCityBuilder.zip,Ultimate_Protagonist.zip,Basic_GUI_Bundle.zip,Isometric_RPG_Buildings.zip,Top-Down_Retro_Interior.zip,Stylized_GrassAndDirt.zip
python3 -I tools/assets/import_penzilla.py /tmp/penzilla_src .     # Einzeldateien + zusammengesetzte RPG-Läden
python3 -I tools/assets/import_character.py /tmp/penzilla_src .   # Figuren-Ebenen (Ultimate Protagonist)

godot --headless --path . -s res://scripts/geography/planet_bake.gd   # nur nach Änderung an Seed/Generator (Ergebnis wird committet)
godot --headless --path . --import
godot --headless --path . res://tests/test_runner.tscn          # Exitcode 0 = ok
mkdir -p build/web
godot --headless --path . --export-release "Web" build/web/index.html
node tools/serve_and_shoot.js build/web build/shots              # optional: Browser-Smoke-Test (Playwright)
node tools/browser_editor_test.js build/web build/editor          # optional: Charakter-Editor im Browser
TZ_ID=America/New_York node tools/world_shots.js build/web build/world "?preview=21:00"   # Welt, Zeitzone, Nachtvorschau
node tools/perf_measure.js build/web build/perf desktop|iphone   # Diagnose-Messung (PERFORMANCE.md §7)

# Living Assets (optional, docs/living_assets/README.md) – numpy, scipy, pillow
python3 -I tools/assets/inventory.py /tmp/penzilla_src .            # Inventar-CSV
python3 -I tools/assets/make_living_states.py /tmp/penzilla_src . --qa /tmp/living_qa   # Zustände (privat, assets/penzilla/states/) + Prüfbericht
python3 -I tools/assets/make_vfx.py .                               # eigene VFX (assets/vfx/, wird committet)
# Test-Galerie: build/web im Browser mit ?gallery=living[&profile=ultra|hoch|leistung] öffnen
```
`build/` ist in `.gitignore`.

## 3. Web-Export-Einstellungen (`export_presets.cfg`) [IMPLEMENTIERT]
| Einstellung | Wert | Grund |
|---|---|---|
| Renderer | GL Compatibility (WebGL 2) | einzig sinnvoller Web-Renderer, iOS-tauglich |
| `variant/thread_support` | **false** | keine SharedArrayBuffer/COOP/COEP nötig → GitHub Pages & iOS Safari |
| `vram_texture_compression/for_mobile` | true (ETC2/ASTC) | Speicher auf iPhone |
| `html/canvas_resize_policy` | 2 (adaptiv) | volle Fläche, Pixeldichte |
| `progressive_web_app/enabled` | true | Manifest + Service Worker + Offline-Seite |
| `progressive_web_app/display` | standalone | App-Gefühl vom Home-Bildschirm |
| `progressive_web_app/orientation` | any | Hoch- und Querformat |
| `progressive_web_app/ensure_cross_origin_isolation_headers` | false | ohne Threads nicht nötig |
| Icons | 144/180/512 aus `web/icons/` | Android/iOS |
| `html/head_include` | iOS-Meta-Tags, Theme-Farbe, Touch-CSS | Standalone-Modus, kein Gummiband-Scrollen |
| `include_filter` | `data/*.json` | JSON-Daten werden ins PCK gepackt |

**PWA-Dateien** (`index.manifest.json`, `index.service.worker.js`, `index.offline.html`, Icons) werden von Godot beim Export **erzeugt**, inklusive automatischer Cache-Versionierung. Deshalb gibt es kein handgepflegtes `web/manifest.json` / `service-worker.js` (würde mit jedem Godot-Update auseinanderlaufen). Quellen liegen in `web/icons/` und `export_presets.cfg`.

## 4. GitHub Actions (`.github/workflows/web.yml`) [IMPLEMENTIERT, in CI verifiziert]
Ablauf bei jedem Push / Pull Request:
1. Godot 4.7.2 + Web-Templates laden (gecacht).
1a. **Penzilla-Assets**: aus dem Cache, sonst über das Secret `MEGA_ASSETS_URL` von MEGA laden und mit `import_penzilla.py` verarbeiten. Ohne Secret: Warnung + Platzhalter-Build.
2. `--import`
3. **Testsuite** (`tests/test_runner.tscn`) – Build bricht bei Fehlern ab.
4. Web-Export + Prüfung, dass `wasm`, `pck`, Manifest und Service Worker existieren.
5. Build als **Artefakt** (`worlds-web-<sha>`, 14 Tage) – auch für Feature-Branches herunterladbar.
6. **Deployment nach GitHub Pages nur von `main`** (Standard-Branch) oder manuell (`workflow_dispatch`).

Erster Lauf auf `claude/worlds-phase-1-foundation-5131yh`: Build, Tests, Export, Artefakt ✅; Deployment korrekt übersprungen (kein `main`).

## 4a. Secret für die Penzilla-Assets (einmalig, durch Projektinhaber) [ERLEDIGT – in CI-Lauf #13 erkannt, 24.11.2026]
Damit die veröffentlichte Version die echten Grafiken enthält:
1. github.com → Repository **Claude-Worlds** → **Settings** → **Secrets and variables** → **Actions** → **New repository secret**.
2. Name: `MEGA_ASSETS_URL` · Wert: der MEGA-Ordnerlink inkl. `#…`-Schlüssel.
3. Speichern. Der nächste Build lädt die Pakete (einmalig ~1 GB, danach aus dem Cache).
Secrets sind verschlüsselt, in Logs maskiert und für Pull Requests aus Forks nicht verfügbar.

## 5. GitHub Pages einrichten (einmalig, durch Projektinhaber) [ERLEDIGT 24.11.2026]
1. Repository → **Settings → Pages → Build and deployment → Source: „GitHub Actions“**.
2. Phase-1-Branch nach `main` mergen (Pull Request) **oder** Workflow manuell starten: *Actions → Build & Deploy (Web) → Run workflow* (Branch wählen). Hinweis: Die Umgebung `github-pages` erlaubt standardmäßig nur Deployments vom Standard-Branch; für Feature-Branches ggf. unter *Settings → Environments → github-pages* freigeben.
3. URL: `https://rxplxcxd.github.io/Claude-Worlds/`

## 6. iPhone-Test (durch Projektinhaber) [OFFEN]
1. URL in **Safari** öffnen, ~40 MB Download abwarten (erster Start).
2. Prüfen: Start, Joystick, Tippen-zum-Gehen, Ziehen, Pinch-Zoom, Interaktions-Taste, Menü, Hoch-/Querformat.
3. **PWA:** Teilen → „Zum Home-Bildschirm“ → vom Icon starten (Vollbild ohne Safari-Leisten).
4. Menü → „Leistungsanzeige (FPS)“ einschalten und FPS notieren.
5. Probleme bitte mit iPhone-Modell, iOS-Version, Hoch/Quer und Screenshot melden.

## 6a. Updates ohne Cache-Leeren (seit 0.11.0) [IMPLEMENTIERT, in Chromium geprüft]
- **Build-ID:** Jeder Build hat die ID `<technisch>-<commit>-<zeit>`.
  - `tools/version/sync_version.py --build build/web <commit>` schreibt sie in `version.json`, in `index.html` (`WORLDS_BUILD`, `WORLDS_TECH`) und als `CACHE_VERSION` in den Service Worker.
- **Service Worker** (nachträglich gepatcht, Marke `/*worlds-update*/`):
  - `skipWaiting` und `clients.claim`;
  - die Dateien beim Installieren mit `{cache:'reload'}` laden (nicht aus dem HTTP-Cache);
  - die Seite selbst zuerst aus dem Netz holen (`no-cache`), offline aus dem Cache.
- **Seite:**
  - Sie vergleicht ihre eigene Build-ID mit `version.json` (`no-store`).
  - Ist sie veraltet, löscht sie alte WORLDS-Caches, aktualisiert den Service Worker und lädt **einmal** neu (Schutz über `sessionStorage`).
  - Kontrolliert noch ein Service Worker eines älteren Builds die Seite, wird er abgemeldet und neu geladen.
- **Prüfung:** `node tools/web_update_check.js <buildA> <buildB>` – Build A ausliefern, dann Build B; geprüft wird, dass Seite, Cache und Service Worker auf B wechseln.
- **Einschränkung:** Builds **vor** 0.11.0 hatten einen Service Worker, der die Seite zuerst aus dem Cache lieferte. Beim ersten Update von so einem alten Stand braucht der Browser einen Neustart der App (bzw. einen zweiten Aufruf), bis er den neuen Service Worker holt. Danach geht es automatisch.

## 7. Bekannte Hinweise
- GitHub meldet eine Node-20-Deprecation-Warnung für `actions/*@v4` (läuft auf Node 24 weiter). Aktualisierung auf neuere Hauptversionen bei Bedarf.
- Web-Build mit Penzilla-Assets: `index.pck` ≈ 5,2 MB (Grafiken 3,5 MB + Mipmaps).
- `index.wasm` ist ~39,5 MB unkomprimiert (GitHub Pages liefert komprimiert aus). Eine reduzierte Engine-Build-Variante (eigene Templates ohne 3D) ist eine spätere Optimierung (PERFORMANCE.md).
