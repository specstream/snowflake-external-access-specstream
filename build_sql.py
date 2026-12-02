"""Writes sql/03_functions.sql with udf/specstream_udf.py inlined, so a worksheet needs no stage.

    python build_sql.py            write it
    python build_sql.py --check    exit 1 when the file is not what the handler makes
"""

import pathlib
import sys

HERE = pathlib.Path(__file__).parent
CODE = (HERE / "udf" / "specstream_udf.py").read_text()
COMMON = """LANGUAGE PYTHON
RUNTIME_VERSION = '3.11'
EXTERNAL_ACCESS_INTEGRATIONS = (specstream_access)
SECRETS = ('key' = specstream.web.specstream_api_key)"""

FUNCTIONS = [
    ("specstream_search(q STRING, num INT)",
     "TABLE (rank INT, url STRING, title STRING, site STRING, snippet STRING, published STRING)",
     "SpecStreamSearch"),
    ("specstream_answer(q STRING)", "OBJECT", "answer"),
    ("specstream_extract(url STRING, query STRING)", "OBJECT", "extract"),
]


def render() -> str:
    parts = ["-- Made by build_sql.py from udf/specstream_udf.py. Edit the handler, then run python build_sql.py.",
             "USE ROLE sysadmin;", "USE SCHEMA specstream.web;", ""]
    for signature, returns, handler in FUNCTIONS:
        parts.append(f"CREATE OR REPLACE FUNCTION {signature}\nRETURNS {returns}\n{COMMON}\n"
                     f"HANDLER = '{handler}'\nAS\n$$\n{CODE}$$;\n")
    parts.append("-- specstream_extract with one argument: the whole page.")
    parts.append("CREATE OR REPLACE FUNCTION specstream_extract(url STRING)\nRETURNS OBJECT\nAS\n$$\n"
                 "    specstream_extract(url, NULL)\n$$;\n")
    return "\n".join(parts)


if __name__ == "__main__":
    target = HERE / "sql" / "03_functions.sql"
    if "--check" in sys.argv:
        sys.exit(0 if target.read_text() == render() else 1)
    target.write_text(render())
    print(f"wrote {target.relative_to(HERE)}")
