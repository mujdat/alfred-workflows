import os
import plistlib
import shutil
import stat
import subprocess
import tempfile
import unittest
import zipfile

HERE = os.path.dirname(os.path.abspath(__file__))
TOOL = os.path.join(HERE, "package-workflow")


def git(folder, *arguments):
    subprocess.run(["git", "-C", folder, *arguments], check=True, capture_output=True)


def write(path, text, executable=False):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w") as handle:
        handle.write(text)
    if executable:
        os.chmod(path, os.stat(path).st_mode | stat.S_IXUSR | stat.S_IXGRP | stat.S_IXOTH)


class PackageWorkflow(unittest.TestCase):
    def setUp(self):
        self.repo = tempfile.mkdtemp()
        self.output = os.path.join(self.repo, "dist")
        git(self.repo, "init", "-q")
        git(self.repo, "config", "user.email", "test@example.com")
        git(self.repo, "config", "user.name", "Test")
        os.makedirs(os.path.join(self.repo, "tools"))
        shutil.copy(TOOL, os.path.join(self.repo, "tools", "package-workflow"))

        self.workflow("swifty", "Swifty Thing", build='kit="$kit/alfredkit"\nswiftc Sources/*.swift "$kit"/*.swift\n')
        self.workflow("plain", "Plain", build=None)
        write(os.path.join(self.repo, "workflows", "swifty", "Sources", "main.swift"), "print(1)\n")
        write(os.path.join(self.repo, "workflows", "swifty", "tests", "main.swift"), "print(2)\n")
        write(os.path.join(self.repo, "workflows", "swifty", ".gitignore"), "bin/\n")
        write(os.path.join(self.repo, "alfredkit", "UI.swift"), "let ui = 1\n")
        git(self.repo, "add", "-A")
        git(self.repo, "commit", "-qm", "base")
        write(os.path.join(self.repo, "workflows", "swifty", "bin", "swifty"), "built\n")
        write(os.path.join(self.repo, "workflows", "swifty", "prefs.plist"), "<plist/>\n")

    def tearDown(self):
        shutil.rmtree(self.repo)

    def workflow(self, folder, name, build):
        base = os.path.join(self.repo, "workflows", folder)
        os.makedirs(base, exist_ok=True)
        with open(os.path.join(base, "info.plist"), "wb") as handle:
            plistlib.dump({"name": name, "version": "1.2.3", "bundleid": f"dev.example.{folder}"}, handle)
        if build is not None:
            write(os.path.join(base, "build.sh"), "#!/bin/zsh\n" + build, executable=True)

    def package(self, name, version="1.2.3"):
        return subprocess.run(
            [os.path.join(self.repo, "tools", "package-workflow"), name, version, self.output],
            capture_output=True,
            text=True,
        )

    def contents(self, name):
        with zipfile.ZipFile(os.path.join(self.output, name)) as archive:
            return {entry.filename: entry for entry in archive.infolist()}, archive.read("info.plist")

    def test_packs_tracked_files_without_tests_gitignore_or_build_output(self):
        result = self.package("swifty")
        entries, _ = self.contents("Swifty Thing.alfredworkflow")

        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(sorted(entries), ["Sources/main.swift", "alfredkit/UI.swift", "build.sh", "info.plist"])

    def test_bundles_alfredkit_only_for_a_build_that_uses_it(self):
        self.package("plain")
        entries, _ = self.contents("Plain.alfredworkflow")

        self.assertEqual(sorted(entries), ["info.plist"])

    def test_packs_info_plist_with_its_own_version(self):
        self.package("swifty")
        _, info = self.contents("Swifty Thing.alfredworkflow")

        self.assertEqual(plistlib.loads(info)["version"], "1.2.3")

    def test_refuses_a_version_that_differs_from_info_plist(self):
        result = self.package("swifty", "2.0.1")

        self.assertNotEqual(result.returncode, 0)
        self.assertIn("bump it there first", result.stderr)
        self.assertFalse(os.path.exists(os.path.join(self.output, "Swifty Thing.alfredworkflow")))

    def test_keeps_scripts_executable(self):
        self.package("swifty")
        entries, _ = self.contents("Swifty Thing.alfredworkflow")

        self.assertTrue((entries["build.sh"].external_attr >> 16) & stat.S_IXUSR)
        self.assertFalse((entries["info.plist"].external_attr >> 16) & stat.S_IXUSR)

    def test_packs_the_same_bytes_every_time(self):
        self.package("swifty")
        with open(os.path.join(self.output, "Swifty Thing.alfredworkflow"), "rb") as handle:
            first = handle.read()
        self.package("swifty")
        with open(os.path.join(self.output, "Swifty Thing.alfredworkflow"), "rb") as handle:
            second = handle.read()

        self.assertEqual(first, second)

    def test_rejects_a_version_that_is_not_three_numbers(self):
        result = self.package("swifty", "v1")

        self.assertNotEqual(result.returncode, 0)
        self.assertIn("1.2.3", result.stderr)

    def test_rejects_an_unknown_workflow(self):
        result = self.package("nope")

        self.assertNotEqual(result.returncode, 0)
        self.assertIn("workflows/nope/", result.stderr)


if __name__ == "__main__":
    unittest.main()
