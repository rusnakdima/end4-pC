# Local MongoDB Task Connection Design

**Status:** approved 2026-12-17 (approach B, pymongo).

## Intent

Let Settings → Tasks & Sync point the MongoDB task backend at the local
`mongod` temporarily, so task flows can be exercised against a real database
without Atlas credentials, and disconnect cleanly afterwards.

## Goals

- A local mode in `scripts/tasks/mongo_tasks_cli.py` using pymongo, selected
  from the existing config file.
- A small dialog on the MongoDB account row (host, port, database, collection)
  with the local defaults prefilled, plus Connect.
- Disconnect removes the config, so the connection is temporary.
- Tests: CLI unit pins, a real-mongod round trip that skips when unavailable,
  and hosted QML coverage of the dialog wiring.

## Non-goals

- Authentication or TLS for local MongoDB.
- Changing the Atlas Data API path or its config keys.
- Redesigning the To Do sidebar panel (separate request).

## Anti-goals

- Breaking existing Atlas configs: a config without `mode`/`host` must keep the
  current behavior, and Atlas-only users must not need pymongo installed.
- Storing credentials in QML.

## Constraints

- The config file stays at `~/.config/hypr/custom/mongo-tasks/config.json`,
  mode 0600, and owns all connection settings.
- The shell invokes the system `python3`; pymongo must be installed for it
  (`sudo pacman -S python-pymongo`, packaged 4.18.2).
- Each CLI call is a fresh process, so a connection persists only through the
  config file; "temporary" means one-click connect and one-click disconnect.

## Approaches

- **A. mongosh transport** - no new dependency but one subprocess per query.
  Rejected by the user.
- **B. pymongo local client** - a real driver, same five client methods as the
  Atlas client. Chosen.

## Design

- **Config:** local mode is
  `{"mode": "local", "host": "127.0.0.1", "port": 27017, "database": "end4pc", "collection": "tasks"}`.
  `is_local_config(config)` is true when `mode == "local"` or `host` is set.
- **CLI:** `login` gains `--host` and `--port` (it already has `--database` and
  `--collection`); a host switches the login to local mode and replaces the
  config file with the local one. `LocalMongoTasksClient` implements
  `list_tasklists`, `list_tasks`, `insert_task`, `patch_task`, `delete_task`
  over pymongo, imported lazily. `client_for_config` picks local versus Atlas;
  validation pings the server. `status` reports connected when the local config
  has host, database, and collection.
- **QML:** `MongoTasks.loginLocal(host, port, database, collection)` enqueues
  `login` with those args; `Todo.loginSecondaryLocal(...)` forwards to it. The
  MongoDB row gains a "Local MongoDB" button (only while disconnected) that
  toggles a dialog with four prefilled fields and Cancel/Connect.
- **Tests:** a new `tests/test_mongo_tasks_local.py`; static pins in
  `tests/test_mongo_tasks_service_pins.py`; dialog coverage in
  `tests/shell-tests/tst_mongo_widget_ui.qml`.
