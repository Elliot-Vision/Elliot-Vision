"""Check the signed test update against the known 0.6.0 (1004) certificate."""
import base64
import hashlib
import os
from pathlib import Path
import re
import subprocess
import sys
import zipfile

from firebase_android import APP, PACKAGE

SIGNER = "b28250769be6f96ec8fcc93f9c11fba65c29ada512cfe384340d95a19f97f097"


def verify_identity(badging, certificates):
    if not badging.startswith("package: name='" + PACKAGE + "'"):
        raise ValueError("Falsches Android-Paket")
    version = re.search(r"versionCode='(\d+)'", badging)
    if not version or int(version.group(1)) <= 1006:
        raise ValueError("Versionscode zu niedrig")
    if "versionName='0.7.0'" not in badging.splitlines()[0]:
        raise ValueError("Falsche App-Version")
    # Human-readable signer labels differ across Android build-tools versions.
    # Hash the actual DER certificate returned by a successful APK verification.
    blocks = re.findall(r"-----BEGIN CERTIFICATE-----(.*?)-----END CERTIFICATE-----",
                        certificates, re.DOTALL)
    if len(blocks) != 1:
        raise ValueError(f"Genau ein Signaturzertifikat erwartet, gefunden: {len(blocks)}")
    der = base64.b64decode("".join(blocks[0].split()), validate=True)
    if hashlib.sha256(der).hexdigest() != SIGNER:
        raise ValueError("Signatur weicht von Build 1004 ab")


def verify_firebase(apk):
    with zipfile.ZipFile(apk) as archive:
        resources = archive.read("resources.arsc")
        if not any(APP.encode(enc) in resources for enc in ("utf-8", "utf-16le")):
            raise ValueError("Firebase-App-ID fehlt")
        if not any(b"Lcom/google/firebase/crashlytics/FirebaseCrashlytics;" in archive.read(n)
                   for n in archive.namelist() if n.endswith(".dex")):
            raise ValueError("Crashlytics fehlt")


def main(apk):
    sdk = Path(os.environ.get("ANDROID_HOME") or os.environ["ANDROID_SDK_ROOT"])
    windows = os.name == "nt"
    candidates = [p for p in (sdk / "build-tools").iterdir()
                  if re.fullmatch(r"\d+\.\d+\.\d+", p.name)]
    preferred = sdk / "build-tools/36.0.0"
    tools = preferred if preferred in candidates else max(
        candidates, key=lambda p: tuple(map(int, p.name.split("."))))
    print(f"Android Build Tools {tools.name}")
    def run(name, *args):
        return subprocess.check_output([str(tools / name), *args, apk],
                                       encoding="utf-8", errors="replace")
    verify_identity(run("aapt.exe" if windows else "aapt", "dump", "badging"),
                    run("apksigner.bat" if windows else "apksigner", "verify", "--print-certs-pem"))
    verify_firebase(apk)
    print("Paket, Version, Signatur von Build 1004 und Firebase geprüft.")


if __name__ == "__main__":
    main(sys.argv[1])
