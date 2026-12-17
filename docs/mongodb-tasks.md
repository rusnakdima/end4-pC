# MongoDB task sync

The Tasks widget can use MongoDB as a secondary task store. Google Tasks
remains the primary backend when it is connected; MongoDB is used when Google
Tasks is unavailable; the local JSON file remains the default source of truth
when neither backend is connected.

This bridge follows the same pattern as Google Tasks: QML never stores
credentials. A small Python CLI owns connection validation and Atlas Data API
calls. The CLI uses only the Python standard library unless local MongoDB mode is used, which needs `pymongo`.

Backend setup lives in **Settings > Tasks & Sync** (System group). The Tasks
widget itself only shows tasks, a read-only connection badge, and a
**Manage sync in Settings** button that opens that page. Connection, sync,
list selection, and import controls are no longer in the widget.

## 1. MongoDB Atlas setup

1. Create or select a MongoDB Atlas project.
2. Create an Atlas cluster and a database, for example `end4pc`.
3. Create an App Services app for the cluster.
4. Enable the **Data API** for that app.
5. Create a database user or API key with read and write access to the task
   collection, for example `tasks`.
6. Note the app ID, data source name, database name, collection name, and
   API key.

The Data API endpoint used by the CLI is:

```text
https://data.mongodb-api.com/app/<app-id>/endpoint/data/v1/action/<action>
```

## 2. Connect in Settings

Open **Settings > Tasks & Sync** and click **Connect MongoDB**. Enter or save
the Atlas settings through the CLI:

```bash
python3 scripts/tasks/mongo_tasks_cli.py login \
  --api-key "$MONGO_API_KEY" \
  --app-id "$MONGO_APP_ID" \
  --data-source "$MONGO_DATA_SOURCE" \
  --database end4pc \
  --collection tasks
```

The CLI validates the connection before saving. Settings are stored at:

```text
~/.config/hypr/custom/mongo-tasks/config.json
```

with mode `0600`. The synced mirror is stored at:

```text
$XDG_STATE_HOME/end4-pC/user/mongo-tasks.json
```

(default: `~/.local/state/end4-pC/user/mongo-tasks.json`).

The Settings page then shows the connection status, **Sync now**, and a list
selector. All MongoDB tasks are mapped into the same task shape used by the
widget.

### Connect to a local mongod

For testing, the MongoDB row can point at a local server instead of Atlas.
Install the driver first:

```bash
sudo pacman -S python-pymongo
```

Then open **Settings > Tasks & Sync**, click **Local MongoDB** in the MongoDB
row, keep the defaults (`127.0.0.1`, `27017`, database `end4pc`, collection
`tasks`) or change them, and click **Connect**. The same login is available
from the CLI:

```bash
python3 scripts/tasks/mongo_tasks_cli.py login --host 127.0.0.1 \
  --port 27017 --database end4pc --collection tasks
```

Connecting locally replaces any saved Atlas config with the local one;
**Disconnect** removes it again, so the connection is temporary by design.

## 3. Local JSON is the default

Until a backend is connected, tasks stay in the local JSON file at
`Directories.todoPath` (`$XDG_STATE_HOME/end4-pC/user/todo.json`, by default
`~/.local/state/end4-pC/user/todo.json`). That file is the source of truth for
tasks while no cloud backend is connected; adding, completing, and deleting
tasks in the widget writes to it.

## 4. Backend order

The Todo facade chooses backends in this order:

1. Google Tasks, when connected.
2. MongoDB, when Google Tasks is unavailable and MongoDB is connected.
3. Local JSON, when neither backend is connected.

Automatic mutations are sent only to the active backend. When both Google Tasks
and MongoDB are connected, MongoDB does not receive automatic task mutations,
avoiding duplicate tasks; explicit Sync/Import actions target their own backend.

## 5. Importing local tasks into MongoDB

On the first sync after connecting, the backend service calls the CLI as
`sync --local-todo <path>` (with `<path>` set to `Directories.todoPath`). This
imports the existing local tasks once. Later normal syncs do not import them
again.

For local tasks added *after* that first import, use an explicit re-import:

- In **Settings > Tasks & Sync**, click **Import local tasks now** in the
  MongoDB row (the service call is `MongoTasks.importLocal()`), or
- run the CLI:

  ```bash
  python3 scripts/tasks/mongo_tasks_cli.py import-local --local-todo <path>
  ```

`import-local --local-todo <path>` imports only tasks that have not been seen
before. The mirror records a fingerprint of each imported task in
`localImportedContents`, so repeated syncs and repeated manual imports create
no duplicate tasks. Mirrors created before fingerprints existed backfill them
from their existing cloud snapshot, so upgrading cannot duplicate tasks that
were imported earlier.

## 6. Daily use

- Add, complete, and delete tasks in the widget as usual.
- Changes are queued locally while offline and flushed on the next sync.
- The CLI is called as:

  ```bash
  python3 scripts/tasks/mongo_tasks_cli.py sync
  ```

  Other commands are `status`, `login` (`--host`/`--port` connect to a local
  server), `lists`, `select --list-id ID`, `add --title TEXT`,
  `complete --task-id ID`, `uncomplete --task-id ID`, `delete --task-id ID`,
  `import-local --local-todo <path>`, and `logout`.

## 7. Android

No custom Android app or Android login is part of this theme. MongoDB tasks
are available on Android only through whatever MongoDB client or application
you choose to use with the same Atlas data. The theme does not provide an
Android MongoDB client.

## 8. Sign out

Click the disconnect button in **Settings > Tasks & Sync**, or run:

```bash
python3 scripts/tasks/mongo_tasks_cli.py logout
```

This clears the stored MongoDB settings and returns tasks to the next
available backend, falling back to the local JSON file when no backend is
connected.
