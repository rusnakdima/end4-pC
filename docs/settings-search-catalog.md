# Settings option catalog

Both search surfaces — the launcher (`services/LauncherSearch.qml`) and the
search field inside Settings (`modules/ii/settings/SettingsSearchPane.qml`) —
now search one authoritative inventory instead of parsing page QML at runtime.

## Layout

- `services/SettingsOptionCatalogData.qml` — generated data. Do not edit by hand.
- `services/SettingsOptionCatalog.qml` — hand-written logic: grouping by page,
  dashboard display-name → page ID mapping, and control resolution.
- `services/SettingsSearchIndex.qml` — ranks pages and catalog entries.
- `modules/common/widgets/SettingInlineControl.qml` — the live switch/spin/
  select/slider shown beside a hit in both search UIs.

An entry has `path`, `label`, `pageId`, `section`, `subsection`, `icon`, `type`,
`controlKey`, `keywords`, `searchTerms`, and optionally `from`, `to`,
`options`. Labels are raw English `Translation.tr()` literals; they are
translated at display time, so no new translation keys are introduced.

Service-backed controls (system appearance, hardware state, actions) may have
an empty `path`; they are still searchable by label and still deep-link.

## Search semantics

Search matches visible words only: the generated `searchTerms` vocabulary
(label + section + subsection + keywords), translated labels/sections, page
name and page-level keywords. `path` and option values are metadata for deep
links and inline controls; they are never searched. The Settings sidebar
renders hits as three levels: page → section → option/keybind. A child page is
labelled `Parent › Child`; a subsection is folded into its section label.

Two more kinds of words are searchable:

- **Categories and sidebar topics.** A page carries its Categories-style
  category (`SettingsPages.categories`), its sidebar topic (mirrored in
  `SettingsSearchIndex.topicByGroup`), its group, summary and keywords as
  page-level vocabulary. Searching `Personalization`, `Connectivity` or
  `network internet` returns that category's/topic's pages — without making
  every option on those pages match the category word.
- **Section (block) titles.** The generator emits a `kind: "section"` entry
  per `ContentSection`/`ContentSubsection` title, so a block such as `Idle`
  is findable by name even when its rows are custom widgets the option walker
  does not label. A section hit ranks above the options inside it, carries no
  inline control, and deep-links to the block itself (`ContentPage.goTo`
  expands it and flashes its title). When an option already carries the same
  label as its block, no section entry is emitted for that block.

## Adding an option

1. Add the control to its settings page as usual, with a `title`/`text` wrapped
   in `Translation.tr("…")` and a `Config.options.<path>` binding in the same
   block.
2. Regenerate and check the diff:

   ```bash
   python3 scripts/generate-settings-option-catalog.py
   python3 scripts/generate-settings-option-catalog.py --check
   ```

3. If the generator picked the wrong label, section or path, add an override
   keyed by `pageId|section|subsection|label` (or `dashboard|<card key>`,
   `all-settings|<section>||<label>`) in
   `scripts/settings-option-catalog-overrides.json` and regenerate.
4. Update `tests/shell-tests/tst_settings_option_catalog.qml` if the new option
   needs a control/search assertion.

CI runs `tests/test_settings_option_catalog.py`, which regenerates the data
file and fails if the committed copy is stale. The dev-time hot reindexing that
the old `FileView` provided is intentionally gone.

## Dashboard

`DashboardSettingsCatalog` cards are indexed too. Their translated `page:`
names map to real `SettingsPages.qml` IDs through `dashboardPageIds` in the
generated data; `Hyprland` cards are routed by option prefix to the six split
Hyprland page IDs. A deep link from search selects the mapped group and scrolls
to the owning section (`DashboardContent.applyPendingTarget` →
`DashboardSettingsPage.openSection`).

## What stays independent

`services/ConfigOptionCatalog.qml` is unchanged: `AllSettingsConfig.qml` uses
its `paths`/`defaults` for the advanced bulk reset, and its own tests pin the
dedup contract. The new catalog consumes it; it does not replace it.
