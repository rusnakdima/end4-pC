# macOS-style Settings Shell — Design

Status: approved by the user on 2026-11-27 (user chose approach B and said "start").

## Intent

Make the QuickShell Settings window navigate like macOS System Settings instead of a three-column Windows/Android-style view, and grow it from ~25 technical pages to a named pane set. Fold the earlier request to "manage configs and device through settings in this theme" into the same redesign as a real pane, not a separate project. Audience: Hyprland/Niri power users of this theme.

## Goals

1. Two-column shell: a fixed-width left sidebar with a search field at the top, a profile card, and a flat, scrolling list of named panes with icons, section dividers and chevrons for drill-down; a single right content pane with a large title and inset grouped cards. Reuse `ContentPage`, `ContentSection`, `ConfigSwitch` and friends — this is navigation and information architecture, not a Material-3-to-Aqua restyle.
2. Add seven panes: Sound, Network, Notifications, Menu Bar, Control Center, Spotlight, Config & Backups. Stretch (not in first scope): Focus.
3. Migrate scattered settings into their new panes so no control appears twice: audio protection from General to Sound, notification timeout/position and unread badge from General/Bar to Notifications, clock/date format and bar indicators from General/Bar to Menu Bar, `sidebar.quickToggles` and `waffles.actionCenter.toggles` to Control Center, launcher/cheatsheet/clipboard to Spotlight.
4. Keep the theme working: page IDs stay stable for deep links; the Dashboard stays a separate window; style density presets keep applying.

## Non-goals

- No panes without backing services: printers, user accounts, passwords, Screen Time, Wallet, Internet Accounts, Family Sharing, Privacy & Security, Siri. Screen Saver folds into Wallpaper.
- No Accessibility pane: there is no text-scale or accessibility config backing; a pane would be a facade.
- No changes to the Dashboard window or its catalog.
- No breaking of the legacy test shells `SettingsContent.qml` and `CategoriesSettingsContent.qml`.

## Constraints and decisions

- `services/SettingsPages.qml` objects keep `id`, `category`, `name`, `icon`, `file`, `component`, `path`. New fields `group`, `order`, `summary`, `parentId` are additive; `category` is retained so `tst_categories_settings.qml` and the legacy shells keep working. `pages.length >= 20` remains true.
- Deep links resolve by page id (`SettingsPages.byId`, `GlobalStates.openSettingsAt`/`IpcHandler.openAt`). Child targets of drill-down rows are registered pages with their own stable IDs, so they are searchable and deep-linkable.
- The shell exposes `focusSearch()`, `pages`, `currentPage`, `showingProfile`, `openPage(id)`, `selectedPageId`, `searchFieldItem`, `contentPaneItem`, `contentLoader`, `minimumContentWidth` for `Settings.qml` and tests. `showingProfile` remains a compatibility property (always false in the new shell).
- `Profile.qml` becomes a registered page (`id: "profile"`); the new shell has no separate profile Loader. The legacy `SettingsContent.qml` keeps its old profile view and its test.
- Control Center configures the quick-toggle tiles that actually exist: `Config.options.sidebar.quickToggles` and `Config.options.waffles.actionCenter.toggles`, plus `Config.options.bar.layouts`/`utilButtons` for the bar itself. The existing `quick` page stays a wallpaper/colors/bar-appearance page.
- Network device management surfaces real controls from existing services (Wi-Fi, Bluetooth, VPN, Hotspot connect/disconnect, audio device selection) and links to `nm-connection-editor` for advanced editing; no new daemon-level editors.
- Config & Backups: backup = timestamped copy of `config.json`; restore = from a backup file or the existing `Presets.importZip`; reset = all options back to the defaults declared in `Config.qml`, with confirmation and an automatic backup; reload = shell restart only if an existing IPC provides it. Backup happens around import/reset, not on every edit. Config writes continue through `Config.qml`'s debounced `FileView`/`JsonAdapter`.
- Compositor-specific pages (Hyprland/Niri) keep their IDs and conditional registration.

## Approaches considered

- A — layout-only reskin of the existing three-column shell. Rejected: keeps five categories and ~25 technical page names, so it looks like macOS without behaving like it; no new panes.
- B — full macOS model, staged shell → panes → migration. Chosen by the user.
- C — style preset hiding the category rail. Rejected: visual trick, no new functionality.

## Build order

1. Registry and groups (`SettingsPages.qml`, search index, Python registry test).
2. Shell rewrite (`UnifiedSettingsContent.qml` and its hosted QML test).
3. New panes, in two batches: (a) Sound, Notifications, Menu Bar; (b) Network, Control Center, Spotlight.
4. Config & Backups service + pane and tests.
5. Migration of settings out of legacy panes, compatibility aliases, full verification.

Each stage leaves the window usable. The exact component names, icon mapping and section labels are left to the builder.
