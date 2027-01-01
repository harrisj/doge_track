# DOGETrack — Project Agents & Commands

**Project:** DOGETrack — a Bridgetown static site tracking DOGE staff movements and government work patterns across federal agencies.  
**Architecture:** Ruby + Bridgetown + Sequel + SQLite backend, with YAML-driven data, a full set of domain models, and generated API/CSV/site assets.

---

## Quick Command Reference

| Command | Purpose | Notes |
|---------|----------|--------|
| `bin/bridgetown start` | Start the development server | Runs on port 4000 by default |
| `bin/bridgetown build` | Build the site for production | Outputs to `output/` |
| `bundle exec bt` | Run default deploy build | Equivalent to `rake deploy` |
| `bin/bt regenerate` | Complete clean rebuild of DB, site, and assets | Equivalent to `rake data:rebuild_db` + `rake generate` |
| `bin/bt generate` | Run all generate tasks (CSV, search, etc.) | Uses Rake namespace |
| `bin/bt changed` | Generate recent changes summary for last 12 weeks | Updates `src/_data/changes.yml` |
| `bundle exec rake test` | Run full test suite | Sets `BRIDGETOWN_ENV=test` |
| `bundle exec rake deploy` | Production build and deployment | Sets up frontend + builds site |
| `bundle exec rake generate:csv` | Generate CSV files for analysis | Builds `src/csv/*.csv` files |
| `bundle exec bt data:rebuild_db` | Clean, recreate DB, and repopulate from YAML | Runs full validation + populate + linkify |
| `bundle exec bt data:populate_db` | Load YAML raw data into `data/doge.db` | Must run after `data:create_db` |
| `bundle exec bt data:clean_db` | Delete `data/doge.db` | Safe to run anytime |
| `bundle exec bt data:create_db` | Create empty SQLite database with full schema | Calls `data/scripts/create_db.rb` |
| `bundle exec bt data:validate` | Validate all raw YAML files | Runs all YAML validators in order, including `validate_schemas` |
| `bundle exec bt data:validate_schemas` | Meta-validate JSON Schemas + validate YAML against them | Exits 1 on any failure; reports files without schema headers as skipped |
| `bundle exec bt data:validate:people_yaml` | Validate people + aliases YAML | Depends on `validate_aliases_yaml` |
| `bundle exec bt data:validate:systems_yaml` | Validate systems YAML | Depends on `validate_aliases_yaml` |
| `bundle exec bt generate:csv` | Generate CSV files in `src/csv/` | Agencies, people, positions, events |
| `bundle exec bt generate:changed` | Build weekly changes summary in `src/_data/changes.yml` | Looks at git history, last 12 weeks |
| `bundle exec bt generate` | Run all generate tasks | Currently just CSV |
| `bundle exec bt frontend:build` | Build frontend assets via esbuild | Runs `yarn run esbuild` |
| `bundle exec bt frontend:dev` | Watch frontend assets during development | Runs `yarn run esbuild-dev` |
| `bundle exec bt test` | Run full test suite | Sets `BRIDGETOWN_ENV=test` |
| `bundle exec bt data/scripts/populate_db.rb` | Direct script: load YAML → DB | Same as `data:populate_db` |
| `bundle exec bt data/scripts/generate_csv_files.rb` | Direct script: DB → CSV files | Same as `generate:csv` |
| `bundle exec bt data/scripts/linkify_db.rb` | Direct script: add internal links to DB text fields | Called by `populate_db` |
| `bundle exec bt data/scripts/validate_people_yaml.rb` | Normalize + sort person YAML files | Ensures slugs, sorts positions, assigns IDs |
| `bundle exec bt data/scripts/validate_events_yaml.rb` | Normalize events YAML, re-route interagency events | Assigns IDs, validates sources, sorts dates |
| `yarn run esbuild` | Build frontend JS/CSS | Production build |
| `yarn run esbuild-dev` | Watch mode for frontend | Development |

---

## Data Pipeline Overview

```
raw YAML in data/raw_data/
        ↓ (data:validate + data:populate_db)
data/doge.db (SQLite, 28 tables, Sequel ORM)
        ↓ (linkify_db.rb)
DB fields linkified (blurb, text, evidence, summary)
        ↓ (API plugin builder, generate:csv, site pages)
output/api/*.json, src/csv/*.csv, output/
        ↓
Bridgetown static site pages
```

### Data Sources (YAML files)
- `data/raw_data/agencies/*.yaml` — individual agency files with embedded events
- `data/raw_data/people/*.yaml` — person records with positions
- `data/raw_data/aliases/*.yaml` — DOGE aliases (may have positions independently)
- `data/raw_data/cases.yaml` — court cases
- `data/raw_data/interagency.yaml` — events spanning multiple agencies
- `data/raw_data/systems.yaml` — government systems and access roles
- `data/raw_data/publishers.yaml` — news publishers
- `data/raw_data/sources.yaml` — source URLs
- `data/raw_data/projects.yaml` — project tracking
- `data/raw_data/entities.yaml` — general entities
- `data/raw_data/exec_orders.yaml` — executive orders
- `data/raw_data/questions.yaml` — Q&A records
- `data/raw_data/roundups.yaml` — media roundup listings (NYT, ProPublica, etc.)
- `data/raw_data/tracks.yaml` — work streams (e.g. `personnel`, `fraud`)
- `data/raw_data/documents.yaml` — document references (validated only, not loaded)
- `data/raw_data/change_log.yaml` — weekly changelog, read by `generate_changed.rb`

DB-loaded YAML (processed by `populate_db.rb`): agencies, people, aliases, cases, questions, exec orders, systems, publishers, sources, projects, entities, interagency. The rest (`roundups`, `tracks`, `documents`, `change_log`) are consumed by static-site builders or docs only — they do **not** enter the database.

All YAML files are processed through a series of `data/scripts/validate_*.rb` scripts before database population.

---

## Database Schema (SQLite, via `create_db.rb`)

The schema is generated from Ruby models via `create_db.rb`. All created tables are tracked in the models directory. The database is **fully reproducible** from raw YAML files — it serves as a denormalized operational store for site generation and analysis.

The database file is at `data/doge.db`. When possible, use the SQLite MCP tools to query the database rather than CLI tools. **Prerequisite:** call `sqlite__open_database` with the full path (e.g. `data/doge.db`) first — the other MCP tools will fail with "Database file does not exist" if the DB hasn't been opened. Pass the database name/path returned by `open_database` (not bare `doge.db`) in subsequent `database_info`/`list_tables`/`execute_read_query` calls.

**Table Count:** 29 total tables (15 core entity tables + 13 junction/association tables + 1 special `questions` table)
**Record Types:** agencies, people, positions, events, cases, systems, roles, exec_orders, sources, publishers, projects, entities, aliases, affiliations, questions

### Core Tables
| Table | Key Columns | Notes |
|-------|-------------|--------|
| `agencies` | id, slug, short_name, parent_id, doge_base | Hierarchical (parent_id), slug unique |
| `people` | name (PK), slug, sort_name, association, own_page, age_joined | association: confirmed/auxiliary/possible; own_page boolean |
| `positions` | id, type, category, work_schedule, agency_id, name, doge_alias_id, from_agency_id, start_date, end_date, sort_date | Full federal position schema with EDTF date fields |
| `events` | id, type, date, sort_date, time, text | Event records with linkified_text field |
| `cases` | case_no (PK), name, description, date_filed, link, status | |
| `govt_systems` | id, acronym, name, type, category, agency_id | DOGE-created systems tracked |
| `system_roles` | id, govt_system_id, name, doge_alias_id, agency_id | Multi-field access role tracking |
| `executive_orders` | id (auto-increment INT PK), title, date, link, summary, short_summary, all_agencies, directs_doge | Only table with integer PK |
| `sources` | url (PK), pub_id | Foreign key to publishers; primary citation tracker |
| `publishers` | id (PK), name, short_name, slug, hostname | News publishers |
| `projects` | id (PK), title, summary, path | Project tracking with label_text/color |
| `entities` | id (PK), title, description, type, website, visible | General entity references |
| `affiliations` | id (PK), entity_id, name, role, timeframe | Person-entity affiliations |
| `doge_aliases` | id (PK), agency_id, name, evidence | Names linking to people/entities; linkified_evidence field |
| `questions` | id (PK), question, context, name, case_no, agency_id | Q&Amp;A records for open questions |

### PK & Linkage Gotchas
- **Some PKs are natural string keys, not surrogate IDs:** `people.name`, `cases.case_no`, and `sources.url` are PRIMARY KEYs. Joins between people ↔ positions ↔ events ↔ affiliations ↔ system_roles key off these strings (e.g., `positions.name` = person's full name; `events_people.name` = person's full name).
- `executive_orders.id` is the only **integer** PK (auto-increment); every other table uses an 8-char short-UUID string `id`.
- `positions` link to people via `positions.name` OR via `doge_alias_id` → `doge_aliases` (only 40 of 515 positions use an alias; 1 position has NULL `name`).
- `events_people` junction key is composite `UNIQUE (name, event_id)` with FK `name → people.name`.
- Required NOT NULL columns: `events` (`id, type, date, sort_date, text`), `positions` (`id, type, category, sort_date`).
- `people.association` defaults to `'confirmed'`; valid values: `confirmed`, `auxiliary`, `possible`.
- The DB is fully recreated from `data/raw_data` on every rebuild (`data:clean_db` + `data:create_db` + `data:populate_db`); models should treat it as read-only — manual DB edits never persist.

### Junction Tables
- `agencies_events` — agency ↔ event associations
- `agencies_cases` — agency ↔ case links
- `agencies_executive_orders` — agency ↔ executive order links
- `events_projects` — event ↔ project integrations
- `events_sources` — event ↔ source citations
- `events_people` — person ↔ event participations (composite UNIQUE on `name, event_id` where name references people.name)
- `positions_projects` — position ↔ project links
- `positions_sources` — position ↔ source citations
- `doge_aliases_events` — alias ↔ event links
- `doge_aliases_sources` — alias ↔ source citations
- `affiliations_sources` — affiliation ↔ source citations
- `sources_system_roles` — source ↔ system role documentation
- `govt_systems_projects` — government system ↔ project integrations
- `questions` — q&a tracking (self-referencing but treated as core)

All relationships are many-to-many via Sequel's `many_to_many` and `one_to_many` macros.

**Total Tables**: 29 (15 core + 13 junction) including questions table.

---

## Model Architecture (Ruby / Sequel)

Models live in `models/` and follow standard Sequel conventions:

- `Agency` — has children, positions, system_roles, cases, EO links; methods for `all_events`, `all_positions`, `all_agency_ids`, `page_url`
- `Person` — has positions; association defaults to "confirmed" if positions exist, else "auxiliary"
- `Position` — full federal position model with date fields, truth columns, series, etc.
- `Event` — text events linked to agencies, people, doge_aliases, sources, cases
- Each model uses `eager_graph` for efficient joins and `many_to_many` for association tables

The `populate_db.rb` script coordinates loading all YAML data and building relationships. It processes agencies first, then people (with position assignment), then aliases, cases, questions, exec orders, systems — all in dependency order.

---

## Sandbox Rules
- Stay inside the project root and `/tmp`.
- Never commit directly to `main`, merge, or push upstream.
- Only edit version-controlled files (except `SCRATCHPAD.md`, `MEMORY.md`, and `AGENTS.md`). Ask before editing untracked files and back them up first. If there are unstaged commits you didn't make yourself, ask before force resetting.
- Ask the user to whitelist blocked sites if external access is needed.

---

## Important Notes & Gotchas

1. **YAML IDs are 8-char short UUIDs** — generated by `ShortUUID.shorten` when missing. Do not manually assign IDs; let the validation scripts handle it.

2. **EDTF dates** — All date fields in YAML use EDTF format (e.g., `2026-07-XX` or `2025-08-~08`). The `edtf` gem (v5+) handles parsing natively; do not strip or mutate trailing `~` qualifiers before parsing. Do not use plain ISO dates unless they're unambiguous EDTF.

3. **Dates might not match** - this is an inherently messy dataset. There may be cases where we know specific dates for a person's departure from an agency or the government but not know when they ended a detail to another agency. Those dates will be kept null, even though we know an upper bound for the detail to end.

4. **Truth settings** — for dates and a few other fields, it is important to look at the associated `_truth` field (eg. `end_date_truth`). In order of declining confidence, its values can be `verified`, `self-reported`, `reported`, `inferred` and `guessed`.

5. **Interagency events** — Events with multiple agencies are stored in `interagency.yaml` and reassigned during population. The script separates them and only assigns to the interagency file if they truly span >1 agency.

6. **Person positions & aliases** — A person's YAML file may omit positions that are instead defined in an alias YAML. The `validate_people_yaml.rb` script merges alias positions back into the person record.

7. **DOGE base agencies** — The `doge_base` boolean on agencies flags which agencies are DOGE-controlled. Used for filtering in site generation.

8. **Linkified fields** — After `linkify_db.rb` runs, fields like `linkified_blurb`, `linkified_text`, `linkified_evidence`, `linkified_summary` contain HTML with internal anchor links. These are consumed by Bridgetown's site rendering.

9. **Rake task ordering matters** — `data:rebuild_db` runs `data:validate` first, then `data:clean_db`, then `data:create_db`, then `data:populate_db` (which calls `linkify_db.rb`). Do not skip validation if adding/editing YAML.

10. **`generate:changed` uses git history** — The script checks `git diff` for the last 12 weeks to determine what changed. It will not work correctly if git is not available or if the repo is shallow.

11. **API JSON generation** — the `generate_api.rb` plugin builder (post_write hook) outputs API JSON to `output/api/`. Each agency file includes its events with embedded agency/person/alias data.

12. **CSV generation** — `generate:csv` outputs 4 files: `agencies.csv`, `people.csv`, `positions.csv`, `events.csv`. Used by site data tables and for bulk analysis.

13. **`src/_data/changes.yml`** — Generated by `generate:changed`, consumed by site to show recent updates.

14. **Puma configuration** — `config/puma.rb` sets workers/threads based on `BRIDGETOWN_CONCURRENCY` and `BRIDGETOWN_MAX_THREADS`. Preload app is enabled.

15. **Bridgetown plugins** — Enabled: `bridgetown-seo-tag`, `streamlined`, and `bridgetown_sequel` (DB access). See `config/initializers.rb`.

16. **Frontend bundling** — Uses esbuild with custom plugins for glob imports, PostCSS, Sass. Config in `esbuild.config.js` and `esbuild.defaults.js`.

17. **Validation scripts are idempotent** — Running `validate_people_yaml.rb` multiple times is safe; it sorts positions and writes back consistently.

18. **`data:populate_db` chains linkify** — The task runs `populate_db.rb` then `linkify_db.rb` automatically. `linkify_db.rb` adds `linkified_*` HTML fields (internal anchor links) to blurb/text/evidence/summary.

19. **`regenerate` is the full rebuild** — `bin/bt regenerate` = `rake data:rebuild_db` + `rake generate`. Use it for a complete clean rebuild of all outputs (DB, site pages, API JSON, CSV, search index).

20. **Data cleanup & management**:
   - `rake data:clean_db` — removes `data/doge.db` 
   - `rake data:clean_api` — deletes generated API JSON files
   - `rake data:clean` — removes both DB and API files
   - `rake data:validate` — validates all YAML: sources, aliases, documents, people, events, questions

21. **Event tracking with git**: `rake generate:changed` uses `scripts/generate_changed.rb` which checks `git diff` for the last 12 weeks to determine recent changes and updates `src/_data/changes.yml`. This powers the "What's Changed?" page.

22. **API path structure**: The API generates: `output/api/index.json`, `output/api/agencies.json`, `output/api/people.json`, plus individual resource files in `output/api/agencies/:id.json`, `output/api/people/:slug.json`, etc.

23. **Console access**: For debugging models outside the build cycle, use `bundle console` with `require_relative 'config/environment'` or the custom setup via `bin/bt` which loads the Bridgetown app with Sequel DB connection. Interactive debugging is possible with Pry.

---

#**Bridgetown Plugins & Generators:**

The site uses Bridgetown's plugin system with `SiteBuilder` subclasses in `plugins/builders/`. These use the `post_write` hook to generate static assets during build:

- `generate_api.rb` — Generates full API in `output/api/` (agencies, people, events, systems, projects, entities, aliases JSON files via `post_write` hook)
- `generate_search_index.rb` — `output/search-index.json` (site search index)
- `generate_month_pages.rb` — Static `/timeline/YYYY/MM/` pages for the monthly timeline
- `generate_name_pages.rb` — Dynamic personal pages at `/people/:slug/` and `/agencies/:slug/`
- `generate_sitemap.rb` — `sitemap.xml` + `robots.txt` (absolute URLs, builder-generated collections, `sitemap: false` front-matter opt-out)
- `tailwind_jit.rb` — Triggers Tailwind CSS JIT compilation by writing a JIT-refresh marker file
- `accessible_code_blocks.rb` — Build-time code block accessibility enhancements

**Enabled Bridgetown Plugins** (via `config/initializers.rb`):
- `bridgetown-seo-tag` — SEO metadata tags in `<head>`
- `streamlined` — Site structure utilities and shared Liquid components
- `bridgetown_sequel` — Database access layer that provides `site.db.dataset`, `Bridgetown::Model`, and ActiveRecord-style query methods

**Computed Data Files** (in `src/_data/` kept in version control):
- `changes.yml` — Weekly changes summary from git history (via `scripts/generate_changed.rb`)
- `month_totals.rb` — Monthly staffing totals computation using `MonthTotals.calculate`
- `page_listing.rb` — Page navigation structure for site
- `site_metadata.rb` — Site metadata and settings
- `timeline.yml` — Timeline navigation data

## Testing

Tests use Minitest (`minitest-reporters`). Run with `bundle exec rake test` (sets `BRIDGEOWN_ENV=test`).

- `test/minitest_helper.rb` — `render_component` helper + `Bridgetown::Test` base; a `before` block sets `Bridgetown::Current.site`
- `test/support/data_scripts.rb` — sandbox harness: copies a script to a temp dir and points it at a throwaway DB, so data-script tests never touch `data/doge.db`
- Component tests live in `test/components/`; data-script tests in `test/`

**Key constraint: the DB is read-only in tests.** `populate_db`/`create_db` are not run in the suite, so there is no `Position.create`/`Position.delete`/`Agency.create`. Test against existing real data instead of creating rows. The `edtf` gem logs informational `parentheses are legacy syntax` warnings during test runs — not failures.

## Recommended Daily Workflow

```bash
# 1. Work on YAML data
vim data/raw_data/agencies/some-agency.yaml

# 2. Validate & fix errors
bundle exec rake data:validate:agencies_yaml
bundle exec rake data:validate:people_yaml

# 3. Populate DB
bundle exec rake data:populate_db

# 4. Build site assets
bundle exec rake generate:csv
bundle exec rake frontend:build

# 5. Preview
bin/bridgetown start
```

For bulk updates:
```bash
# Full rebuild from scratch
bundle exec rake data:rebuild_db
bundle exec rake generate
bin/bridgetown build
```

---

## File Structure Summary

```
data/
├── doge.db                 # SQLite DB (generated)
├── raw_data/              # Source YAML files
│   ├── agencies/          # One YAML per agency
│   ├── people/            # One YAML per person
│   ├── aliases/           # DOGE aliases
│   ├── cases.yaml
│   ├── interagency.yaml
│   ├── systems.yaml
│   ├── publishers.yaml
│   ├── sources.yaml
│   ├── projects.yaml
│   ├── entities.yaml
│   ├── exec_orders.yaml
│   ├── questions.yaml
│   ├── documents.yaml
│   └── schemas/           # JSON schemas for each type
└── scripts/                # Ruby scripts for data processing
    ├── models.rb             # Sequel bootstrapping (DB_PATH + require_all) used by all scripts
    ├── populate_db.rb
    ├── generate_csv_files.rb
    ├── generate_changed.rb
    ├── linkify_db.rb
    ├── validate_*.rb
    └── create_db.rb
models/                     # Sequel models (28 tables in DB)
src/
├── api/                   # Generated API JSON files via post_write hook in `plugins/builders/generate_api.rb`
├── csv/                   # Generated CSV files (from `rake generate:csv`; builds `src/csv/*.csv`)
├── _data/                # Dynamic/Computed data YAML (changes.yml, month_totals.rb, page_listing.rb, timeline.yml)
├── _layouts/              # Liquid/HTML layout templates (.liquid)
├── _components/           # Bridgetown components (atoms/, molecules/, etc.)
└── includes/              # HTML includes and partials
config/
├── bridgetown.config.yml      # Main Bridgetown configuration
├── initializers.rb           # Bridgetown plugin initializer with `bridgetown-seo-tag`, `streamlined`, and `bridgetown_sequel`
├── puma.rb                # Puma server configuration (workers/threads)
└── esbuild.*              # esbuild configuration (esbuild.config.js, esbuild.defaults.js)

bin/
├── bridgetown              # Bridgetown CLI (equivalent to `bundle exec bridgetown`)
├── bt                      # Custom alias for `bundle exec rake` tasks (e.g., `bt regenerate`)
└── bundle                  # Bundler CLI

server/                    # Roda dynamic routing (optional; for server-side-rendered routes)
plugins/builders/          # Bridgetown SiteBuilder subclasses (generate_api.rb, generate_search_index.rb, etc.)

output/                    # Production build output (site, API JSON, assets)
tmp/                       # Build artifacts and caches
```
## JSON Schema Validation

JSON Schema provides structural/type validation of YAML data alongside the custom Ruby validation logic (EDTF parsing, alias resolution, position merging, uniqueness, etc.).

### Schema Files
- Located in `data/schemas/` (41 schemas at time of writing)
- YAML files reference their schema via a `# yaml-language-server: $schema=../../schemas/agency.json` header; the same headers power eglot in the editor
- All schemas use JSON Schema Draft 2020-12, incl. relative `$ref`s resolved by file basename

### Commands
- `bundle exec rake data:validate_schemas` — meta-validates every schema (catches illegal keywords like typos) and validates every YAML file carrying a schema header against it. Wired into `rake data:validate`.
- Implementation: `data/scripts/validate_json_schemas.rb` (uses the `json_schemer` gem; the Ruby 2-era `jsonschema` gem does not work on Ruby 3.4)
- YAML dates unquoted in files are parsed as `Date` by Psych, so the validator normalizes `Date/DateTime` → ISO strings before checking `type: string` fields

### Schema Coverage Notes
- The `name.json` enum of known person names powers both editor autocomplete and enum validation. It must be updated when a new person is added to `data/raw_data/people/`, or validation and autocomplete go stale.
- Files without a schema header (`change_log.yaml`, `documents.yaml`, `tracks.yaml`) are skipped, and reported as skipped by the validator.
- `validate_schemas` passes on current data as of 2026-12-27 (keith-sonderling `end_date_truth` and marcus-thornton `from_truth` provenance gaps were filled by the maintainer).

### Data/Schema Divergences Found & Resolved (Dec 2026)
- `roundups.yaml` uses `Matthew Parkhurst-Session` — normalized to canonical `Matthew Parkhurst` (the hyphenated form only appeared there and in a document filename)
- Alias schemas no longer require `source` for `name` (only `name_truth`); `evidence` carries URLs in practice (13 of 36 named aliases lack a `source` field)
- `themes.yaml`, `theme.json`, `themes-file.json`, and `doge_teams.yaml`/`doge-teams-file.json` removed (replaced by `projects`)
- `person.json` `college_graduation_year`: dead `pattern` keyword (ignored on `type: integer`) replaced with `minimum`/`maximum`

## Terminology
Finally, a note on some government-specific terms that you might encounter in the tables listing details on DOGE staffing:

- **Detail** is the government term for when an employee (or **detailee**) of one agency goes to work at another agency
- **Excepted** means that the person was hired on an expedited and limited authority vs. the standard impartial and slow (aka **competitive**) hiring model. Usually, excepted appointments have limitations of a few years, but they allow for greater flexibility in hiring decisions and processes.
- A **Special Government Employee (SGE)** is someone hired on an extremely short-term basis (less than 180 days), but who, on the other hand,doesn't have to follow the standard government ethics rules.
- The **General Scale (GS)** is a series of 15 different pay levels (each with 10 steps) that standardize government pay for employees; there also is commonly a **locality adjustment** to reflect the cost of living in the employee's area.
- Above the GS scale, there is a **Special Executive Service (SES)** series of levels for limited numbers of high-ranking agency staff.
- Both excepted and SGE roles usually will have a **Not To Exceed (NTE)** date which is the maximum duration a person can be in that role.
- **Schedule C** is another exemption from the normal civil service hiring rules for political staff in policy roles who are subordinate to other appointees like agency heads.
