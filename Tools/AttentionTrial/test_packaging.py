import hashlib
import json
from pathlib import Path
import plistlib
import os
import subprocess
import tempfile
import unittest
import shutil

from verify_bundle import verify

ROOT = Path(__file__).resolve().parents[2]


class PackagingTests(unittest.TestCase):
    def testFreeEntitlementsRemoveOnlyNFC(self):
        free = plistlib.loads((ROOT / "Config/AttentionTrialFree.entitlements").read_bytes())
        for name in ["xDrip/xdrip.entitlements", "xDrip/xdripDebug.entitlements"]:
            standard = plistlib.loads((ROOT / name).read_bytes())
            self.assertIn("com.apple.developer.nfc.readersession.formats", standard)
            del standard["com.apple.developer.nfc.readersession.formats"]
            self.assertEqual(free, standard)
        self.assertTrue(free["com.apple.developer.healthkit"])

    def testFreeConfigPreservesTrialIdentityAndExtensionEntitlements(self):
        config = (ROOT / "Config/AttentionTrialFree.xcconfig").read_text()
        settings = [line for line in config.splitlines() if not line.strip().startswith("//")]
        self.assertIn('#include "AttentionTrial.xcconfig"', settings)
        for kind in ("DEBUG", "RELEASE"):
            self.assertIn(f"XDRIP_ENTITLEMENTS_{kind} = Config/AttentionTrialFree.entitlements", settings)
        self.assertFalse(any(line.startswith("CODE_SIGN_ENTITLEMENTS =") for line in settings))
        self.assertFalse(any(line.startswith("MAIN_APP_BUNDLE_IDENTIFIER =") for line in settings))
        self.assertTrue(any("ATTENTION_TRIAL_FREE" in line for line in settings))

    def testSignedBuildRequiresExplicitTeamBeforeInvokingXcode(self):
        env = dict(os.environ, ATTENTION_TRIAL_VARIANT="free")
        env.pop("ATTENTION_TRIAL_TEAM", None)
        result = subprocess.run(["/bin/bash", "Tools/AttentionTrial/build.sh", "device"],
                                cwd=ROOT, env=env, capture_output=True, text=True)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Set your own development team explicitly", result.stderr)

    def testUnknownVariantFailsBeforeInvokingXcode(self):
        result = subprocess.run(["/bin/bash", "Tools/AttentionTrial/build.sh", "simulator"],
                                cwd=ROOT, env=dict(os.environ, ATTENTION_TRIAL_VARIANT="typo"),
                                capture_output=True, text=True)
        self.assertEqual(result.returncode, 2)
        self.assertIn("must be standard or free", result.stderr)

    def testSnapshotMatchesOriginalEvaluationFingerprints(self):
        package = ROOT / "Packages/AttentionReplay"
        frozen = json.loads((package / "frozen-c-v1.json").read_text())
        expected = {p: h for p, h in frozen["sourceSHA256"].items()
                    if p == "Package.swift" or p.startswith("Sources/")}
        self.assertEqual(set(expected), {"Package.swift"} | {str(p.relative_to(package)) for p in (package / "Sources").rglob("*.swift")})
        for path, digest in expected.items():
            self.assertEqual(hashlib.sha256((package / path).read_bytes()).hexdigest(), digest)

    def testAppDoesNotDependOnSiblingCheckout(self):
        project = (ROOT / "xdrip.xcodeproj/project.pbxproj").read_text()
        self.assertIn('relativePath = "Packages/AttentionReplay";', project)
        self.assertNotIn('../xdripswift/Tools/AttentionReplay', project)

    def testEntitlementsUseBuildSelectedGroups(self):
        files = ["xDrip/xdrip.entitlements", "xDrip/xdripDebug.entitlements",
                 "xDrip Widget Extension.entitlements", "xDrip Watch Complication Extension.entitlements",
                 "xDrip Watch App/xDrip Watch App.entitlements",
                 "xDrip Notification Context Extension/xDrip Notification Context Extension.entitlements"]
        for name in files:
            content = plistlib.loads((ROOT / name).read_bytes())
            groups = content["com.apple.security.application-groups"]
            self.assertIn("$(APP_GROUP_IDENTIFIER)", groups)
            self.assertTrue(set(groups) <= {"$(APP_GROUP_IDENTIFIER)", "$(APP_GROUP_IDENTIFIER_TRIO)"})

    def fixture(self, folder):
        app = Path(folder) / "Trial.app"
        app.mkdir()
        identity = "com.TESTTEAM.xdripswift.attentiontrial"
        main = {"CFBundleIdentifier": identity, "CFBundleDisplayName": "Attention Trial",
                "AppGroupIdentifier": "group." + identity,
                "AppGroupIdentifierTrio": "group." + identity + ".isolated-therapy",
                "DisableLoopShare": "YES", "CFBundleURLTypes": [{"CFBundleURLSchemes": ["xdrip-attention-trial"]}]}
        paths = ["PlugIns/Widget.appex", "PlugIns/Notification.appex", "Watch/Watch.app", "Watch/Watch.app/PlugIns/Complication.appex"]
        for i, relative in enumerate(paths):
            bundle = app / relative
            bundle.mkdir(parents=True)
            (bundle / "Info.plist").write_bytes(plistlib.dumps({"CFBundleIdentifier": identity + ".extension" + str(i), "AppGroupIdentifier": "group." + identity}))
        return app, main

    def testIsolatedMetadataPasses(self):
        with tempfile.TemporaryDirectory() as folder:
            app, main = self.fixture(folder)
            (app / "Info.plist").write_bytes(plistlib.dumps(main))
            verify(app)

    def testCollidingOrUnprotectedMetadataFails(self):
        mutations = [("CFBundleIdentifier", "com.TESTTEAM.xdripswift"),
                     ("AppGroupIdentifier", "group.shared"),
                     ("AppGroupIdentifierTrio", "group.shared.therapy"),
                     ("DisableLoopShare", "NO"),
                     ("CFBundleURLTypes", [{"CFBundleURLSchemes": ["xdripswift"]}])]
        for key, value in mutations:
            with self.subTest(key=key), tempfile.TemporaryDirectory() as folder:
                app, main = self.fixture(folder)
                main[key] = value
                (app / "Info.plist").write_bytes(plistlib.dumps(main))
                with self.assertRaises(AssertionError):
                    verify(app)

    def testExtensionCollisionFails(self):
        with tempfile.TemporaryDirectory() as folder:
            app, main = self.fixture(folder)
            (app / "Info.plist").write_bytes(plistlib.dumps(main))
            (app / "PlugIns/Widget.appex/Info.plist").write_bytes(plistlib.dumps({"CFBundleIdentifier": "com.other.widget"}))
            with self.assertRaises(AssertionError):
                verify(app)

    def testPhoneOnlyRequiresBothIOSExtensionsAndNoWatch(self):
        with tempfile.TemporaryDirectory() as folder:
            app, main = self.fixture(folder)
            (app / "Info.plist").write_bytes(plistlib.dumps(main))
            with self.assertRaises(AssertionError):
                verify(app, phone_only=True)
            shutil.rmtree(app / "Watch")
            verify(app, phone_only=True)
            with self.assertRaises(AssertionError):
                verify(app)
            shutil.rmtree(app / "PlugIns/Widget.appex")
            with self.assertRaises(AssertionError):
                verify(app, phone_only=True)


if __name__ == "__main__":
    unittest.main()
