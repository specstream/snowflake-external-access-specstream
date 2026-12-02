-- Made by build_sql.py from udf/specstream_udf.py. Edit the handler, then run python build_sql.py.
USE ROLE sysadmin;
USE SCHEMA specstream.web;

CREATE OR REPLACE FUNCTION specstream_search(q STRING, num INT)
RETURNS TABLE (rank INT, url STRING, title STRING, site STRING, snippet STRING, published STRING)
LANGUAGE PYTHON
RUNTIME_VERSION = '3.11'
EXTERNAL_ACCESS_INTEGRATIONS = (specstream_access)
SECRETS = ('key' = specstream.web.specstream_api_key)
HANDLER = 'SpecStreamSearch'
AS
$$
"""SpecStream inside Snowflake: Python handlers for SQL functions that search the live web and read pages.

    specstream_search(q, num)     table function: one row per source (rank, url, title, site, snippet, published)
    specstream_answer(q)          OBJECT: {value, page, sources} for a question with one answer
    specstream_extract(url, q)    OBJECT: {url, status, title, published, text} of one page, as Markdown

Inside Snowflake the key comes from the SECRET bound as 'key'; outside it (tests, your laptop) from
SPECSTREAM_API_KEY. Standard library only, so the function needs no PACKAGES clause.
"""

from __future__ import annotations

import functools
import json
import os
import time
import urllib.error
import urllib.request
import uuid

USER_AGENT = "snowflake-external-access-specstream/1.0"


def _key() -> str:
    try:
        import _snowflake  # present only inside a Snowflake UDF

        return _snowflake.get_generic_secret_string("key")
    except ImportError:
        return os.environ.get("SPECSTREAM_API_KEY", "")


def _base() -> str:
    return os.environ.get("SPECSTREAM_API_BASE", "https://api.specstream.ai").rstrip("/")


def _post(path: str, body: dict, headers: dict | None = None, retries: int = 4) -> dict:
    key = _key()
    if not key:
        raise RuntimeError("No SpecStream key: bind the secret as 'key' (SECRETS = ('key' = specstream_api_key)).")
    data = json.dumps(body).encode()
    for attempt in range(retries + 1):
        request = urllib.request.Request(
            _base() + path, data=data, method="POST",
            headers={"Authorization": f"Bearer {key}", "Content-Type": "application/json",
                     "Accept": "application/json", "User-Agent": USER_AGENT, **(headers or {})},
        )
        try:
            with urllib.request.urlopen(request, timeout=60) as reply:
                return json.load(reply).get("data") or {}
        except urllib.error.HTTPError as error:
            with error:
                raw, wait = error.read(), error.headers.get("Retry-After")
            if error.code in (429, 503) and attempt < retries:
                # The account's calls for the minute are used: wait as the API says, then send again.
                time.sleep(min(float(wait or 2 ** attempt), 30.0))
                continue
            try:
                message = (json.loads(raw).get("error") or {}).get("message")
            except (ValueError, AttributeError):
                message = None
            raise RuntimeError(f"SpecStream HTTP {error.code}: {message or raw[:200]!r}") from None
    raise AssertionError("unreachable")


@functools.lru_cache(maxsize=4096)
def _search(q: str, speed: str, num: int) -> str:
    # Cached per warehouse process: the same question on many rows is one paid call.
    return json.dumps(_post("/v1/web-search", {"q": q, "speed": speed, "num": num}))


def _sources(data: dict) -> list[dict]:
    out = []
    for source in data.get("sources") or []:
        if isinstance(source, dict) and source.get("url"):
            out.append({
                "rank": len(out) + 1,
                "url": source["url"],
                "title": source.get("title") or None,
                "site": source.get("site") or None,
                "snippet": source.get("snippet") or None,
                "published": source.get("published") or None,
            })
    return out


class SpecStreamSearch:
    """Handler of the table function specstream_search(q, num): one output row per source."""

    def process(self, q, num=None):
        if not q or not str(q).strip():
            return
        data = json.loads(_search(str(q).strip()[:2000], "fast", int(num or 10)))
        for s in _sources(data):
            yield (s["rank"], s["url"], s["title"], s["site"], s["snippet"], s["published"])


def answer(q, speed="default"):
    """Handler of specstream_answer(q): the value, the page it was read from and the sources, or NULL."""
    if not q or not str(q).strip():
        return None
    data = json.loads(_search(str(q).strip()[:2000], speed or "default", 10))
    found = data.get("answer") if isinstance(data.get("answer"), dict) else {}
    return {
        "value": found.get("value"),
        "page": found.get("page"),
        "sources": [s["url"] for s in _sources(data)],
        "price_usd": data.get("price_usd"),
    }


def extract(url, query=None):
    """Handler of specstream_extract(url, query): one page's main text as Markdown, or NULL for no URL."""
    if not url or not str(url).strip():
        return None
    body = {"urls": [str(url).strip()], "format": "markdown"}
    if query:
        body.update(query=str(query)[:2000], max_chars=4000)
    data = _post("/v1/extract", body, headers={"Idempotency-Key": uuid.uuid4().hex})
    page = next(iter(data.get("results") or []), {}) or {}
    ok = page.get("status") == "ok"
    return {
        "url": page.get("url") or str(url),
        "status": page.get("status") or "error",
        "title": page.get("title"),
        "published": page.get("published"),
        "text": (page.get("text") or "") if ok else None,
    }
$$;

CREATE OR REPLACE FUNCTION specstream_answer(q STRING)
RETURNS OBJECT
LANGUAGE PYTHON
RUNTIME_VERSION = '3.11'
EXTERNAL_ACCESS_INTEGRATIONS = (specstream_access)
SECRETS = ('key' = specstream.web.specstream_api_key)
HANDLER = 'answer'
AS
$$
"""SpecStream inside Snowflake: Python handlers for SQL functions that search the live web and read pages.

    specstream_search(q, num)     table function: one row per source (rank, url, title, site, snippet, published)
    specstream_answer(q)          OBJECT: {value, page, sources} for a question with one answer
    specstream_extract(url, q)    OBJECT: {url, status, title, published, text} of one page, as Markdown

Inside Snowflake the key comes from the SECRET bound as 'key'; outside it (tests, your laptop) from
SPECSTREAM_API_KEY. Standard library only, so the function needs no PACKAGES clause.
"""

from __future__ import annotations

import functools
import json
import os
import time
import urllib.error
import urllib.request
import uuid

USER_AGENT = "snowflake-external-access-specstream/1.0"


def _key() -> str:
    try:
        import _snowflake  # present only inside a Snowflake UDF

        return _snowflake.get_generic_secret_string("key")
    except ImportError:
        return os.environ.get("SPECSTREAM_API_KEY", "")


def _base() -> str:
    return os.environ.get("SPECSTREAM_API_BASE", "https://api.specstream.ai").rstrip("/")


def _post(path: str, body: dict, headers: dict | None = None, retries: int = 4) -> dict:
    key = _key()
    if not key:
        raise RuntimeError("No SpecStream key: bind the secret as 'key' (SECRETS = ('key' = specstream_api_key)).")
    data = json.dumps(body).encode()
    for attempt in range(retries + 1):
        request = urllib.request.Request(
            _base() + path, data=data, method="POST",
            headers={"Authorization": f"Bearer {key}", "Content-Type": "application/json",
                     "Accept": "application/json", "User-Agent": USER_AGENT, **(headers or {})},
        )
        try:
            with urllib.request.urlopen(request, timeout=60) as reply:
                return json.load(reply).get("data") or {}
        except urllib.error.HTTPError as error:
            with error:
                raw, wait = error.read(), error.headers.get("Retry-After")
            if error.code in (429, 503) and attempt < retries:
                # The account's calls for the minute are used: wait as the API says, then send again.
                time.sleep(min(float(wait or 2 ** attempt), 30.0))
                continue
            try:
                message = (json.loads(raw).get("error") or {}).get("message")
            except (ValueError, AttributeError):
                message = None
            raise RuntimeError(f"SpecStream HTTP {error.code}: {message or raw[:200]!r}") from None
    raise AssertionError("unreachable")


@functools.lru_cache(maxsize=4096)
def _search(q: str, speed: str, num: int) -> str:
    # Cached per warehouse process: the same question on many rows is one paid call.
    return json.dumps(_post("/v1/web-search", {"q": q, "speed": speed, "num": num}))


def _sources(data: dict) -> list[dict]:
    out = []
    for source in data.get("sources") or []:
        if isinstance(source, dict) and source.get("url"):
            out.append({
                "rank": len(out) + 1,
                "url": source["url"],
                "title": source.get("title") or None,
                "site": source.get("site") or None,
                "snippet": source.get("snippet") or None,
                "published": source.get("published") or None,
            })
    return out


class SpecStreamSearch:
    """Handler of the table function specstream_search(q, num): one output row per source."""

    def process(self, q, num=None):
        if not q or not str(q).strip():
            return
        data = json.loads(_search(str(q).strip()[:2000], "fast", int(num or 10)))
        for s in _sources(data):
            yield (s["rank"], s["url"], s["title"], s["site"], s["snippet"], s["published"])


def answer(q, speed="default"):
    """Handler of specstream_answer(q): the value, the page it was read from and the sources, or NULL."""
    if not q or not str(q).strip():
        return None
    data = json.loads(_search(str(q).strip()[:2000], speed or "default", 10))
    found = data.get("answer") if isinstance(data.get("answer"), dict) else {}
    return {
        "value": found.get("value"),
        "page": found.get("page"),
        "sources": [s["url"] for s in _sources(data)],
        "price_usd": data.get("price_usd"),
    }


def extract(url, query=None):
    """Handler of specstream_extract(url, query): one page's main text as Markdown, or NULL for no URL."""
    if not url or not str(url).strip():
        return None
    body = {"urls": [str(url).strip()], "format": "markdown"}
    if query:
        body.update(query=str(query)[:2000], max_chars=4000)
    data = _post("/v1/extract", body, headers={"Idempotency-Key": uuid.uuid4().hex})
    page = next(iter(data.get("results") or []), {}) or {}
    ok = page.get("status") == "ok"
    return {
        "url": page.get("url") or str(url),
        "status": page.get("status") or "error",
        "title": page.get("title"),
        "published": page.get("published"),
        "text": (page.get("text") or "") if ok else None,
    }
$$;

CREATE OR REPLACE FUNCTION specstream_extract(url STRING, query STRING)
RETURNS OBJECT
LANGUAGE PYTHON
RUNTIME_VERSION = '3.11'
EXTERNAL_ACCESS_INTEGRATIONS = (specstream_access)
SECRETS = ('key' = specstream.web.specstream_api_key)
HANDLER = 'extract'
AS
$$
"""SpecStream inside Snowflake: Python handlers for SQL functions that search the live web and read pages.

    specstream_search(q, num)     table function: one row per source (rank, url, title, site, snippet, published)
    specstream_answer(q)          OBJECT: {value, page, sources} for a question with one answer
    specstream_extract(url, q)    OBJECT: {url, status, title, published, text} of one page, as Markdown

Inside Snowflake the key comes from the SECRET bound as 'key'; outside it (tests, your laptop) from
SPECSTREAM_API_KEY. Standard library only, so the function needs no PACKAGES clause.
"""

from __future__ import annotations

import functools
import json
import os
import time
import urllib.error
import urllib.request
import uuid

USER_AGENT = "snowflake-external-access-specstream/1.0"


def _key() -> str:
    try:
        import _snowflake  # present only inside a Snowflake UDF

        return _snowflake.get_generic_secret_string("key")
    except ImportError:
        return os.environ.get("SPECSTREAM_API_KEY", "")


def _base() -> str:
    return os.environ.get("SPECSTREAM_API_BASE", "https://api.specstream.ai").rstrip("/")


def _post(path: str, body: dict, headers: dict | None = None, retries: int = 4) -> dict:
    key = _key()
    if not key:
        raise RuntimeError("No SpecStream key: bind the secret as 'key' (SECRETS = ('key' = specstream_api_key)).")
    data = json.dumps(body).encode()
    for attempt in range(retries + 1):
        request = urllib.request.Request(
            _base() + path, data=data, method="POST",
            headers={"Authorization": f"Bearer {key}", "Content-Type": "application/json",
                     "Accept": "application/json", "User-Agent": USER_AGENT, **(headers or {})},
        )
        try:
            with urllib.request.urlopen(request, timeout=60) as reply:
                return json.load(reply).get("data") or {}
        except urllib.error.HTTPError as error:
            with error:
                raw, wait = error.read(), error.headers.get("Retry-After")
            if error.code in (429, 503) and attempt < retries:
                # The account's calls for the minute are used: wait as the API says, then send again.
                time.sleep(min(float(wait or 2 ** attempt), 30.0))
                continue
            try:
                message = (json.loads(raw).get("error") or {}).get("message")
            except (ValueError, AttributeError):
                message = None
            raise RuntimeError(f"SpecStream HTTP {error.code}: {message or raw[:200]!r}") from None
    raise AssertionError("unreachable")


@functools.lru_cache(maxsize=4096)
def _search(q: str, speed: str, num: int) -> str:
    # Cached per warehouse process: the same question on many rows is one paid call.
    return json.dumps(_post("/v1/web-search", {"q": q, "speed": speed, "num": num}))


def _sources(data: dict) -> list[dict]:
    out = []
    for source in data.get("sources") or []:
        if isinstance(source, dict) and source.get("url"):
            out.append({
                "rank": len(out) + 1,
                "url": source["url"],
                "title": source.get("title") or None,
                "site": source.get("site") or None,
                "snippet": source.get("snippet") or None,
                "published": source.get("published") or None,
            })
    return out


class SpecStreamSearch:
    """Handler of the table function specstream_search(q, num): one output row per source."""

    def process(self, q, num=None):
        if not q or not str(q).strip():
            return
        data = json.loads(_search(str(q).strip()[:2000], "fast", int(num or 10)))
        for s in _sources(data):
            yield (s["rank"], s["url"], s["title"], s["site"], s["snippet"], s["published"])


def answer(q, speed="default"):
    """Handler of specstream_answer(q): the value, the page it was read from and the sources, or NULL."""
    if not q or not str(q).strip():
        return None
    data = json.loads(_search(str(q).strip()[:2000], speed or "default", 10))
    found = data.get("answer") if isinstance(data.get("answer"), dict) else {}
    return {
        "value": found.get("value"),
        "page": found.get("page"),
        "sources": [s["url"] for s in _sources(data)],
        "price_usd": data.get("price_usd"),
    }


def extract(url, query=None):
    """Handler of specstream_extract(url, query): one page's main text as Markdown, or NULL for no URL."""
    if not url or not str(url).strip():
        return None
    body = {"urls": [str(url).strip()], "format": "markdown"}
    if query:
        body.update(query=str(query)[:2000], max_chars=4000)
    data = _post("/v1/extract", body, headers={"Idempotency-Key": uuid.uuid4().hex})
    page = next(iter(data.get("results") or []), {}) or {}
    ok = page.get("status") == "ok"
    return {
        "url": page.get("url") or str(url),
        "status": page.get("status") or "error",
        "title": page.get("title"),
        "published": page.get("published"),
        "text": (page.get("text") or "") if ok else None,
    }
$$;

-- specstream_extract with one argument: the whole page.
CREATE OR REPLACE FUNCTION specstream_extract(url STRING)
RETURNS OBJECT
AS
$$
    specstream_extract(url, NULL)
$$;
