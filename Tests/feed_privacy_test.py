"""Offline clipboard tests. Never read the Mac clipboard or require a terminal."""
import contextlib
import io
import json
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "examples"))
import feed


class PrivacyTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.file = Path(directory.name) / "Dialogue.json"

    def test_all_writers(self):
        for candidate in ("password: example", "API_KEY=hidden", "ＡＰＩ＿ＫＥＹ： hidden",
                          "Bearer sampletoken123456", "sk_" + "X" * 20, "ad12" * 8,
                          "https://guest:" + "sample@example.invalid", "private_key=sample",
                          "api\u200b_key: hidden", "Authorization: example", "ghp_" + "X" * 20):
            with self.assertRaises(ValueError) as caught:
                feed.publish(self.file, candidate)
            self.assertNotIn(candidate, str(caught.exception))
            with self.assertRaises(ValueError):
                feed.publish(self.file, "Hello", translations={"ja": candidate})
            self.assertFalse(self.file.exists())

    def test_clipboard_consent(self):
        # A second read before publishing must match the approved copy.
        copies = ["Existing", "Skip", "Yes is not SEND", "First", "First",
                  "password: private", "Stale", "Changed", "Changed", "Second", "Second",
                  KeyboardInterrupt()]
        answers = ["YES", "", "YES", "SEND", "SEND", "", "SEND"]
        published = []
        output = io.StringIO()

        def send(text):
            feed.publish(self.file, text)
            published.append(json.loads(self.file.read_text())["text"])

        def approve(_):
            if self.file.exists():
                self.assertFalse(json.loads(self.file.read_text())["active"])
            return answers.pop(0)

        with patch.object(feed.sys, "platform", "darwin"), patch.object(feed.sys.stdin, "isatty", return_value=True), \
                patch.object(feed, "clipboard_text", side_effect=copies), patch.object(feed.time, "sleep"), \
                patch("builtins.input", side_effect=approve), contextlib.redirect_stdout(output), \
                contextlib.redirect_stderr(output), self.assertRaises(KeyboardInterrupt):
            feed.watch_clipboard(self.file, send)
        self.assertEqual(published, ["First", "Second"])
        self.assertEqual(answers, [])
        self.assertFalse(json.loads(self.file.read_text())["active"])
        self.assertNotIn("password: private", output.getvalue())

    def test_every_demo_line(self):
        for speaker, translations in feed.DEMO:
            self.assertTrue({"en", "ja", "zh-Hans", "zh-Hant"}.issubset(translations))
            for source, (text, _) in translations.items():
                supplied = {k: line for k, (line, _) in translations.items() if k != source}
                parts = {k: group for k, (_, group) in translations.items()}
                feed.publish(self.file, text, speaker, translations=supplied, phrases=parts)


if __name__ == "__main__":
    unittest.main()
