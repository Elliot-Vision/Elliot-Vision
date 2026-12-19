from __future__ import annotations

import os
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import configure_android_ci


class ConfigureAndroidCiTest(unittest.TestCase):
    def test_installs_chart_alerts_and_protected_job_once(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            main = Path(directory)
            manifest = main / "AndroidManifest.xml"
            manifest.write_text(
                '<manifest xmlns:android="http://schemas.android.com/apk/res/android">\n'
                '    <application android:label="elliott_vision" />\n</manifest>',
                encoding="utf-8",
            )
            package = main / "kotlin/de/elliottvision/elliott_vision"
            package.mkdir(parents=True)
            bridge = package / "ChartAlertActivity.kt"
            bridge.write_text("// Previous Android bridge without news links", encoding="utf-8")
            activity = package / "MainActivity.kt"
            activity.write_text(
                "package de.elliottvision.elliott_vision\n\n"
                "import io.flutter.embedding.android.FlutterActivity\n\n"
                "class MainActivity : FlutterActivity()\n",
                encoding="utf-8",
            )
            with patch.object(configure_android_ci, "MANIFEST", manifest):
                for _ in range(2):
                    configure_android_ci.configure_manifest()
                    configure_android_ci.configure_chart_alerts()
            text = manifest.read_text(encoding="utf-8")
            self.assertEqual(text.count("android.permission.POST_NOTIFICATIONS"), 1)
            self.assertEqual(text.count("android.permission.INTERNET"), 1)
            self.assertEqual(text.count('<service android:name=".QuoteJob"'), 1)
            self.assertEqual(text.count("android.permission.BIND_JOB_SERVICE"), 1)
            self.assertEqual(text.count("android.permission.RECEIVE_BOOT_COMPLETED"), 1)
            self.assertTrue((package / "NewsTranslation.kt").is_file())
            self.assertTrue((package / "QuoteJob.kt").is_file())
            self.assertIn("class MainActivity : ChartAlertActivity()", activity.read_text())
            source = configure_android_ci.ROOT / "tool/android/ChartAlertActivity.kt"
            self.assertEqual(bridge.read_bytes(), source.read_bytes())
            self.assertTrue((main / "res/drawable/ic_chart_alert.xml").is_file())

    def test_fixed_debug_signing_is_idempotent_and_upgrades_existing_config(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            gradle = Path(directory) / "build.gradle.kts"
            gradle.write_text('android {\n    buildTypes {\n        release {\n'
                              '            signingConfig = signingConfigs.getByName("debug")\n'
                              '        }\n    }\n}\n', encoding="utf-8")
            with patch.object(configure_android_ci, "GRADLE", gradle):
                configure_android_ci.configure_gradle()
                first = gradle.read_text(encoding="utf-8")
                self.assertIn(configure_android_ci.DEBUG_SIGNING, first)
                self.assertEqual(first.count("com.google.mlkit:translate:"), 1)
                configure_android_ci.configure_gradle()
                self.assertEqual(first, gradle.read_text(encoding="utf-8"))
                # Simulate a checkout configured before fixed test signing existed.
                gradle.write_text(first.replace(configure_android_ci.DEBUG_SIGNING, ""), encoding="utf-8")
                configure_android_ci.configure_gradle()
                self.assertEqual(first, gradle.read_text(encoding="utf-8"))

    def test_windows_keystore_path_uses_forward_slashes(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            key_properties = Path(directory) / "key.properties"
            environment = {
                "CM_KEYSTORE_PATH": r"C:\Codemagic\elliott-vision.jks",
                "CM_KEYSTORE_PASSWORD": "store-password",
                "CM_KEY_ALIAS": "upload",
                "CM_KEY_PASSWORD": "key-password",
            }
            with (
                patch.object(
                    configure_android_ci,
                    "KEY_PROPERTIES",
                    key_properties,
                ),
                patch.dict(os.environ, environment, clear=False),
            ):
                self.assertTrue(configure_android_ci.write_key_properties())

            self.assertIn(
                "storeFile=C:/Codemagic/elliott-vision.jks",
                key_properties.read_text(encoding="utf-8"),
            )

    def test_incomplete_signing_environment_is_rejected(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            key_properties = Path(directory) / "key.properties"
            environment = {
                "CM_KEYSTORE_PATH": "/tmp/elliott-vision.jks",
                "CM_KEYSTORE_PASSWORD": "store-password",
                "CM_KEY_ALIAS": "",
                "CM_KEY_PASSWORD": "",
            }
            with (
                patch.object(
                    configure_android_ci,
                    "KEY_PROPERTIES",
                    key_properties,
                ),
                patch.dict(os.environ, environment, clear=False),
            ):
                with self.assertRaisesRegex(
                    RuntimeError,
                    "CM_KEY_ALIAS, CM_KEY_PASSWORD",
                ):
                    configure_android_ci.write_key_properties()


if __name__ == "__main__":
    unittest.main()
