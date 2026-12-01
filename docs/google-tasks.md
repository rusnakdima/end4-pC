# Google Tasks sync

The Tasks widget can sync with Google Tasks. The theme never handles OAuth
or stores credentials in QML: a small Python CLI owns the browser login,
token refresh, and Tasks API calls. When connected, Google Tasks is the source
of truth; Android uses the official Google Tasks app with the same account.

Backend setup lives in **Settings > Tasks & Sync** (System group). The Tasks
widget itself only shows tasks, a read-only connection badge, and a
**Manage sync in Settings** button that opens that page. Sign-in, sync,
list selection, and import controls are no longer in the widget.

## 1. Google Cloud setup

1. Open [Google Cloud Console](https://console.cloud.google.com/) and select
   or create a project.
2. Enable the **Google Tasks API** for that project.
3. Configure the OAuth consent screen. If the app is unpublished, add your own
   Google account as a **Test user**.
4. Create an OAuth client ID with application type **Desktop app**.
5. Download the client JSON and save it as:

   ```text
   ~/.config/hypr/custom/google-tasks/client.json
   ```

   Only `installed.client_id` and `installed.client_secret` are used. Keep this
   file private; do not commit it.

The CLI requests only `https://www.googleapis.com/auth/tasks`. It uses
installed-app PKCE (S256) with a loopback redirect and opens the system browser.

## 2. Connect in Settings

Open **Settings > Tasks & Sync** and click **Sign in with Google**.

A browser window opens for Google account consent. After approval, the token
is stored at:

```text
$XDG_STATE_HOME/end4-pC/user/google-tasks-token.json
```

(default: `~/.local/state/end4-pC/user/google-tasks-token.json`) with mode
`0600`. The synced mirror is stored next to it as `google-tasks.json`.

The Settings page then shows the connection status, a **Sync now** button, and
a list selector. All task lists are synced; the selector chooses which list is
shown and where new tasks are added. The first list is selected automatically.

## 3. Local JSON is the default

Until a backend is connected, tasks stay in the local JSON file at
`Directories.todoPath` (`$XDG_STATE_HOME/end4-pC/user/todo.json`, by default
`~/.local/state/end4-pC/user/todo.json`). That file is the source of truth for
tasks while no cloud backend is connected; adding, completing, and deleting
tasks in the widget writes to it.

## 4. Importing local tasks into Google Tasks

On the first sync after connecting, the backend service calls the CLI as
`sync --local-todo <path>` (with `<path>` set to `Directories.todoPath`). This
imports the existing local tasks into the selected list once. Later normal
syncs do not import them again.

For local tasks added *after* that first import, use an explicit re-import:

- In **Settings > Tasks & Sync**, click **Import local tasks now** in the
  Google Tasks row (the service call is `GoogleTasks.importLocal()`), or
- run the CLI:

  ```bash
  python3 scripts/tasks/google_tasks_cli.py import-local --local-todo <path>
  ```

`import-local --local-todo <path>` imports only tasks that have not been seen
before. The mirror records a fingerprint of each imported task in
`localImportedContents`, so repeated syncs and repeated manual imports create
no duplicate tasks. Mirrors created before fingerprints existed backfill them
from their existing cloud snapshot, so upgrading cannot duplicate tasks that
were imported earlier.

## 5. Daily use

- Add, complete, and delete tasks in the widget as usual.
- Changes are queued locally while offline and flushed on the next sync.
- The CLI is called as:

  ```bash
  python3 scripts/tasks/google_tasks_cli.py sync
  ```

  Other commands are `status`, `login`, `lists`, `select --list-id ID`,
  `add --title TEXT`, `complete --task-id ID`, `uncomplete --task-id ID`,
  `delete --task-id ID`, `import-local --local-todo <path>`, and `logout`.

## 6. Android

Install the official Google Tasks app
(`com.google.android.apps.tasks`) and sign in with the same Google account.
Tasks, completion state, and lists synced by the desktop CLI appear there.

No custom Android app or Android login is part of this theme.

## 7. Sign out and revoke

Click the sign-out button in **Settings > Tasks & Sync**, or run:

```bash
python3 scripts/tasks/google_tasks_cli.py logout
```

This revokes the Google token via Google's revoke endpoint, clears the stored
credentials, and returns tasks to local-only mode using the local JSON file.

Live Google login is a manual check: it requires your own Google account and
consent in a browser. Automated tests use a fake CLI and never contact Google.

MongoDB can also be configured as a secondary task backend. See
`docs/mongodb-tasks.md`.
