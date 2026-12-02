import os
import subprocess
import sys
import types
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path[:0] = [str(HERE), str(HERE.parent / "udf")]

from mock_specstream import Mock  # noqa: E402

import specstream_udf as udf  # noqa: E402


class UdfTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.mock = Mock().__enter__()
        os.environ["SPECSTREAM_API_BASE"] = cls.mock.base
        os.environ["SPECSTREAM_API_KEY"] = "test-key"

    @classmethod
    def tearDownClass(cls):
        cls.mock.__exit__(None, None, None)

    def setUp(self):
        udf._search.cache_clear()
        self.mock.calls.clear()

    def test_search_rows(self):
        rows = list(udf.SpecStreamSearch().process("snowflake pricing", 3))
        self.assertEqual([r[0] for r in rows], [1, 2, 3])
        self.assertEqual(rows[0][1], "https://example.com/1")
        self.assertEqual(rows[0][5], "2026-11-30")
        self.assertIsNone(rows[1][5])
        call = self.mock.calls[0]
        self.assertEqual(call["path"], "/v1/web-search")
        self.assertEqual(call["body"], {"q": "snowflake pricing", "speed": "fast", "num": 3})

    def test_search_nulls_and_empty(self):
        rows = list(udf.SpecStreamSearch().process("nulls here", None))
        self.assertEqual(rows, [(1, "https://example.org/a", None, None, None, None)])
        self.assertEqual(list(udf.SpecStreamSearch().process("nothing at all", 5)), [])
        self.assertEqual(list(udf.SpecStreamSearch().process("   ", 5)), [])
        self.assertEqual(len(self.mock.calls), 2)

    def test_same_question_is_one_call(self):
        for _ in range(5):
            list(udf.SpecStreamSearch().process("same question", 3))
        self.assertEqual(len(self.mock.calls), 1)

    def test_busy_is_sent_again(self):
        rows = list(udf.SpecStreamSearch().process("busy minute", 2))
        self.assertEqual(len(rows), 2)
        self.assertEqual(len(self.mock.calls), 2)

    def test_answer(self):
        got = udf.answer("answer: how many units")
        self.assertEqual(got["value"], "42 units")
        self.assertEqual(got["page"], "https://example.com/1")
        self.assertEqual(self.mock.calls[0]["body"]["speed"], "default")
        none = udf.answer("nothing found")
        self.assertIsNone(none["value"])
        self.assertEqual(none["sources"], [])
        self.assertIsNone(udf.answer(None))

    def test_extract(self):
        page = udf.extract("https://example.com/pricing", "price per credit")
        self.assertEqual(page["status"], "ok")
        self.assertIn("Main text", page["text"])
        body = self.mock.calls[0]["body"]
        self.assertEqual(body, {"urls": ["https://example.com/pricing"], "format": "markdown", "query": "price per credit", "max_chars": 4000})
        self.assertTrue(self.mock.calls[0]["headers"].get("Idempotency-Key"))
        blocked = udf.extract("https://blocked.example.com/")
        self.assertEqual(blocked["status"], "blocked")
        self.assertIsNone(blocked["text"])
        self.assertIsNone(udf.extract(""))

    def test_bad_key_raises(self):
        os.environ["SPECSTREAM_API_KEY"] = "bad-key"
        try:
            with self.assertRaisesRegex(RuntimeError, "HTTP 401"):
                list(udf.SpecStreamSearch().process("anything", 1))
        finally:
            os.environ["SPECSTREAM_API_KEY"] = "test-key"

    def test_key_from_snowflake_secret(self):
        fake = types.ModuleType("_snowflake")
        fake.get_generic_secret_string = lambda name: "from-secret" if name == "key" else ""
        sys.modules["_snowflake"] = fake
        try:
            list(udf.SpecStreamSearch().process("secret check", 1))
        finally:
            del sys.modules["_snowflake"]
        self.assertEqual(self.mock.calls[0]["headers"]["Authorization"], "Bearer from-secret")


class SqlTest(unittest.TestCase):
    def test_functions_sql_is_built_from_the_handler(self):
        built = subprocess.run([sys.executable, str(HERE.parent / "build_sql.py"), "--check"])
        self.assertEqual(built.returncode, 0, "run python build_sql.py")

    def test_inlined_handler_compiles_on_python_311_syntax(self):
        sql = (HERE.parent / "sql" / "03_functions.sql").read_text()
        for block in sql.split("$$")[1::2]:
            if "def " in block:
                compile(block, "inline", "exec")

    def test_sql_lints_when_sqlfluff_is_installed(self):
        try:
            import sqlfluff  # noqa: F401
        except ImportError:
            self.skipTest("pip install -r requirements-dev.txt to lint the SQL")
        lint = subprocess.run([sys.executable, "-m", "sqlfluff", "lint", "sql/"], cwd=HERE.parent, capture_output=True, text=True)
        self.assertEqual(lint.returncode, 0, lint.stdout + lint.stderr)


if __name__ == "__main__":
    unittest.main()
