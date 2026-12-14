import os
import plistlib
import shutil
import subprocess
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
TOOL = os.path.join(HERE, "check-workflows")

GOOD = {
    "name": "Finder Path",
    "bundleid": "dev.mujdat.finder-path",
    "createdby": "Müjdat Korkmaz",
    "webaddress": "https://mujdat.dev",
    "category": "Tools",
    "description": "Copy the frontmost Finder folder as a POSIX path",
    "readme": "Copies the folder path. Details: README.md in this workflow's folder.",
    "version": "1.0.0",
}


class CheckWorkflows(unittest.TestCase):
    def setUp(self):
        self.root = tempfile.mkdtemp()

    def tearDown(self):
        shutil.rmtree(self.root)

    def workflow(self, folder="finder-path", **changes):
        base = os.path.join(self.root, "workflows", folder)
        os.makedirs(base, exist_ok=True)
        info = {**GOOD, **changes}
        info = {key: value for key, value in info.items() if value is not None}
        with open(os.path.join(base, "info.plist"), "wb") as handle:
            plistlib.dump(info, handle)
        with open(os.path.join(base, "README.md"), "w") as handle:
            handle.write("# Finder Path\n")
        return base

    def check(self):
        return subprocess.run([TOOL, self.root], capture_output=True, text=True)

    def test_accepts_a_complete_workflow(self):
        self.workflow()

        result = self.check()

        self.assertEqual(result.returncode, 0, result.stderr)

    def test_requires_the_website(self):
        self.workflow(webaddress="")

        result = self.check()

        self.assertNotEqual(result.returncode, 0)
        self.assertIn("webaddress", result.stderr)

    def test_requires_author_and_category(self):
        self.workflow(createdby=None, category="By me")

        result = self.check()

        self.assertIn("createdby", result.stderr)
        self.assertIn("category", result.stderr)

    def test_requires_a_bundle_id_built_from_the_folder(self):
        self.workflow(bundleid="com.example.finder")

        self.assertIn("bundleid", self.check().stderr)

    def test_requires_the_folder_to_match_the_name(self):
        self.workflow(folder="finderpath", bundleid="dev.mujdat.finderpath")

        self.assertIn("'finder-path'", self.check().stderr)

    def test_requires_a_description(self):
        self.workflow(description="")

        self.assertIn("description is empty", self.check().stderr)

    def test_requires_a_description_that_is_more_than_spaces(self):
        self.workflow(description="   ")

        self.assertIn("description is empty", self.check().stderr)

    def test_requires_the_readme_ending(self):
        self.workflow(readme="Copies the folder path.")

        self.assertIn("readme must end", self.check().stderr)

    def test_requires_a_version_of_three_numbers(self):
        self.workflow(version=None)
        self.assertIn("version", self.check().stderr)

        self.workflow(version="v1.0")
        self.assertIn("version", self.check().stderr)

    def test_requires_a_readme_file(self):
        os.remove(os.path.join(self.workflow(), "README.md"))

        self.assertIn("README.md is missing", self.check().stderr)

    def bug_template(self, *names):
        folder = os.path.join(self.root, ".github", "ISSUE_TEMPLATE")
        os.makedirs(folder, exist_ok=True)
        options = "".join(f"        - {name}\n" for name in names)
        with open(os.path.join(folder, "bug.yml"), "w") as handle:
            handle.write(f"body:\n  - type: dropdown\n    id: workflow\n    attributes:\n      options:\n{options}    validations:\n      required: true\n")

    def test_accepts_a_bug_template_that_lists_every_workflow(self):
        self.workflow()
        self.bug_template("Finder Path")

        self.assertEqual(self.check().returncode, 0, self.check().stderr)

    def test_requires_the_bug_template_to_list_every_workflow(self):
        self.workflow()
        self.bug_template("Espresso")

        result = self.check()

        self.assertIn("lacks 'Finder Path'", result.stderr)
        self.assertIn("lists 'Espresso'", result.stderr)

    def test_reads_the_dropdown_whatever_the_key_order(self):
        self.workflow()
        folder = os.path.join(self.root, ".github", "ISSUE_TEMPLATE")
        os.makedirs(folder, exist_ok=True)
        with open(os.path.join(folder, "bug.yml"), "w") as handle:
            handle.write(
                "body:\n"
                "  - type: dropdown\n"
                "    id: workflow\n"
                "    validations:\n"
                "      required: true\n"
                "    attributes:\n"
                "      label: Workflow\n"
                "      options:\n"
                "        - Finder Path\n"
                "  - type: input\n"
                "    id: version\n"
                "    attributes:\n"
                "      label: Version\n"
            )

        result = self.check()

        self.assertEqual(result.returncode, 0, result.stderr)

    def test_reports_ui_json_that_does_not_parse(self):
        package = os.path.join(self.workflow(), "finder.alfredui")
        os.makedirs(package)
        with open(os.path.join(package, "ui.json"), "w") as handle:
            handle.write("{ broken")

        self.assertIn("ui.json doesn't parse", self.check().stderr)


if __name__ == "__main__":
    unittest.main()
