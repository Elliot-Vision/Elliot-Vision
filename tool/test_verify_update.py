import hashlib
import json
import os
import unittest
from unittest.mock import patch

import firebase_android as fb
import test_firebase_android
from verify_update import verify_identity


class UpdateTests(unittest.TestCase):
    def test_require_ci_config(self):
        fixture = test_firebase_android.FirebaseTest()
        fixture.setUp()
        self.addCleanup(fixture.doCleanups)
        fixture.config.write_text(json.dumps(fixture.doc))
        with patch.dict(os.environ, {"EV_GOOGLE_SERVICES_JSON": ""}):
            with self.assertRaises(ValueError):
                fb.configure(fixture.root, required=True)
        fixture.config.unlink()
        with patch.dict(os.environ, {"EV_GOOGLE_SERVICES_JSON": json.dumps(fixture.doc)}):
            self.assertTrue(fb.configure(fixture.root, required=True))
        self.assertEqual(json.loads((fixture.app / fixture.config.name).read_text()), fixture.doc)

    @patch("verify_update.SIGNER", hashlib.sha256(b"test").hexdigest())
    def test_update_requires_correct_signer_package_and_newer_build(self):
        good = f"package: name='{fb.PACKAGE}' versionCode='1007' versionName='0.7.0'"
        cert = "Signer (SDK 24+)\n-----BEGIN CERTIFICATE-----\r\ndGVzdA==\r\n-----END CERTIFICATE-----"
        verify_identity(good, cert)
        for info, report in [(good.replace("1007", "1006"), cert),
                             (good.replace("0.7.0", "0.6.1"), cert),
                             (good.replace(fb.PACKAGE, "wrong"), cert),
                             (good, cert.replace("dGVzdA==", "ZmFrZQ==")),
                             (good, cert + cert), (good, cert[:-1]), (good, "")]:
            with self.assertRaises(ValueError):
                verify_identity(info, report)
