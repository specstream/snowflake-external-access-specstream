# SpecStream in Snowflake: live web search and page reads from SQL

Three SQL functions that call [SpecStream](https://specstream.ai/search-api?src=gh-snowflake) from any Snowflake worksheet, through an External Access Integration and a Python UDF with no packages:

```sql
SELECT v.name, s.url AS pricing_page, s.snippet
FROM vendors AS v, TABLE(specstream_search(v.name || ' pricing page', 3)) AS s
WHERE s.rank = 1;
```

| Function | Calls | Returns |
|---|---|---|
| `specstream_search(q, num)` | `POST /v1/web-search` on the fast tier | a table: `rank`, `url`, `title`, `site`, `snippet`, `published` |
| `specstream_answer(q)` | `POST /v1/web-search` on the default tier | an `OBJECT`: `value`, the `page` it was read from, `sources`, `price_usd` |
| `specstream_extract(url [, query])` | `POST /v1/extract` | an `OBJECT`: `url`, `status`, `title`, `published`, `text` as Markdown |

The key lives in a Snowflake `SECRET`, the network rule lets the functions reach `api.specstream.ai` only, and the handler is one standard library file, [`udf/specstream_udf.py`](udf/specstream_udf.py).

## Set it up

1. Get a key at [specstream.ai/workspace](https://specstream.ai/workspace) (Agents & API). A new account has $2 of credit, no card.
2. In a worksheet, as `ACCOUNTADMIN`, run [`sql/01_network_rule_and_secret.sql`](sql/01_network_rule_and_secret.sql) with your key in place of `paste-your-specstream-key-here`, then [`sql/02_external_access_integration.sql`](sql/02_external_access_integration.sql).
3. Run [`sql/03_functions.sql`](sql/03_functions.sql). It holds the handler inline, so no stage and no `PUT` are needed.
4. Try [`sql/04_examples.sql`](sql/04_examples.sql).

```sql
SELECT specstream_answer('Who is the CEO of Snowflake?'):value::STRING AS ceo,
       specstream_answer('Who is the CEO of Snowflake?'):page::STRING AS source_page;
```

## Enrich a table

A table function runs once for each input row, so 1,000 rows are 1,000 fast searches, $1. The handler caches each question inside the warehouse process, so a question repeated across rows is one call. When the account has used its calls for the minute the API answers 503 with `Retry-After`, and the handler waits that long and sends the call again, so a large `SELECT` keeps going instead of failing.

```sql
CREATE OR REPLACE TABLE account_news AS
SELECT a.account_name, s.rank, s.title, s.url, s.published
FROM accounts AS a,
     TABLE(specstream_search(a.account_name || ' announces', 5)) AS s;
```

Each row keeps its source `url`, so every value in the warehouse can be checked against the page it came from.

## Test

```bash
python -m unittest discover -s tests -v
pip install -r requirements-dev.txt && python -m unittest discover -s tests -v   # adds the SQL lint
```

The tests run the handlers against a local stand-in for the API ([`tests/mock_specstream.py`](tests/mock_specstream.py)): sources with null title, site, snippet and date, a search with no sources and no answer, a 503 that is sent again, a blocked page with no text, a made up key refused with 401, and the key read from a fake `_snowflake` module as Snowflake binds the secret. They also check that `sql/03_functions.sql` is what `python build_sql.py` makes from the handler, and lint the SQL with SQLFluff 4.5 in the Snowflake dialect (its grammar has no `CREATE EXTERNAL ACCESS INTEGRATION` yet, so that one statement carries a `noqa`). They need no key and spend nothing.

After you change the handler, run `python build_sql.py` and run `sql/03_functions.sql` again.

## Prices

| | Price |
|---|---|
| Fast search (`speed: "fast"`), up to 10 results | $1 per 1,000 searches, 937 ms median over 6,548 live calls in the 7 days to December 1, 2026 |
| Default search, with a cited answer when the question has one | $5 per 1,000 searches |
| Extract, a page read as Markdown | $0.80 per 1,000 pages read |
| Free credit on sign up | $2, which is 2,000 fast searches or 2,500 pages read, no card |
| [Monthly Pro Pass](https://specstream.ai/v1/billing/credit-plans/checkout?plan=starter) | $49 a month: 5,000 ready list rows a month and $49 of API credit |

SpecStream is the live web data engine: first on WideSearch and 99 on SimpleQA Verified ([benchmarks](https://specstream.ai/benchmarks)).

## Links

* Snowflake External Access overview: [docs.snowflake.com](https://docs.snowflake.com/en/developer-guide/external-network-access/external-network-access-overview)
* Search API: [specstream.ai/search-api](https://specstream.ai/search-api)
* Extract API: [specstream.ai/extract-api](https://specstream.ai/extract-api)
* API reference: [specstream.ai/docs/api](https://specstream.ai/docs/api)
* Prices: [specstream.ai/pricing](https://specstream.ai/pricing)
* Get a key: [specstream.ai/workspace](https://specstream.ai/workspace)

## Related data and plans

* Open samples with DOIs: [UK new companies 2026](https://zenodo.org/records/24810777), [industrial manufacturers in 45 countries](https://zenodo.org/records/24808956) and [chain store locations across 11 countries](https://zenodo.org/records/24814024)
* API reference, quickstarts and the MCP server: [specstream.ai/docs](https://specstream.ai/docs)
* Every request ready to run in Postman: [SpecStream API collection](https://www.postman.com/specstream-9463290/specstream/collection/b1o0cmn/specstream-api)
* Ready datasets searched in plain words: [dataset finder](https://specstream.ai/tools/dataset-finder)
* Current offers: [specstream.ai/deals](https://specstream.ai/deals)
* Monthly plans: Starter $49, Growth $199 and Scale $499, each fee paid back as API credit; Enterprise from $2,500 a month. Every new account starts with $2 of credit, no card: [specstream.ai/pricing](https://specstream.ai/pricing)

## License

MIT
