"""Only public Gradle downloads are cached; signing/build output stays out."""
import pathlib
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]

def job(text, name, following):
    return text.split(f"  {name}:\n", 1)[1].split(f"  {following}:\n", 1)[0]

class GradleCachePolicy(unittest.TestCase):
    def test_exact_key_public_dependency_cache_and_trusted_main_save(self):
        ci = job((ROOT / ".github/workflows/flutter.yml").read_text(), "release-android", "release-linux")
        self.assertIn("uses: actions/cache/restore@v4", ci)
        self.assertIn("uses: actions/cache/save@v4", ci)
        self.assertIn("github.ref == 'refs/heads/main'", ci)
        self.assertIn("~/.gradle/caches/modules-2", ci)
        self.assertIn("~/.gradle/wrapper/dists", ci)
        self.assertNotIn("~/.gradle/gradle.properties", ci)
        self.assertNotIn("restore-keys:", ci)
        self.assertIn("pubspec.lock", ci)

    def test_release_restores_public_downloads_but_never_caches_signing(self):
        release = job((ROOT / ".github/workflows/release.yml").read_text(), "android", "linux")
        self.assertIn("uses: actions/cache/restore@v4", release)
        self.assertNotIn("uses: actions/cache/save@v4", release)
        self.assertIn("~/.gradle/caches/modules-2", release)
        self.assertIn("~/.gradle/wrapper/dists", release)
        self.assertNotIn("~/.gradle/gradle.properties", release)
        self.assertNotIn("restore-keys:", release)
        self.assertLess(release.index("actions/cache/restore@v4"), release.index("Build production-signed APK"))

if __name__ == "__main__":
    unittest.main()
