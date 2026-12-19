#!/usr/bin/env python3
"""Konfiguriert das von Flutter erzeugte Android-Projekt reproduzierbar."""

from __future__ import annotations

import os
import re
import shutil
from pathlib import Path

import firebase_android


ROOT = Path(__file__).resolve().parents[1]
MANIFEST = ROOT / "android/app/src/main/AndroidManifest.xml"
GRADLE = ROOT / "android/app/build.gradle.kts"
KEY_PROPERTIES = ROOT / "android/key.properties"
SIGNING_MARKER = "// ELLIOTT_VISION_SIGNING"
DEBUG_SIGNING = """
        // ELLIOTT_VISION_FIXED_DEBUG_SIGNING
        getByName("debug") {
            if (keystorePropertiesFile.exists()) {
                keyAlias = keystoreProperties["keyAlias"] as String
                keyPassword = keystoreProperties["keyPassword"] as String
                storeFile = file(keystoreProperties["storeFile"] as String)
                storePassword = keystoreProperties["storePassword"] as String
            }
        }
"""


def configure_manifest() -> None:
    text = MANIFEST.read_text(encoding="utf-8")
    text = re.sub(
        r'android:label="[^"]*"',
        'android:label="Elliott Vision"',
        text,
        count=1,
    )
    for name in ("INTERNET", "POST_NOTIFICATIONS", "RECEIVE_BOOT_COMPLETED"):
        permission = f'    <uses-permission android:name="android.permission.{name}" />'
        if f"android.permission.{name}" not in text:
            text = re.sub(r"(<manifest[^>]*>)", rf"\1\n{permission}", text, count=1)
    if 'android:name=".QuoteJob"' not in text:
        text = re.sub(r"(<application\b[^>]*?)\s*/>", r"\1></application>", text, count=1)
        if "</application>" not in text:
            raise RuntimeError("Android-Anwendung fehlt")
        text = text.replace("</application>", (
            '    <service android:name=".QuoteJob" android:exported="true"\n'
            '            android:permission="android.permission.BIND_JOB_SERVICE" />\n'
            '    </application>'), 1)
    MANIFEST.write_text(text, encoding="utf-8")


def configure_chart_alerts() -> None:
    main = MANIFEST.parent
    package = main / "kotlin/de/elliottvision/elliott_vision"
    activity = package / "MainActivity.kt"
    text = activity.read_text(encoding="utf-8")
    original = "class MainActivity : FlutterActivity()"
    configured = "class MainActivity : ChartAlertActivity()"
    if original not in text and configured not in text:
        raise RuntimeError("Die Android-Startaktivität hat eine unbekannte Basisklasse.")
    text = text.replace(original, configured)
    text = text.replace("import io.flutter.embedding.android.FlutterActivity\n\n", "")
    assets = ROOT / "tool/android"
    drawable = main / "res/drawable"
    drawable.mkdir(exist_ok=True, parents=True)
    for filename in ("ChartAlertActivity.kt", "QuoteJob.kt", "NewsTranslation.kt"):
        shutil.copyfile(assets / filename, package / filename)
    shutil.copyfile(assets / "ic_chart_alert.xml", drawable / "ic_chart_alert.xml")
    activity.write_text(text, encoding="utf-8")


def write_key_properties() -> bool:
    names = (
        "CM_KEYSTORE_PATH",
        "CM_KEYSTORE_PASSWORD",
        "CM_KEY_ALIAS",
        "CM_KEY_PASSWORD",
    )
    values = {name: os.environ.get(name, "") for name in names}
    if not any(values.values()):
        if KEY_PROPERTIES.exists():
            KEY_PROPERTIES.unlink()
        return False
    missing = [name for name, value in values.items() if not value]
    if missing:
        raise RuntimeError(
            "Unvollstaendige Codemagic-Signierung: " + ", ".join(missing)
        )
    # Java-Properties behandelt Backslashes als Escape-Zeichen. Ein nativer
    # Windows-Pfad wie ``C:\temp\upload.jks`` wuerde dadurch unter anderem
    # ``\t`` in ein Tab umwandeln und Gradle auf einen falschen Pfad zeigen
    # lassen. Vorwaertsslashe funktionieren sowohl unter Windows als auch in
    # der macOS-/Linux-Umgebung von Codemagic.
    keystore_path = values["CM_KEYSTORE_PATH"].replace("\\", "/")
    KEY_PROPERTIES.write_text(
        "\n".join(
            (
                f"storePassword={values['CM_KEYSTORE_PASSWORD']}",
                f"keyPassword={values['CM_KEY_PASSWORD']}",
                f"keyAlias={values['CM_KEY_ALIAS']}",
                f"storeFile={keystore_path}",
                "",
            )
        ),
        encoding="utf-8",
    )
    return True


def configure_gradle() -> None:
    text = GRADLE.read_text(encoding="utf-8")
    if "// EV_ML_KIT" not in text:
        text += """
// EV_ML_KIT
dependencies {
    implementation("com.google.mlkit:translate:17.0.3")
    implementation("com.google.mlkit:language-id:17.0.6")
}
"""
        GRADLE.write_text(text, encoding="utf-8")
    if SIGNING_MARKER in text:
        if "// ELLIOTT_VISION_FIXED_DEBUG_SIGNING" not in text:
            if "signingConfigs {" not in text:
                raise RuntimeError("Vorhandener signingConfigs-Block fehlt")
            text = text.replace("signingConfigs {", "signingConfigs {" + DEBUG_SIGNING, 1)
            GRADLE.write_text(text, encoding="utf-8")
        return
    imports = "import java.io.FileInputStream\nimport java.util.Properties\n\n"
    if "import java.util.Properties" not in text:
        text = imports + text
    properties = f"""
{SIGNING_MARKER}
val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {{
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}}

"""
    if "val keystoreProperties = Properties()" not in text:
        text = text.replace("android {", properties + "android {", 1)
    signing = """
    signingConfigs {
        create("release") {
            if (keystorePropertiesFile.exists()) {
                keyAlias = keystoreProperties["keyAlias"] as String
                keyPassword = keystoreProperties["keyPassword"] as String
                storeFile = file(keystoreProperties["storeFile"] as String)
                storePassword = keystoreProperties["storePassword"] as String
            }
        }
    }

""".replace("signingConfigs {", "signingConfigs {" + DEBUG_SIGNING, 1)
    if 'create("release")' not in text:
        text, count = re.subn(
            r"(?m)^(\s*)buildTypes\s*\{",
            lambda match: signing + match.group(0),
            text,
            count=1,
        )
        if count != 1:
            raise RuntimeError("buildTypes-Block wurde nicht gefunden")
    old_signing = 'signingConfig = signingConfigs.getByName("debug")'
    new_signing = (
        'signingConfig = if (keystorePropertiesFile.exists()) '
        'signingConfigs.getByName("release") else '
        'signingConfigs.getByName("debug")'
    )
    if old_signing not in text:
        raise RuntimeError("Flutter-Standard-Signaturzeile wurde nicht gefunden")
    text = text.replace(old_signing, new_signing, 1)
    GRADLE.write_text(text, encoding="utf-8")


def main() -> None:
    if not MANIFEST.exists() or not GRADLE.exists():
        raise RuntimeError("Android-Projekt fehlt; zuerst flutter create ausfuehren")
    configure_manifest()
    configure_chart_alerts()
    signed = write_key_properties()
    configure_gradle()
    firebase_android.configure(ROOT, required=os.environ.get("EV_REQUIRE_FIREBASE") == "1")
    mode = "Release-Signierung aktiv" if signed else "Debug-Signierung aktiv"
    print(f"Android-Konfiguration abgeschlossen: {mode}.")


if __name__ == "__main__":
    main()
