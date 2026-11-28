# Sidebar Navigation Groups — Short Design

## Intent

You liked the current Settings look and asked for the sidebar to have more real
groups whose sub-items are visible: *"need make more groups with sub item in
nav"*. You chose approach **A** (visible collapsible group blocks) over a flat
list or a registry restructure.

## Goals

- Replace the flat 17-group list in the sidebar with a handful of collapsible
  group blocks.
- Show each block's panes and nested sub-pages immediately on open.
- Keep every pane and child clickable, with a chevron that collapses/expands a
  block.
- Preserve page IDs, deep links, and the existing hosted tests.

## Non-goals

- No restructuring of `services/SettingsPages.qml` or any page/component move.
- No new pages and no changes to the Dashboard or legacy shells.
- No changes to the content pane layout (just fixed separately).

## Constraints

- Page IDs in `SettingsPages.qml` are stable and used by deep links/tests.
- `childrenOf(id)` and `pagesInGroup(group)` sort by `order`.
- The change is sidebar-only: `modules/ii/settings/SettingsSidebarPane.qml`
  plus tests in `tests/shell-tests/tst_unified_settings.qml`.
- Search must still filter rows and surface matching children.

## Approaches

- **A — Group blocks (chosen):** add a sidebar-only mapping from a few visible
  sections to the existing registry groups. Sections and their child rows are
  expanded by default. Chevrons collapse a section or a parent's children.
  Lowest risk: no IDs, registry entries, or content panes move.
- **B — Flat list, parents pre-expanded:** smaller, but still not real groups;
  the nav stays a long undifferentiated list.
- **C — New parent pages in the registry:** would change IDs/routes and risk
  deep-link and hosted-test regressions. Rejected.

## Grouping (sidebar-only mapping)

Registry stays untouched; this mapping lives only in the sidebar:

- **Account** → `profile`
- **Connectivity** → `network` (children: `wifi`, `bluetooth`, `vnc`, `cast`,
  `projection`), `sound`, `notifications`
- **Appearance** → `quick`, `appearance`, `interface`, `displays` (children:
  `hyprland-displays`, `niri-displays`), `menu-bar` (child: `bar`),
  `control-center`
- **Desktop & Dock** → `desktop`, `docklock`
- **System** → `tools`, `general` (child: `hyprland-startup`), `default-apps`,
  `services`, `keyboard` (child: `hyprland-input`), `hyprland-layout`,
  `hyprland-behaviour`, `spotlight` (child: `advanced-paste`),
  `config-backups`
- **About** → `about`

## Behavior

- `expandedSections` starts with every section ID; `expandedGroups` starts with
  every parent ID that has children, so sub-items show on first open.
- Clicking a section header toggles that whole section (chevron
  `expand_more`/`chevron_right`); clicking a parent row's chevron still toggles
  just that parent's children.
- Child rows render under their parent and obey the existing query-aware
  `pageVisible()` filter.
- While searching, sections with no visible rows are hidden; sections with
  matches stay visible and expanded.

## Tests (RED → GREEN)

- Replace `test_sidebar_does_not_show_category_headers` with
  `test_sidebar_group_blocks_show_sub_items_by_default`, asserting section
  headers are visible, at least four blocks exist, `wifi` is visible without
  any click, and toggling the Connectivity section hides it.
- Keep `test_search_filters_nav_items_and_accepts_the_first_result` and the
  geometry tests green.
- Run: `QUICKSHELL_TEST_FILES=tst_unified_settings.qml bash tests/run-shell-tests.sh`
  from `/mnt/Other/THEMES/end4-pC`.

## Left to the builder after approval

1. Write the failing sidebar test above; watch it fail.
2. Implement the section model and default-expanded state in
   `SettingsSidebarPane.qml`; make it pass.
3. Run the targeted hosted suite, python registry tests, and QML compile.
4. Sync changed files to `/home/dmitriy/.config/quickshell/end4-pC`, verify with
   `cmp`, and report exact evidence. Commits remain blocked by root-owned
   `.git/objects`.
