import importlib.util
import json
import plistlib
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
MODULE_PATH = ROOT / "Scripts/release/release.py"
SPEC = importlib.util.spec_from_file_location("dial_release", MODULE_PATH)
release = importlib.util.module_from_spec(SPEC)
sys.modules[SPEC.name] = release
assert SPEC.loader is not None
SPEC.loader.exec_module(release)


class ReleasePlanTests(unittest.TestCase):
    def test_each_tag_maps_to_a_unique_product_and_asset(self):
        expected = {
            "v1.2.3": ("dial", "Dial-1.2.3.zip"),
            "phonebook-v1.2.3": ("phonebook", "The-Phonebook-1.2.3.zip"),
            "krita-v1.2.3": ("krita", "Dial-Krita-Adapter-1.2.3.zip"),
            "resolve-v1.2.3": ("resolve", "Dial-Resolve-Adapter-1.2.3.zip"),
        }
        for tag, values in expected.items():
            with self.subTest(tag=tag):
                plan = release.plan_for_tag(tag)
                self.assertEqual((plan["key"], plan["filename"]), values)
                self.assertTrue(plan["download_url"].endswith(f"/{tag}/{values[1]}"))

    def test_prerelease_and_ambiguous_tags_are_rejected(self):
        for tag in ("v1.2.3-beta.1", "v1.2", "krita-v01.2.3", "other-v1.2.3", "phonebook-v1.2.3+4"):
            with self.subTest(tag=tag), self.assertRaises(ValueError):
                release.plan_for_tag(tag)

    def test_adapter_catalog_patch_uses_safe_filename(self):
        plan = release.plan_for_product("krita", "2.4.6")
        patch = release.catalog(plan)["catalogPatch"]
        self.assertEqual(patch["id"], "d.iota.Dial.KritaAdapter")
        self.assertEqual(patch["release"], {"version": "2.4.6", "asset": "Dial-Krita-Adapter-2.4.6.zip"})

    def test_checked_in_configs_are_isolated(self):
        release.verify_configs(ROOT)

    def test_dry_run_never_invokes_build_tools(self):
        with tempfile.TemporaryDirectory() as temporary:
            output = Path(temporary) / "uncreated-output"
            result = subprocess.run(
                [str(ROOT / "Scripts/release/build-product.sh"), "phonebook", "1.2.3", str(output), "--dry-run"],
                cwd=ROOT,
                check=True,
                capture_output=True,
                text=True,
            )
            self.assertIn("xcodebuild", result.stdout)
            self.assertIn("notarytool", result.stdout)
            self.assertFalse(output.exists())


class ArtifactPolicyTests(unittest.TestCase):
    def test_app_identity_must_match(self):
        with tempfile.TemporaryDirectory() as temporary:
            app = Path(temporary) / "Dial.app"
            info = app / "Contents/Info.plist"
            info.parent.mkdir(parents=True)
            with info.open("wb") as output:
                plistlib.dump({"CFBundleIdentifier": "d.iota.Dial", "CFBundleShortVersionString": "1.2.3"}, output)
            release.verify_app(app, "d.iota.Dial", "1.2.3")
            with self.assertRaises(ValueError):
                release.verify_app(app, "d.iota.Dial.KritaAdapter", "1.2.3")

    def test_first_release_upgrades_development_build(self):
        plan = release.plan_for_product("dial", "0.1.0")
        self.assertGreater(int(plan["build"].split(".")[0]), 1)
        with tempfile.TemporaryDirectory() as temporary:
            appcast = Path(temporary) / "appcast.xml"
            appcast.write_text(self._feed(plan, plan["filename"]), encoding="utf-8")
            release.verify_appcast(appcast, plan)

    def test_signed_feed_rejects_another_products_enclosure(self):
        plan = release.plan_for_product("krita", "1.2.3")
        xml = self._feed(plan, "Dial-Resolve-Adapter-1.2.3.zip")
        with tempfile.TemporaryDirectory() as temporary:
            appcast = Path(temporary) / "appcast.xml"
            appcast.write_text(xml, encoding="utf-8")
            with self.assertRaises(ValueError):
                release.verify_appcast(appcast, plan)

    @staticmethod
    def _feed(plan, filename):
        prefix = plan["download_url"].rsplit("/", 1)[0]
        return f'''<?xml version="1.0"?>
<rss xmlns:sparkle="{release.SPARKLE_NS}" version="2.0"><channel><item>
<sparkle:version>{plan["build"]}</sparkle:version>
<sparkle:shortVersionString>{plan["version"]}</sparkle:shortVersionString>
<enclosure url="{prefix}/{filename}" sparkle:edSignature="signature" length="1" type="application/octet-stream"/>
</item></channel></rss><!-- sparkle-signatures: signed -->'''


if __name__ == "__main__":
    unittest.main()
