import json
import tempfile
import unittest
from pathlib import Path

import firebase_android as fb


class FirebaseTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.app = self.root / "android/app"
        folder = self.app / "src/main/kotlin" / fb.PACKAGE.replace(".", "/")
        folder.mkdir(parents=True)
        self.activity = folder / "ChartAlertActivity.kt"
        self.activity.write_text("super.configureFlutterEngine(flutterEngine)")
        source = self.root / "tool/android"
        source.mkdir(parents=True)
        (source / "CrashReports.kt").write_text("test")
        self.module = self.app / "build.gradle.kts"
        self.settings = self.app.parent / "settings.gradle.kts"
        for path in (self.module, self.settings):
            path.write_text('plugins {\n    id("com.android.application")\n}\n')
        self.module.write_text(self.module.read_text() + f'applicationId = "{fb.PACKAGE}"')
        self.config = self.root / "google-services.json"
        self.doc = {"project_info": {"project_id": fb.PROJECT}, "client": [{
            "client_info": {"android_client_info": {"package_name": fb.PACKAGE},
                            "mobilesdk_app_id": fb.APP},
            "api_key": [{"current_key": "test"}]
        }]}

    def test_optional(self):
        self.assertFalse(fb.configure(self.root))
        self.assertNotIn(fb.MARK, self.module.read_text())

    def test_reject_other_apps(self):
        for field in ("project", "app", "key", "package"):
            doc = json.loads(json.dumps(self.doc))
            client = doc["client"][0]
            if field == "project":
                doc["project_info"]["project_id"] = "other"
            elif field == "app":
                client["client_info"]["mobilesdk_app_id"] = "wrong"
            elif field == "key":
                client["api_key"] = []
            else:
                client["client_info"]["android_client_info"]["package_name"] = "wrong"
            self.config.write_text(json.dumps(doc))
            with self.assertRaises(ValueError):
                fb.configure(self.root)
            self.assertNotIn(fb.MARK, self.settings.read_text())

    def test_repeatable(self):
        self.config.write_text(json.dumps(self.doc))
        for _ in range(2):
            self.assertTrue(fb.configure(self.root))
        self.assertEqual(self.module.read_text().count("firebase-bom"), 1)
        self.assertEqual(self.settings.read_text().count("com.google.firebase.crashlytics"), 1)
        self.assertEqual(self.activity.read_text().count("installCrashReports"), 1)
        self.assertEqual(self.config.read_bytes(), (self.app / self.config.name).read_bytes())
