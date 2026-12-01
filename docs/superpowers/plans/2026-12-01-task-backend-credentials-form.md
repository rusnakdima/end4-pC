# Task Backend Credentials Form Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add credential-entry dialogs to Settings → Tasks & Sync so Google Tasks and MongoDB can be connected from the UI.

**Architecture:** The existing buttons emit a request that opens a `Popup` credential form. Values travel to the Python CLIs as one JSON line over stdin (`login --stdin`); the CLIs keep owning config files and browser OAuth. The QML services capture stderr so CLI failures become readable errors.

**Tech Stack:** Qt Quick / QML (Quickshell), Python 3 standard-library CLIs, pytest/unittest static pins, hosted Qt Quick tests.

**Spec:** `docs/superpowers/specs/2026-12-01-task-backend-credentials-form-design.md`

## Global Constraints

- QML never stores credentials; secrets never appear in process arguments, CLI JSON snapshots, or logs.
- Config files stay at their existing paths and keep mode `0600`.
- Blank form fields mean "use the credentials already saved on disk" — existing CLI/file-based setup must keep working.
- All user-facing strings use `Translation.tr(...)`.
- Follow existing static pin + hosted Qt Quick test conventions; no new test framework.
- The working tree has unrelated user modifications; stage only files listed in each task's commit step.

## Review Focus

- CLI cannot start from the shell working directory: `status` must print JSON even with no `PYTHONPATH`; pinned by Task 1 subprocess test.
- Blank fields must not overwrite a saved config; pinned by Task 2 and Task 3 tests.
- Failed/partial credentials must not write a config or leak secrets into snapshots; pinned by Task 2 and Task 3 tests.
- Non-JSON stdout (CLI crash) must show stderr text in the UI instead of "Invalid ... CLI output"; pinned by Task 4 static pin + shell test.
- Credential login must still queue a follow-up local-task sync and must not double-sync; pinned by Task 4 shell tests.

---

### Task 1: Make both CLIs importable from any working directory

**Files:**
- Modify: `scripts/tasks/google_tasks_cli.py:1-20`
- Modify: `scripts/tasks/mongo_tasks_cli.py:1-15`
- Test: `tests/test_task_backend_credentials.py`

**Interfaces:**
- Produces: both CLI scripts can be launched by absolute path from any cwd with no `PYTHONPATH`.

- [ ] **Step 1: Write the failing test**

In `tests/test_task_backend_credentials.py`, add a test that runs each CLI as a subprocess with `cwd=tempdir`, an env copy with `PYTHONPATH` removed, and `status --client-file <tmp>/c.json --token-file <tmp>/t.json --mirror-file <tmp>/m.json` (MongoDB uses `--config-file`). Assert return code `0` and that `json.loads(stdout)` contains `"command": "status"`.

- [ ] **Step 2: Run the test to verify it fails**

Run: `python3 -m pytest -q tests/test_task_backend_credentials.py -k importable`
Expected: FAIL — stdout is empty and stderr contains `ModuleNotFoundError: No module named 'scripts'`.

- [ ] **Step 3: Insert the repository root into `sys.path` before the `scripts.tasks.*` imports**

In each script, immediately before the first `from scripts.tasks...` import, add `sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[2]))`. `sys` and `pathlib` are already imported in both files.

- [ ] **Step 4: Run the test to verify it passes**

Run: `python3 -m pytest -q tests/test_task_backend_credentials.py -k importable`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add scripts/tasks/google_tasks_cli.py scripts/tasks/mongo_tasks_cli.py tests/test_task_backend_credentials.py
git commit -m "fix(tasks): make task CLIs importable from the shell working directory"
```

---

### Task 2: Google CLI accepts credentials over stdin

**Files:**
- Modify: `scripts/tasks/google_tasks_cli.py:338-386,592-621`
- Test: `tests/test_task_backend_credentials.py`

**Interfaces:**
- Produces:
  - `save_client(path, client_id, client_secret) -> None` — writes `{"installed": {"client_id": ..., "client_secret": ...}}` with mode `0600`.
  - `apply_stdin_client(args) -> None` — reads one JSON line with keys `clientId`, `clientSecret`; blank/omitted values keep the current on-disk client file; raises `ValueError` when only one of the two is supplied.
  - `google_tasks_cli.py login --stdin` reads the JSON line at the start of `command_login`, then runs the unchanged browser OAuth flow.

- [ ] **Step 1: Write the failing tests**

Add to `tests/test_task_backend_credentials.py`:
- `test_save_client_writes_installed_shape_mode_0600`: call `save_client(tmp/client.json, "id", "secret")`; assert parsed file equals `{"installed": {"client_id": "id", "client_secret": "secret"}}` and `stat().st_mode & 0o777 == 0o600`.
- `test_apply_stdin_client_preserves_existing_when_blank`: seed `client.json` with `save_client`, monkeypatch `sys.stdin` with a line containing empty strings, call `apply_stdin_client(argparse.Namespace(client_file=path))`, assert file bytes unchanged.
- `test_apply_stdin_client_rejects_partial_credentials`: one field blank, other non-blank; assert `ValueError`.
- `test_apply_stdin_client_writes_both_fields`: both provided; assert file contains the new values with mode `0600`.
- `test_google_login_stdin_snapshot_has_no_secrets`: monkeypatch `cli.token_transport` to return `{"access_token": "a"}`, `cli.webbrowser.open` to a no-op, and `cli.HTTPServer` with a stub that yields a callback holding `{"done": True, "code": "c", "state": <matching>, "error": ""}`; run `command_login` with `--stdin` args and stdin JSON; assert return `0` and that `json.dumps(snapshot)` does not contain the secret string.

Load the CLI module in the test the same way `tests/test_google_tasks_oauth.py` does (via `importlib.util.spec_from_file_location`), so its package imports resolve.

- [ ] **Step 2: Run the tests to verify they fail**

Run: `python3 -m pytest -q tests/test_task_backend_credentials.py -k google_stdin`
Expected: FAIL — `save_client` and `apply_stdin_client` do not exist.

- [ ] **Step 3: Implement the two helpers and wire `login --stdin`**

Add `save_client` and `apply_stdin_client` next to `load_client`. Call `apply_stdin_client(args)` at the very start of `command_login`, printing a failure snapshot (`ok=False`, error message) and returning `1` if it raises. Add `--stdin` (`dest="stdin"`, `action="store_true"`) to the `login` subparser in `build_parser`. Do not add credential values to `args` or to any snapshot.

- [ ] **Step 4: Run the tests to verify they pass**

Run: `python3 -m pytest -q tests/test_task_backend_credentials.py -k google_stdin`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add scripts/tasks/google_tasks_cli.py tests/test_task_backend_credentials.py
git commit -m "feat(tasks): accept Google client credentials over stdin"
```

---

### Task 3: MongoDB CLI accepts credentials over stdin

**Files:**
- Modify: `scripts/tasks/mongo_tasks_cli.py:111-135,388-420`
- Test: `tests/test_task_backend_credentials.py`

**Interfaces:**
- Produces:
  - `apply_stdin_login_args(args) -> None` — reads one JSON line with keys `apiKey`, `appId`, `dataSource`, `database`, `collection`; assigns only non-empty values onto `args.api_key`, `args.app_id`, etc.
  - `mongo_tasks_cli.py login --stdin` applies that mapping before the existing `command_login` config merge, validation, save, and mirror sync.

- [ ] **Step 1: Write the failing tests**

Add to `tests/test_task_backend_credentials.py`:
- `test_mongo_apply_stdin_login_args_maps_keys`: feed JSON with camelCase keys into `sys.stdin`, call with a namespace whose fields are empty; assert snake_case attributes populated.
- `test_mongo_apply_stdin_login_args_ignores_blanks`: seed namespace with existing values, feed blank JSON; assert values unchanged.
- `test_mongo_login_stdin_saves_config_and_hides_api_key`: monkeypatch `cli.validate_connection` to `(True, "")`, `cli.MongoTasksClient` and `Mirror.sync` to no-ops; call `command_login` with a namespace containing `stdin=True`, `config_file=<tmp>/config.json`, `mirror_file=<tmp>/mirror.json`; assert return `0`, config file mode `0600`, stored `api_key`, and that the printed snapshot contains neither the key name `api_key` nor the secret value.

- [ ] **Step 2: Run the tests to verify they fail**

Run: `python3 -m pytest -q tests/test_task_backend_credentials.py -k mongo_stdin`
Expected: FAIL — `apply_stdin_login_args` does not exist and `login` has no `--stdin`.

- [ ] **Step 3: Implement the mapping and wire `login --stdin`**

Add `apply_stdin_login_args(args)` near `command_login`. In `main()`, after `parse_args`, call it when `args.command == "login" and args.stdin`, printing a failure snapshot and returning `1` if it raises. Add `--stdin` to the `login` subparser. Keep `command_login`'s existing validation/save flow and its `safe_args` filtering unchanged.

- [ ] **Step 4: Run the tests to verify they pass**

Run: `python3 -m pytest -q tests/test_task_backend_credentials.py -k mongo_stdin`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add scripts/tasks/mongo_tasks_cli.py tests/test_task_backend_credentials.py
git commit -m "feat(tasks): accept MongoDB credentials over stdin"
```

---

### Task 4: QML services submit credentials and report stderr

**Files:**
- Modify: `services/GoogleTasks.qml:45-115,121-124,165-171`
- Modify: `services/MongoTasks.qml:42-111,117-120,160-166`
- Modify: `tests/test_google_tasks_service_pins.py`
- Modify: `tests/test_mongo_tasks_service_pins.py`
- Modify: `tests/fixtures/google_tasks_fake_cli.py`
- Modify: `tests/fixtures/mongo_tasks_fake_cli.py`
- Modify: `tests/shell-tests/tst_google_tasks_service.qml`
- Modify: `tests/shell-tests/tst_mongo_tasks_service.qml`

**Interfaces:**
- Consumes: both CLIs support `login --stdin` with the JSON key sets from Tasks 2 and 3.
- Produces:
  - `GoogleTasks.loginWithCredentials(clientId, clientSecret)` and `MongoTasks.loginWithCredentials(apiKey, appId, dataSource, database, collection)`; all-blank input delegates to the existing `login()`.
  - `applyOutput(text, exitCode, stderrText)` in both services (third argument optional, default `""`).
  - `lastCommand`/`lastArgs` record `login` for credential logins; follow-up sync still runs.

- [ ] **Step 1: Write the failing static pins and shell tests**

Static pins: assert each service source contains `loginWithCredentials(`, `login", "--stdin"`, `stderr: StdioCollector`, and `applyOutput(text, code,`.

Hosted Qt Quick tests: in each service test file, add a case calling `loginWithCredentials` with sentinel values, waiting for idle, then asserting `lastCommand == "login"`, `executionCount` increased by 2 (login + follow-up sync), and `error == ""`. Update both fake CLI fixtures to accept a trailing `--stdin`, consume one stdin line without echoing it, and report `connected: true` for `login` (they already report connected for all commands).

- [ ] **Step 2: Run the tests to verify they fail**

Run: `python3 -m pytest -q tests/test_google_tasks_service_pins.py tests/test_mongo_tasks_service_pins.py` and run the two hosted Qt Quick test files using the repository's shell-test runner (`tests/shell-tests/shell.qml`, same invocation the other `tst_*.qml` files use).
Expected: FAIL — `loginWithCredentials` is not defined.

- [ ] **Step 3: Extend both services**

In each service:
- Extend `enqueue(command, args, record, followup, payload)` to store an optional `payload` and, in `pump()`, route entries with a payload to a new `credentialProc` instead of `taskProc`.
- Add `credentialProc` with the same global flags as `taskProc`, command ending in `login --stdin`, `stdinEnabled` handling and `onRunningChanged` writing `root.credentialPayload + "\n"` then disabling stdin, mirroring `services/Vnc.qml:205-225`.
- Add `stderr: StdioCollector` to both `taskProc` and `credentialProc`; pass trimmed stderr text as the third argument of `applyOutput`.
- In `applyOutput`, use stderr text as the error when stdout is not JSON, and append it when a non-zero exit code arrives with an empty error; keep the generic message as fallback.
- Add `loginWithCredentials(...)` building the JSON payload with the exact key names from Tasks 2 and 3; delegate to `login()` when every argument is blank.

- [ ] **Step 4: Run the tests to verify they pass**

Run the same four test files from Step 2.
Expected: PASS, including the existing login follow-up and no-double-sync cases.

- [ ] **Step 5: Commit**

```bash
git add services/GoogleTasks.qml services/MongoTasks.qml tests/test_google_tasks_service_pins.py tests/test_mongo_tasks_service_pins.py tests/fixtures/google_tasks_fake_cli.py tests/fixtures/mongo_tasks_fake_cli.py tests/shell-tests/tst_google_tasks_service.qml tests/shell-tests/tst_mongo_tasks_service.qml
git commit -m "feat(tasks): route credential login through QML services with stderr reporting"
```

---

### Task 5: Credentials dialog wired to the settings rows

**Files:**
- Create: `modules/ii/settings/pages/TaskCredentialsDialog.qml`
- Modify: `modules/ii/sidebarRight/todo/GoogleTasksAccountRow.qml:8-52`
- Modify: `modules/ii/sidebarRight/todo/MongoTasksAccountRow.qml:8-53`
- Modify: `modules/ii/settings/pages/TasksConfig.qml:8-30,50-87`
- Modify: `tests/test_todo_widget_wiring.py`
- Modify: `tests/test_mongo_widget_wiring.py`
- Modify: `tests/test_tasks_settings_page.py`
- Modify: `tests/shell-tests/tst_tasks_settings_page.qml`

**Interfaces:**
- Consumes: `GoogleTasks.loginWithCredentials(clientId, clientSecret)` and `MongoTasks.loginWithCredentials(apiKey, appId, dataSource, database, collection)`.
- Produces:
  - `TaskCredentialsDialog`: `Popup` with `openWith(values)`, `signal submitted(var values)`, `property string errorMessage`, `readonly property var fieldItems`.
  - Both account rows: `signal requestCredentials()` emitted by the login/connect button when disconnected.
  - `TasksConfig` aliases `googleCredentialsDialogItem` and `mongoCredentialsDialogItem`.

- [ ] **Step 1: Write the failing static pins and shell test**

Static pins:
- `tests/test_todo_widget_wiring.py`: assert the Google row contains `signal requestCredentials()` and `googleTasksLoginButton`, and that its button handler emits `requestCredentials()`; assert the row still uses `Todo.logoutRemote()` for sign-out.
- `tests/test_mongo_widget_wiring.py`: same for `mongoTasksConnectButton`, `requestCredentials()`, and `Todo.logoutSecondary()`.
- `tests/test_tasks_settings_page.py`: assert `TasksConfig.qml` contains `TaskCredentialsDialog {`, `onRequestCredentials:`, and `loginWithCredentials(`.

Hosted shell test: force `GoogleTasks.connected = false` first (the fake CLI reports connected on `status`), then call `testCase.page.googleTasksAccountRowItem.googleTasksLoginButtonItem.clicked()`, verify `testCase.page.googleCredentialsDialogItem.visible === true`, and that submitting via the exposed field items sets `GoogleTasks.lastCommand == "login"`. Force `MongoTasks.connected = false` and repeat for MongoDB with five fields.

- [ ] **Step 2: Run the tests to verify they fail**

Run: `python3 -m pytest -q tests/test_todo_widget_wiring.py tests/test_mongo_widget_wiring.py tests/test_tasks_settings_page.py` plus `tests/shell-tests/tst_tasks_settings_page.qml`.
Expected: FAIL — signals, dialog, and aliases do not exist.

- [ ] **Step 3: Build the dialog component**

Create `TaskCredentialsDialog.qml` as a modal `Popup` parented to `Overlay.overlay`, centered, using `MaterialTextField` in a `Repeater` over a field model of `{ key, label, placeholder, secret }`. `openWith(values)` resets every field to the matching value (or empty), stores the values map, and opens. `submitted(values)` is emitted by the submit button with a `{ key: text }` map. Bind `errorMessage` into a visible `StyledText` and give each field an `objectName` of `"credentialField-" + key`. Cancel closes without submitting.

Google field model: `clientId` ("Client ID"), `clientSecret` ("Client secret", secret). MongoDB field model: `apiKey` ("API key", secret), `appId` ("App ID"), `dataSource` ("Data source"), `database` ("Database"), `collection` ("Collection"). `openWith` takes a value from the supplied map when present, otherwise uses `end4pc` for `database` and `tasks` for `collection`, and empty string for the rest. Add a short hint about where to get Google credentials and that blank fields keep saved values.

- [ ] **Step 4: Wire rows and settings page**

Have each row's login/connect button emit `requestCredentials()` when disconnected and keep its existing sign-out call when connected. In `TasksConfig.qml`, instantiate two dialogs, expose them as readonly aliases, connect `onRequestCredentials` to `openWith({})`, and connect `submitted` to the matching service `loginWithCredentials(...)` call with values read by key. Bind each dialog's `errorMessage` to the matching service `error` property while open.

- [ ] **Step 5: Run the tests to verify they pass**

Run the same commands from Step 2.
Expected: PASS, with existing import/status cases unaffected.

- [ ] **Step 6: Commit**

```bash
git add modules/ii/settings/pages/TaskCredentialsDialog.qml modules/ii/sidebarRight/todo/GoogleTasksAccountRow.qml modules/ii/sidebarRight/todo/MongoTasksAccountRow.qml modules/ii/settings/pages/TasksConfig.qml tests/test_todo_widget_wiring.py tests/test_mongo_widget_wiring.py tests/test_tasks_settings_page.py tests/shell-tests/tst_tasks_settings_page.qml
git commit -m "feat(tasks): add credential dialogs to Tasks & Sync settings"
```

---

### Task 6: Documentation and full verification

**Files:**
- Modify: `docs/google-tasks.md:33-49`
- Modify: `docs/mongodb-tasks.md:35-53`
- Test: all tests from Tasks 1–5

**Interfaces:**
- Consumes: all interfaces from Tasks 1–5.

- [ ] **Step 1: Update docs**

In both docs, replace/expand the "Connect in Settings" step to describe the dialog: click the button, enter the same field names the form uses, and submit; mention that blank fields keep stored values and that the CLI/file workflow still works. Keep the existing CLI command examples.

- [ ] **Step 2: Run the whole Python test suite**

Run: `python3 -m pytest -q tests`
Expected: all tests PASS.

- [ ] **Step 3: Run the hosted Qt Quick task tests**

Run the shell-test runner for `tst_google_tasks_service.qml`, `tst_mongo_tasks_service.qml`, and `tst_tasks_settings_page.qml`.
Expected: all cases PASS.

- [ ] **Step 4: Commit**

```bash
git add docs/google-tasks.md docs/mongodb-tasks.md
git commit -m "docs(tasks): document credential dialogs in Tasks & Sync"
```
