# Avatar management: add and remove avatars from the UI

> The avatar lists show every image in the avatar folder, and the only way to
> get rid of one is deleting the file in a file manager. Add a "+" tile and a
> per-avatar remove action that records the removal instead of deleting the
> file, plus a restore action.

**Status**: Done
**Created**: 2026-12-14

## Goal

1. Add: a "+" tile in the avatar lists opens the existing avatar picker.
2. Remove: an "x" on each avatar (hover) records it in `profile.hiddenAvatars`;
   the file stays on disk.
3. Restore: an action clears the record and brings the avatars back.
4. Same behaviour in Settings > Profile, the bar avatar popup and the
   dashboard home block.

## Design

- `profile.hiddenAvatars: list<string>` stores absolute paths. Removal is a
  record, never a file operation (user decision: "record remove NOT remove
  file").
- `modules/common/models/AvatarFolderModel.qml` wraps `FolderListModel` and
  exposes the filtered `avatars` array (`[{ fileName, filePath }]`). Surfaces
  bind `folder` and `hiddenAvatars` to the config and use `modelData`.
- Removing the currently selected avatar clears `avatarPicture`.

## Tasks

- [x] Config schema + default for `profile.hiddenAvatars`
- [x] `AvatarFolderModel`
- [x] Settings > Profile (`Profile.qml`): remove badge, + tile, restore
- [x] Bar popup (`AvatarPopup.qml`): remove badge, restore
- [x] Dashboard home (`DashboardHomePage.qml`): remove badge, + tile
- [x] Hosted test `tst_AvatarFolderModel.qml`
- [x] `qml-compile-check.sh` + hosted suite

## Verification

- `bash tests/qml-compile-check.sh <touched files>` → PASS.
- `QUICKSHELL_TEST_FILES=tst_AvatarFolderModel.qml bash tests/run-shell-tests.sh`
  → 5/5 pass; `tst_AvatarDropArea`, `tst_all_settings`, `tst_config`,
  `tst_config_persist`, `tst_config_layers` pass as well.
- Full hosted suite: 102 files, all pass on the final run (an earlier run had
  the known flaky files failing, none avatar-related).
