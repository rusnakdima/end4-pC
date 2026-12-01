"""Shared JSON mirror and offline queue helpers for task bridges."""

import json
import pathlib


class Mirror:
    DEFAULT = {
        "lists": [],
        "currentListId": "",
        "tasks": [],
        "pending": [],
        "localImportDone": False,
        "localImportedContents": [],
    }

    def __init__(self, path):
        self.path = pathlib.Path(path)
        self.data = {
            key: list(value) if isinstance(value, list) else value
            for key, value in self.DEFAULT.items()
        }
        self.load()

    def load(self):
        try:
            with self.path.open("r", encoding="utf-8") as handle:
                loaded = json.load(handle)
        except (OSError, ValueError):
            loaded = {}
        if not isinstance(loaded, dict):
            loaded = {}
        for key, value in self.DEFAULT.items():
            candidate = loaded.get(key, value)
            if isinstance(value, list):
                candidate = list(candidate) if isinstance(candidate, list) else list(value)
            self.data[key] = candidate
        # Mirrors saved before fingerprints existed already did their one-time
        # import. Seed their fingerprints from the known cloud tasks so an
        # explicit forced re-import cannot duplicate those tasks.
        if self.data.get("localImportDone") and not self.data.get("localImportedContents"):
            fingerprints = []
            for task in self.data.get("tasks") or []:
                if not isinstance(task, dict):
                    continue
                content = str(task.get("content", "") or "").strip()
                if content:
                    fingerprints.append(content)
            self.data["localImportedContents"] = fingerprints
        return self.data

    def save(self):
        self.path.parent.mkdir(parents=True, exist_ok=True)
        with self.path.open("w", encoding="utf-8") as handle:
            json.dump(self.data, handle, indent=2, sort_keys=True)
            handle.write("\n")

    def queue(self, op):
        self.data.setdefault("pending", []).append(dict(op))
        self.save()

    def flush(self, client):
        pending = list(self.data.get("pending") or [])
        self.last_flush_error = None
        remaining = []
        for index, op in enumerate(pending):
            try:
                kind = op.get("type")
                if kind == "add":
                    client.insert_task(op.get("listId", ""), op.get("title", ""))
                elif kind == "patch":
                    fields = {
                        key: op[key]
                        for key in ("status", "title", "notes", "due", "etag")
                        if key in op
                    }
                    client.patch_task(
                        op.get("listId", ""), op.get("googleId", ""), fields
                    )
                elif kind == "delete":
                    client.delete_task(op.get("listId", ""), op.get("googleId", ""))
                else:
                    continue
            except Exception as error:
                # Stop at the first failure; that operation and every later
                # one stay queued in their original order.
                self.last_flush_error = error
                remaining = pending[index:]
                break
        self.data["pending"] = remaining
        self.save()
        return remaining

    def import_local_todo(self, path, list_id, force=False):
        if self.data.get("localImportDone") and not force:
            return 0
        try:
            with pathlib.Path(path).open("r", encoding="utf-8") as handle:
                items = json.load(handle)
        except (OSError, ValueError):
            return 0
        if isinstance(items, dict):
            items = items.get("items") or []
        if not isinstance(items, list):
            return 0
        # Fingerprints from earlier imports are the only items skipped. Items
        # repeated inside this file are still imported once per occurrence.
        imported = list(self.data.get("localImportedContents") or [])
        known = {str(value).strip() for value in imported}
        count = 0
        for item in items:
            if not isinstance(item, dict):
                continue
            content = str(item.get("content", "") or "").strip()
            if not content or content in known:
                continue
            self.queue(
                {
                    "type": "add",
                    "listId": list_id,
                    "title": content,
                }
            )
            imported.append(content)
            count += 1
        self.data["localImportedContents"] = imported
        self.data["localImportDone"] = True
        self.save()
        return count

    def sync(self, client):
        remaining = self.flush(client)
        if remaining:
            raise RuntimeError(str(self.last_flush_error or "queued task operation failed"))
        lists = client.list_tasklists()
        tasks = []
        for entry in lists:
            list_id = str(entry.get("id", ""))
            for task in client.list_tasks(list_id):
                tasks.append(
                    {
                        "googleId": str(task.get("id", "")),
                        "listId": list_id,
                        "content": str(task.get("title", "") or ""),
                        "done": task.get("status") == "completed",
                        "due": str(task.get("due", "") or ""),
                        "notes": str(task.get("notes", "") or ""),
                        "etag": str(task.get("etag", "") or ""),
                    }
                )
        list_ids = [str(entry.get("id", "")) for entry in lists]
        current = str(self.data.get("currentListId", "") or "")
        if current not in list_ids:
            current = list_ids[0] if list_ids else ""
        self.data["lists"] = [
            {"id": str(entry.get("id", "")), "title": str(entry.get("title", "") or "")}
            for entry in lists
        ]
        self.data["currentListId"] = current
        self.data["tasks"] = tasks
        self.save()
        return self.data