"""Optional native Android integration for the generated Flutter template."""

import json
import os
import re
from pathlib import Path

PACKAGE = "de.elliottvision.elliott_vision"
PROJECT = "elliott-vision"
APP = "1:763483567286:android:0b26ca097e6bbe3c6f2217"
PLUGINS = """    id("com.google.gms.google-services") version "4.6.0" apply false
    id("com.google.firebase.crashlytics") version "3.0.8" apply false"""
APPLY = """    id("com.google.gms.google-services")
    id("com.google.firebase.crashlytics")"""
DEPS = """
dependencies {
    implementation(platform("com.google.firebase:firebase-bom:35.3.0"))
    implementation("com.google.firebase:firebase-crashlytics")
}
"""
MARK = "// EV_CRASHLYTICS"


def validate(data: bytes):
    doc = json.loads(data)
    if doc.get("project_info", {}).get("project_id") != PROJECT:
        raise ValueError("Die Konfiguration gehört nicht zum Projekt Elliott Vision.")
    clients = [
        c for c in doc.get("client", [])
        if c.get("client_info", {}).get("android_client_info", {}).get("package_name") == PACKAGE
    ]
    if (len(clients) != 1 or clients[0]["client_info"].get("mobilesdk_app_id") != APP
            or not any(k.get("current_key") for k in clients[0].get("api_key", []))):
        raise ValueError("Android-App oder API-Konfiguration stimmt nicht.")


def add_plugins(text: str, block: str):
    if MARK in text:
        return text
    # Match the top-level Kotlin DSL block, not pluginManagement.
    match = re.search(r"(?m)^plugins\s*\{[ \t]*\n", text)
    if not match:
        raise ValueError("Gradle-Pluginblock fehlt.")
    close = text.find("\n}", match.end())
    if close < 0:
        raise ValueError("Gradle-Pluginblock ist unvollständig.")
    return text[:close] + "\n    " + MARK + "\n" + block + text[close:]


def configure(root: Path, *, required=False):
    android = root / "android"
    app = android / "app"
    config = app / "google-services.json"
    private = root / "google-services.json"
    gradle = app / "build.gradle.kts"
    settings = android / "settings.gradle.kts"
    module = gradle.read_text(encoding="utf-8")
    if required:
        raw = os.environ.get("EV_GOOGLE_SERVICES_JSON", "").strip()
        if not raw:
            raise ValueError("Codemagic: EV_GOOGLE_SERVICES_JSON fehlt.")
        data = raw.encode("utf-8")
    elif private.exists() or config.exists():
        data = (private if private.exists() else config).read_bytes()
    else:
        if MARK in module:
            raise ValueError("Die bereits aktivierte Firebase-Konfiguration fehlt.")
        print("Ohne Firebase – google-services.json fehlt.")
        return False
    validate(data)
    if not re.search(r'applicationId\s*=\s*"' + re.escape(PACKAGE) + '"', module):
        raise ValueError("Android-Paketname stimmt nicht.")
    project = add_plugins(settings.read_text(encoding="utf-8"), PLUGINS)
    if MARK not in module:
        module = add_plugins(module, APPLY) + DEPS
    package = app / "src/main/kotlin" / PACKAGE.replace(".", "/")
    activity = package / "ChartAlertActivity.kt"
    source = activity.read_text(encoding="utf-8")
    marker = "super.configureFlutterEngine(flutterEngine)"
    call = "installCrashReports(flutterEngine.dartExecutor.binaryMessenger)"
    if marker not in source:
        raise ValueError("Android-Startaktivität ist nicht vorbereitet.")
    if call not in source:
        source = source.replace(marker, marker + "\n        " + call, 1)
    bridge = (root / "tool/android/CrashReports.kt").read_bytes()
    settings.write_text(project, encoding="utf-8")
    gradle.write_text(module, encoding="utf-8")
    (package / "CrashReports.kt").write_bytes(bridge)
    activity.write_text(source, encoding="utf-8")
    config.write_bytes(data)
    print("Firebase Crashlytics für Elliott Vision Android konfiguriert.")
    return True
