# Local MongoDB Task Connection Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Let the MongoDB task backend connect to the local `mongod` temporarily from Settings → Tasks & Sync.

**Architecture:** The CLI gains a pymongo-backed local client selected by the existing JSON config; the QML service and To Do facade forward a local login, and the MongoDB settings row hosts a small connection dialog. The Atlas path is untouched.

**Tech Stack:** Python 3.14 stdlib + pymongo, QML/Quickshell, hosted QtTest, Python unittest.

**Spec:** `docs/superpowers/specs/2026-12-17-local-mongodb-tasks-connection-design.md`

## Global Constraints

- Config stays at `~/.config/hypr/custom/mongo-tasks/config.json`, mode 0600, and owns all connection settings.
- A config without `mode`/`host` keeps the Atlas behavior; pymongo is imported lazily so Atlas-only users do not need it.
- No credentials in QML.
- Local defaults: `127.0.0.1`, `27017`, database `end4pc`, collection `tasks`.
- `sudo pacman -S python-pymongo` is required for the local path; integration tests skip until it and a local mongod are present.

## Review Focus

- An Atlas config must never be treated as local (a missing `api_key` must not silently switch modes).
- A blank or invalid port must produce a readable CLI error, not a traceback.
- The dialog must only offer local connect while the backend is disconnected.
- pymongo missing must not break `status`, `sync`, or Atlas commands.

---

### Task 1: CLI local connection support

**Files:**
- Modify: `scripts/tasks/mongo_tasks_cli.py`
- Test: `tests/test_mongo_tasks_local.py` (create)

**Interfaces:**
- Consumes: existing `load_config`, `save_config`, `Mirror`, `snapshot`, `mirror_snapshot`.
- Produces: `is_local_config(config) -> bool`, `LocalMongoTasksClient(config)` with `ping`, `list_tasklists`, `list_tasks`, `insert_task`, `patch_task`, `delete_task`; `client_for_config(config, transport=None)`; `login` accepts `--host` and `--port`.

- [ ] **Step 1: Write the failing tests**

In `tests/test_mongo_tasks_local.py`:

```python
import contextlib, io, json, pathlib, socket, sys, tempfile, unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from scripts.tasks import mongo_tasks_cli as cli


def _mongod_reachable():
    try:
        with socket.create_connection(("127.0.0.1", 27017), timeout=0.5):
            return True
    except OSError:
        return False


def _pymongo_available():
    try:
        import pymongo  # noqa: F401
    except ImportError:
        return False
    return True


class LocalConfigTest(unittest.TestCase):
    def test_local_config_is_detected_by_mode_or_host(self):
        self.assertTrue(cli.is_local_config({"mode": "local"}))
        self.assertTrue(cli.is_local_config({"host": "127.0.0.1"}))
        self.assertFalse(cli.is_local_config({"api_key": "k", "app_id": "a"}))

    def test_login_parser_accepts_host_and_port(self):
        args = cli.build_parser().parse_args(
            ["login", "--host", "127.0.0.1", "--port", "27017",
             "--database", "end4pc", "--collection", "tasks"])
        self.assertEqual(args.host, "127.0.0.1")
        self.assertEqual(args.port, "27017")

    def test_status_reports_connected_for_local_config(self):
        with tempfile.TemporaryDirectory() as tmp:
            config = pathlib.Path(tmp) / "config.json"
            config.write_text(json.dumps(
                {"mode": "local", "host": "127.0.0.1", "port": 27017,
                 "database": "end4pc", "collection": "tasks"}))
            args = cli.build_parser().parse_args(
                ["--config-file", str(config), "--mirror-file", str(pathlib.Path(tmp) / "m.json"), "status"])
            out = io.StringIO()
            with contextlib.redirect_stdout(out):
                self.assertEqual(cli.command_status(args), 0)
            self.assertTrue(json.loads(out.getvalue())["connected"])


@unittest.skipUnless(_pymongo_available() and _mongod_reachable(),
                     "needs pymongo and a local mongod on 127.0.0.1:27017")
class LocalMongodRoundtripTest(unittest.TestCase):
    def setUp(self):
        self.client = cli.LocalMongoTasksClient(
            {"mode": "local", "host": "127.0.0.1", "port": 27017,
             "database": "end4pc_test", "collection": "tasks"})
        self.client.collection.delete_many({})

    def tearDown(self):
        self.client.collection.delete_many({})
        self.client.collection.database.client.close()

    def test_roundtrip(self):
        self.client.ping()
        task = self.client.insert_task("mongo", "local task")
        listed = self.client.list_tasks("mongo")
        self.assertEqual([t["title"] for t in listed], ["local task"])
        self.client.patch_task("mongo", task["id"], {"status": "completed"})
        self.assertEqual(self.client.list_tasks("mongo")[0]["status"], "completed")
        self.client.delete_task("mongo", task["id"])
        self.assertEqual(self.client.list_tasks("mongo"), [])
```

- [ ] **Step 2: Run the tests to verify they fail**

Run: `python3 -m unittest tests.test_mongo_tasks_local -v`
Expected: FAIL/ERROR - `is_local_config`, `LocalMongoTasksClient`, and `--host` do not exist.

- [ ] **Step 3: Implement local mode in `scripts/tasks/mongo_tasks_cli.py`**

Add near the constants:

```python
LOCAL_DEFAULTS = {"host": "127.0.0.1", "port": 27017, "database": "end4pc", "collection": "tasks"}


def is_local_config(config):
    return str(config.get("mode", "")).strip().lower() == "local" or bool(
        str(config.get("host", "")).strip()
    )
```

Extract the document mapping shared with `MongoTasksClient.list_tasks`:

```python
def task_from_document(document):
    doc_id = str(document.get("_id", ""))
    return {
        "id": doc_id,
        "title": str(document.get("content", "") or ""),
        "status": "completed" if document.get("done") is True else "needsAction",
        "due": str(document.get("due", "") or ""),
        "notes": str(document.get("notes", "") or ""),
        "etag": doc_id,
    }
```

Add the local client (pymongo imported lazily inside `__init__` so Atlas-only
users never import it; methods mirror `MongoTasksClient`):

```python
class LocalMongoTasksClient:
    def __init__(self, config):
        from pymongo import MongoClient

        host = str(config.get("host") or LOCAL_DEFAULTS["host"])
        port = int(config.get("port") or LOCAL_DEFAULTS["port"])
        database = str(config.get("database") or LOCAL_DEFAULTS["database"])
        collection = str(config.get("collection") or LOCAL_DEFAULTS["collection"])
        self.collection = MongoClient(host, port, serverSelectionTimeoutMS=3000)[database][collection]

    def ping(self):
        self.collection.database.client.admin.command("ping")

    def list_tasklists(self):
        return [{"id": "mongo", "title": "MongoDB tasks"}]

    def list_tasks(self, list_id):
        return [task_from_document(document) for document in self.collection.find({}).limit(1000)]

    def insert_task(self, list_id, title):
        doc_id = uuid.uuid4().hex
        self.collection.insert_one({"_id": doc_id, "content": str(title), "done": False})
        return {"id": doc_id}

    def patch_task(self, list_id, task_id, fields):
        update = {}
        if "status" in fields:
            update["done"] = fields["status"] == "completed"
        if "title" in fields:
            update["content"] = fields["title"]
        if "notes" in fields:
            update["notes"] = fields["notes"]
        if "due" in fields:
            update["due"] = fields["due"]
        self.collection.update_one({"_id": task_id}, {"$set": update})
        return {"id": task_id}

    def delete_task(self, list_id, task_id):
        self.collection.delete_one({"_id": task_id})
        return {}
```

Add the client selector and use it in `build_client`:

```python
def client_for_config(config, transport=None):
    if is_local_config(config):
        return LocalMongoTasksClient(config)
    return MongoTasksClient(config, transport)
```

In `validate_connection`, handle local first:

```python
def validate_connection(config, transport=None):
    if is_local_config(config):
        try:
            LocalMongoTasksClient(config).ping()
        except Exception as error:  # noqa: BLE001 - CLI reports any transport failure
            return False, str(error)
        return True, ""
    ...
```

In `command_login`, before the Atlas branch, build/validate the local config
when a host was given (invalid port -> `ok=False` snapshot and return 1):

```python
    host = str(getattr(args, "host", "") or "").strip()
    if host:
        try:
            port = int(str(getattr(args, "port", "") or LOCAL_DEFAULTS["port"]))
        except ValueError:
            port = 0
        config = {
            "mode": "local",
            "host": host,
            "port": port,
            "database": str(getattr(args, "database", "") or LOCAL_DEFAULTS["database"]).strip(),
            "collection": str(getattr(args, "collection", "") or LOCAL_DEFAULTS["collection"]).strip(),
        }
        ok, error = (False, "invalid port") if port <= 0 else validate_connection(config)
        if not ok:
            safe_args = {key: value for key, value in vars(args).items() if key != "api_key"}
            print_snapshot(snapshot("login", safe_args, ok=False, error=error))
            return 1
        save_config(args.config_file, config)
        mirror = Mirror(args.mirror_file)
        client = client_for_config(config)
        mirror.sync(client)
        safe_args = {key: value for key, value in vars(args).items() if key != "api_key"}
        print_snapshot(mirror_snapshot("login", argparse.Namespace(**safe_args), mirror, {}, connected=True))
        return 0
```

then the existing Atlas body continues unchanged. In `command_status`,
replace the `connected = ...` line with:

```python
    connected = bool(
        str(config.get("host", "")).strip() and str(config.get("database", "")).strip()
        and str(config.get("collection", "")).strip()
    ) if is_local_config(config) else bool(config) and all(
        str(config.get(key, "")).strip()
        for key in ("api_key", "app_id", "data_source", "database", "collection")
    )
```

and add to the login parser:

```python
    login_parser.add_argument("--host", default="")
    login_parser.add_argument("--port", default="")
```

- [ ] **Step 4: Run the tests to verify they pass**

Run: `python3 -m unittest tests.test_mongo_tasks_local -v`
Expected: 3 unit tests pass; the round trip runs when pymongo + mongod exist, otherwise SKIP.

- [ ] **Step 5: Commit**

```bash
git add scripts/tasks/mongo_tasks_cli.py tests/test_mongo_tasks_local.py docs/superpowers/specs/2026-12-17-local-mongodb-tasks-connection-design.md
git commit -m "feat(tasks): connect the MongoDB backend to a local mongod"
```

---

### Task 2: QML local-connect dialog

**Files:**
- Modify: `services/MongoTasks.qml`
- Modify: `services/Todo.qml`
- Modify: `modules/ii/sidebarRight/todo/MongoTasksAccountRow.qml`
- Test: `tests/test_mongo_tasks_service_pins.py`, `tests/shell-tests/tst_mongo_widget_ui.qml`

**Interfaces:**
- Consumes: the CLI `login --host --port --database --collection` from Task 1.
- Produces: `MongoTasks.loginLocal(host, port, database, collection)`, `Todo.loginSecondaryLocal(host, port, database, collection)`, and row aliases `mongoTasksLocalButton`, `mongoTasksLocalDialog`, `mongoTasksLocalHostField`, `mongoTasksLocalPortField`, `mongoTasksLocalDatabaseField`, `mongoTasksLocalCollectionField`, `mongoTasksLocalConnectButton`.

- [ ] **Step 1: Write the failing tests**

Append to `tests/test_mongo_tasks_service_pins.py`:

```python
    def test_service_exposes_local_login_with_connection_args(self):
        text = SERVICE.read_text(encoding="utf-8")
        for needle in (
            "function loginLocal(host, port, database, collection)",
            '"--host", host',
            '"--port", String(port)',
            '"--database", database',
            '"--collection", collection',
        ):
            self.assertIn(needle, text)
```

In `tst_mongo_widget_ui.qml`, add `property var lastLocalArgs: []` and
`function loginLocal(h, p, d, c) { fake.lastLocalArgs = [h, p, d, c] }` to the
fake backend, then:

```qml
    function test_local_button_opens_dialog_and_connects() {
        fakeBackend.connected = false;
        loadWidget();
        compare(widget.mongoTasksLocalButton.visible, true);
        widget.mongoTasksLocalButton.clicked();
        compare(widget.showLocalDialog, true);
        widget.mongoTasksLocalHostField.text = "127.0.0.1";
        widget.mongoTasksLocalPortField.text = "27017";
        widget.mongoTasksLocalDatabaseField.text = "end4pc";
        widget.mongoTasksLocalCollectionField.text = "tasks";
        widget.mongoTasksLocalConnectButton.clicked();
        compare(fakeBackend.lastLocalArgs.join(","), "127.0.0.1,27017,end4pc,tasks");
        compare(widget.showLocalDialog, false);
    }
```

- [ ] **Step 2: Run the tests to verify they fail**

Run: `python3 -m unittest tests.test_mongo_tasks_service_pins -v`
Expected: FAIL - `loginLocal` is missing.
Run: `bash tests/run-shell-tests.sh`
Expected: `tst_mongo_widget_ui` fails - the local button/fields do not exist.

- [ ] **Step 3: Implement the QML wiring**

`services/MongoTasks.qml`, after `login()`:

```qml
    function loginLocal(host, port, database, collection) {
        root.enqueue("login", ["--host", host, "--port", String(port),
            "--database", database, "--collection", collection], true, true);
    }
```

`services/Todo.qml`, after `loginSecondary()`:

```qml
    function loginSecondaryLocal(host, port, database, collection) {
        if (root.secondaryBackend && root.secondaryBackend.loginLocal)
            root.secondaryBackend.loginLocal(host, port, database, collection);
    }
```

`modules/ii/sidebarRight/todo/MongoTasksAccountRow.qml`: add the aliases

```qml
    readonly property var mongoTasksLocalButton: mongoLocalButton
    readonly property var mongoTasksLocalDialog: mongoLocalDialog
    readonly property var mongoTasksLocalHostField: localHostField
    readonly property var mongoTasksLocalPortField: localPortField
    readonly property var mongoTasksLocalDatabaseField: localDatabaseField
    readonly property var mongoTasksLocalCollectionField: localCollectionField
    readonly property var mongoTasksLocalConnectButton: localConnectButton
    property bool showLocalDialog: false
```

a button beside the other Mongo buttons (only while disconnected):

```qml
    RippleButton {
        id: mongoLocalButton
        objectName: "mongoTasksLocalButton"
        Layout.alignment: Qt.AlignVCenter
        visible: !root.mongoConnected
        buttonText: Translation.tr("Local MongoDB")
        onClicked: root.showLocalDialog = true
    }
```

and, as a sibling of the row layout content, an overlay dialog modeled on
`TodoWidget.qml`'s add-task dialog: scrim `Rectangle` + card
`Rectangle { id: mongoLocalDialog; color: Appearance.m3colors.m3surfaceContainerHigh; radius: Appearance.rounding.normal }`
containing a title, four `MaterialTextField`s (host `127.0.0.1`, port `27017`,
database `end4pc`, collection `tasks`), and Cancel/Connect `DialogButton`s.
Connect calls:

```qml
                    Todo.loginSecondaryLocal(
                        localHostField.text.trim(), localPortField.text.trim(),
                        localDatabaseField.text.trim(), localCollectionField.text.trim());
                    root.showLocalDialog = false;
```

- [ ] **Step 4: Run the tests to verify they pass**

Run: `python3 -m unittest tests.test_mongo_tasks_service_pins -v`
Expected: PASS.
Run: `bash tests/run-shell-tests.sh`
Expected: `SHELL_TEST_RESULT ... failed=0`.
Run: `bash tests/qml-compile-check.sh modules/ii/sidebarRight/todo/MongoTasksAccountRow.qml`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add services/MongoTasks.qml services/Todo.qml modules/ii/sidebarRight/todo/MongoTasksAccountRow.qml tests/test_mongo_tasks_service_pins.py tests/shell-tests/tst_mongo_widget_ui.qml
git commit -m "feat(tasks): local MongoDB connect dialog in settings"
```
