# Task backend credentials form — short design

Date: 2026-12-01

## Intent

In **Settings → Tasks & Sync**, both backends currently show "not connected":
"Sign in with Google" and "Connect MongoDB" fire a CLI `login` with no way to
supply the credentials the CLI needs. The user asked for a form to enter those
credentials so they can log into the services from the UI.

## Goals

- Clicking either login button opens a dialog with the fields that backend needs.
- Submitting the form saves credentials through the existing Python CLI (same
  config paths, mode `0600`) and starts the normal login flow, including the
  Google browser consent step.
- Existing CLI-only setup keeps working: flags and on-disk config remain valid.

## Non-goals

- No changes to task CRUD, sync semantics, backend priority, or the todo widget.
- No credential storage in QML, no secrets in process arguments, no secrets in
  CLI JSON snapshots, and no secrets in logs.

## Constraints and findings

- Google needs a Desktop OAuth client's `client_id` + `client_secret`, currently
  expected at `~/.config/hypr/custom/google-tasks/client.json`.
- MongoDB needs `api_key`, `app_id`, `data_source`, `database`, `collection`.
- The CLI scripts import `scripts.tasks.task_mirror` with no path setup, so
  launching them directly (as the QML services do) crashes with
  `ModuleNotFoundError` and produces "Invalid ... CLI output" in the UI. This
  must be fixed for any credentials form to work.
- QML services already use `Process` with `stdinEnabled` for secrets (see
  `services/Vnc.qml`); the same pattern applies here.

## Approaches considered

1. **Modal dialog opened by the existing buttons** (chosen). Keeps the settings
   page compact; the buttons are already the natural entry point.
2. Inline expandable panel under each row — more visible, but makes the page
   tall and mixes setup with status rows.
3. Separate "Credentials" section at the bottom — most discoverable, but puts
   permanent secret-entry fields on a page mostly used for status.

## Decisions

- Both backends get a dialog, driven by one reusable QML component using
  `WindowDialog` + `MaterialTextField` + existing button styling. Secret fields
  use `echoMode: TextInput.Password`.
- Account rows emit a setup request when their login button is clicked while
  disconnected; the settings page opens the matching dialog. Sign-out/sync/list
  behavior is unchanged.
- Credentials travel from QML to Python as a single JSON line over stdin using
  `login --stdin`:
  - Google writes `client.json` in the `installed` shape before browser OAuth.
  - MongoDB merges into the existing config, validates, then saves it.
  - Blank fields mean "use what is already saved", preserving the existing
    file-based workflow.
- CLI import paths are made robust regardless of working directory.
- QML captures process stderr; a non-JSON stdout now reports stderr instead of
  the generic "Invalid ... CLI output" message.
- Tests and both docs are updated for the dialog flow and the stdin commands.

## Left to the builder

- Exact field labels, placeholders, and hint text; follow existing translation
  conventions (`Translation.tr`).
- Test assertion style; follow the existing static Python pin tests and hosted
  Qt Quick tests (`tests/shell-tests/`).
