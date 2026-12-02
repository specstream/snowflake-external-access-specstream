USE SCHEMA specstream.web;

-- One question, one cited answer (default tier, $5 per 1,000 searches).
SELECT specstream_answer('What is the list price of the Snowflake Standard edition credit in AWS US East?') AS a;

-- The top 5 live sources for a search, as rows (fast tier, $1 per 1,000 searches).
SELECT s.rank, s.title, s.url, s.published
FROM TABLE(specstream_search('snowflake external access integration tutorial', 5)) AS s;

-- Enrich a table: the pricing page of each vendor, one fast search per vendor.
CREATE OR REPLACE TEMPORARY TABLE vendors (name STRING) AS
SELECT column1 FROM VALUES ('Fivetran'), ('Airbyte'), ('Hightouch');

SELECT
    v.name,
    s.url AS pricing_page,
    s.snippet
FROM vendors AS v,
    TABLE(specstream_search(v.name || ' pricing page', 3)) AS s
WHERE s.rank = 1;

-- Read a page as Markdown, keeping only the passages about price.
SELECT
    p.page:status::STRING AS status,
    p.page:title::STRING AS title,
    LEFT(p.page:text::STRING, 2000) AS text
FROM (
    SELECT specstream_extract('https://www.snowflake.com/en/pricing-options/', 'price per credit') AS page
) AS p;
