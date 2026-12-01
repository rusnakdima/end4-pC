"""The Tasks & Sync page must be registered as a System settings page."""

import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
REGISTRY = ROOT / "services/SettingsPages.qml"
PAGE = ROOT / "modules/ii/settings/pages/TasksConfig.qml"


class TasksSettingsPageTest(unittest.TestCase):
    def setUp(self):
        self.source = REGISTRY.read_text()

    def task_page_lines(self):
        return [
            line for line in self.source.splitlines()
            if 'id: "tasks"' in line
        ]

    def test_tasks_page_is_registered_once(self):
        self.assertEqual(len(self.task_page_lines()), 1)

    def test_tasks_page_points_at_tasks_config_in_system_group(self):
        lines = self.task_page_lines()
        self.assertTrue(lines, 'no `tasks` page in SettingsPages.qml')
        self.assertIn('file: "TasksConfig.qml"', lines[0])
        self.assertIn('group: "system"', lines[0])

    def test_tasks_config_file_exists(self):
        self.assertTrue(PAGE.is_file(), str(PAGE))

    def test_tasks_config_is_a_content_page_with_a_tasks_and_sync_section(self):
        text = PAGE.read_text()
        self.assertIn("ContentPage {", text)
        self.assertIn('title: Translation.tr("Tasks & Sync")', text)


if __name__ == "__main__":
    unittest.main()
