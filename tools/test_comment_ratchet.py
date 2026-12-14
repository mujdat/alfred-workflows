import importlib.machinery
import importlib.util
import json
import os
import plistlib
import shutil
import stat
import subprocess
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
TOOL = os.path.join(HERE, "comment-ratchet")
REPO = os.path.dirname(HERE)


def load_tool():
    loader = importlib.machinery.SourceFileLoader("comment_ratchet", TOOL)
    spec = importlib.util.spec_from_loader("comment_ratchet", loader)
    module = importlib.util.module_from_spec(spec)
    loader.exec_module(module)
    return module


ratchet = load_tool()


def git(folder, *arguments):
    subprocess.run(["git", "-C", folder, *arguments], check=True, capture_output=True)


class Detection(unittest.TestCase):
    CASES = [
        ("finds a comment after a here-string", "a.sh", 'cat <<< "hello"\necho hi # real\n', [2]),
        ("finds a comment after a bit shift", "a.sh", "x=$(( 1 << n ))\necho hi # real\n", [2]),
        ("finds a comment after a quoted <<", "a.sh", 'echo "usage: cmd << EOF"\necho hi # real\n', [2]),
        ("skips the body of a real heredoc", "a.sh", "cat <<EOF\n# body\nEOF\necho hi # real\n", [4]),
        ("finds a comment after a string spanning lines", "a.sh", 'echo "first\nsecond" # real\n', [2]),
        ("ignores a # line inside a multi-line single-quoted string", "a.sh", "osascript -e 'tell app\n# body\nend tell'\n", []),
        ("ignores zsh glob and parameter flags", "a.zsh", "ls (#i)*.txt\nprint ${(#)code}\n", []),
        ("ignores ${#x}, $# and a#b", "a.sh", "echo ${#x} $# a#b\n", []),
        ("finds a comment after a subshell", "a.sh", "(cd x) # real\n", [1]),
        ("ignores a # line inside a TOML multi-line string", "a.toml", 'format = """\n# body\n"""\nx = 1 # real\n', [4]),
        ("ignores // inside a nested string in Swift interpolation", "a.swift", 'let s = "\\(url.hasPrefix("//") ? 1 : 2)"\n', []),
        ("finds a Swift comment after an interpolated string", "a.swift", 'let s = "\\(a)" // real\n', [1]),
        ("ignores // inside a raw Swift string", "a.swift", 'let s = #"https://x"#\n', []),
        ("keeps Python comments read before a tokenize error", "a.py", "x = (1,\n# real\n", [2]),
        ("ignores tool directives", "a.sh", "#!/bin/zsh\n# shellcheck disable=SC1090\n", []),
        ("finds comments after an escaped quote in $'...'", "a.sh", "echo $'it\\'s'\necho x # real\n# real\n", [2, 3]),
        ("skips the body of a <<\\EOF heredoc", "a.sh", "cat <<\\EOF\nit's here\nEOF\necho x # real\n", [4]),
        ("skips the body of a heredoc with a quoted delimiter", "a.sh", 'cat <<"END-OF"\n# body\nEND-OF\necho x # real\n', [4]),
        ("keeps a plain heredoc open past an indented terminator", "a.sh", "cat <<EOF\n  EOF\n# body\nEOF\necho x # real\n", [5]),
        ("ends a <<- heredoc at a tab-indented terminator", "a.sh", "cat <<-EOF\n\t# body\n\tEOF\necho x # real\n", [4]),
    ]

    def test_refuses_a_shell_file_that_ends_inside_a_quote(self):
        with self.assertRaises(ratchet.Unreadable):
            ratchet.comments_in("a.sh", "echo 'open\n# hidden\n")

    def test_refuses_a_shell_file_that_ends_inside_a_heredoc(self):
        with self.assertRaises(ratchet.Unreadable):
            ratchet.comments_in("a.sh", "cat <<EOF\nbody\n")

    def test_finds_comments_in_an_alfred_script(self):
        text = plistlib.dumps({"objects": [{"config": {"type": 11, "script": "# why\necho a && b # real\n"}}]}).decode()

        found = ratchet.comments_in("workflows/x/info.plist", text)

        self.assertEqual([body for _, body in found], ["# why", "# real"])
        self.assertEqual([text.split("\n")[line - 1].strip() for line, _ in found], ["<string># why", "echo a &amp;&amp; b # real"])

    def test_reports_each_alfred_comment_at_its_own_line(self):
        text = (
            '<?xml version="1.0" encoding="UTF-8"?>\n<plist version="1.0">\n<dict>\n\t<key>objects</key>\n\t<array>\n'
            "\t\t<dict><key>config</key><dict><key>type</key><integer>11</integer><key>script</key><string>echo a # same</string></dict></dict>\n"
            "\t\t<dict><key>config</key><dict><key>type</key><integer>11</integer><key>script</key><string>echo b\necho &apos;c&apos; # same</string></dict></dict>\n"
            "\t</array>\n</dict>\n</plist>\n"
        )

        self.assertEqual([line for line, _ in ratchet.comments_in("workflows/x/info.plist", text)], [6, 8])

    def test_refuses_an_alfred_script_that_ends_inside_a_quote_and_names_its_line(self):
        text = plistlib.dumps({"objects": [{"config": {"type": 11, "script": "echo 'open\n"}}]}).decode()
        line = next(number for number, row in enumerate(text.split("\n"), 1) if "echo" in row)

        with self.assertRaisesRegex(ratchet.Unreadable, f"line {line}"):
            ratchet.comments_in("workflows/x/info.plist", text)

    def test_refuses_an_info_plist_that_does_not_parse(self):
        with self.assertRaises(ratchet.Unreadable):
            ratchet.comments_in("workflows/x/info.plist", "<plist><dict>")

    def test_skips_objects_whose_config_is_not_a_dictionary(self):
        text = plistlib.dumps({"objects": [{"config": ["type", 11]}, {"config": {"type": [11], "script": "# x\n"}}, {"config": {"type": False, "script": "# x\n"}}]}).decode()

        self.assertEqual(ratchet.comments_in("workflows/x/info.plist", text), [])

    def test_ignores_scripts_alfred_runs_with_a_language_other_than_a_shell(self):
        text = plistlib.dumps({"objects": [{"config": {"type": 7, "script": "// JavaScript\n"}}]}).decode()

        self.assertEqual(ratchet.comments_in("workflows/x/info.plist", text), [])

    def test_ignores_other_plists(self):
        text = plistlib.dumps({"objects": [{"config": {"type": 11, "script": "# why\n"}}]}).decode()

        self.assertEqual(ratchet.comments_in("workflows/x/Sources/Info.plist", text), [])

    def test_cases(self):
        for name, path, text, expected in self.CASES:
            with self.subTest(name):
                self.assertEqual([line for line, _ in ratchet.comments_in(path, text)], expected)


class Repository(unittest.TestCase):
    def setUp(self):
        self.root = tempfile.mkdtemp()
        self.repo = os.path.join(self.root, "repo")
        os.makedirs(os.path.join(self.repo, "tools"))
        shutil.copy(TOOL, os.path.join(self.repo, "tools", "comment-ratchet"))
        git(self.repo, "init", "-q")
        git(self.repo, "config", "user.email", "test@example.com")
        git(self.repo, "config", "user.name", "Test")

    def tearDown(self):
        shutil.rmtree(self.root)

    def write(self, path, text):
        full = os.path.join(self.repo, path)
        os.makedirs(os.path.dirname(full), exist_ok=True)
        with open(full, "w") as handle:
            handle.write(text)

    def run_tool(self, *arguments, cwd=None, env=None):
        return subprocess.run([os.path.join(self.repo, "tools", "comment-ratchet"), *arguments],
                              cwd=cwd or self.repo, env=env, capture_output=True, text=True)

    def test_staged_check_uses_the_staged_baseline(self):
        self.write(".comment-baseline.json", json.dumps({"g.sh": 2}))
        self.write("g.sh", "# one\n# two\n")
        git(self.repo, "add", "-A")
        git(self.repo, "commit", "-qm", "base")
        self.write("g.sh", "# one\n# two\n# three\n")
        git(self.repo, "add", "g.sh")
        self.write(".comment-baseline.json", json.dumps({"g.sh": 3}))

        self.assertEqual(self.run_tool("check", "--staged").returncode, 1)

    def test_list_expands_a_folder(self):
        self.write("sub/s.sh", "echo x # real\n")
        git(self.repo, "add", "-A")

        self.assertIn("sub/s.sh:1:", self.run_tool("list", "sub").stdout)

    def test_list_resolves_paths_from_a_subfolder(self):
        self.write("sub/s.sh", "echo x # real\n")
        git(self.repo, "add", "-A")

        self.assertIn("sub/s.sh:1:", self.run_tool("list", "s.sh", cwd=os.path.join(self.repo, "sub")).stdout)

    def test_check_from_another_folder_checks_its_own_repository(self):
        self.write("g.sh", "echo x # real\n")
        git(self.repo, "add", "-A")

        self.assertEqual(self.run_tool("check", cwd=self.root).returncode, 1)

    def test_fails_outside_a_repository(self):
        loose = os.path.join(self.root, "loose")
        os.makedirs(loose)
        shutil.copy(TOOL, os.path.join(loose, "comment-ratchet"))
        result = subprocess.run([os.path.join(loose, "comment-ratchet"), "check"], cwd=loose, capture_output=True, text=True)

        self.assertNotEqual(result.returncode, 0)

    def test_fails_when_git_fails(self):
        self.write("g.sh", "echo x\n")
        git(self.repo, "add", "-A")
        bin_dir = os.path.join(self.root, "bin")
        os.makedirs(bin_dir)
        fake = os.path.join(bin_dir, "git")
        with open(fake, "w") as handle:
            handle.write("#!/bin/sh\necho broken >&2\nexit 128\n")
        os.chmod(fake, os.stat(fake).st_mode | stat.S_IEXEC)
        env = dict(os.environ, PATH=bin_dir + os.pathsep + os.environ["PATH"])

        self.assertNotEqual(self.run_tool("check", "--staged", env=env).returncode, 0)


if __name__ == "__main__":
    unittest.main()
