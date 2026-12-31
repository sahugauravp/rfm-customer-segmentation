-- =====================================================================
-- SQL for CRM: a 7-day project (Gaurav Sahu)
-- Dataset: Kaggle "Online Retail II" (UK online gift retailer, 2009-2011)
-- Tool:    DuckDB (free).
-- =====================================================================


-- ---------------------------------------------------------------------
-- DAY 1 - Load and look around
-- Skills: SELECT, LIMIT, COUNT, DESCRIBE
-- ---------------------------------------------------------------------

CREATE OR REPLACE TABLE raw AS
SELECT * FROM read_csv_auto('online_retail_II.csv');

DESCRIBE raw;                  -- column names and types
SELECT COUNT(*) FROM raw;      -- about 1 million rows
SELECT * FROM raw LIMIT 10;    -- what one row looks like

-- How dirty is the data? (FILTER = count only the rows that match)
SELECT
    COUNT(*)                                         AS all_rows,
    COUNT(*) FILTER (WHERE "Customer ID" IS NULL)    AS no_customer_id,
    COUNT(*) FILTER (WHERE Invoice LIKE 'C%')        AS cancellations,
    COUNT(*) FILTER (WHERE Quantity <= 0)            AS zero_or_negative_qty,
    COUNT(*) FILTER (WHERE Price <= 0)               AS zero_or_negative_price
FROM raw;

-- My note: why can't CRM use rows with no Customer ID?

Without a Customer ID, we can't link purchases to a person, so we can't measure how recently, how often or how much they buy. That means we can't segment them or target them with campaigns.

-- ---------------------------------------------------------------------
-- DAY 2 - Clean it, then answer basic business questions
-- Skills: WHERE, CAST, calculated columns, GROUP BY, ORDER BY, date_trunc
-- ---------------------------------------------------------------------

CREATE OR REPLACE TABLE sales AS
SELECT
    Invoice                        AS invoice,
    StockCode                      AS stock_code,
    Description                    AS description,
    Quantity                       AS quantity,
    InvoiceDate                    AS invoice_date,
    Price                          AS price,
    CAST("Customer ID" AS INTEGER) AS customer_id,
    Country                        AS country,
    Quantity * Price               AS revenue
FROM raw
WHERE "Customer ID" IS NOT NULL
  AND Invoice NOT LIKE 'C%'
  AND Quantity > 0
  AND Price > 0;

-- Revenue and active customers by month

SELECT
    date_trunc('month', invoice_date) AS month,
    ROUND(SUM(revenue))               AS revenue,
    COUNT(DISTINCT customer_id)       AS active_customers,
    COUNT(DISTINCT invoice)           AS orders
FROM sales
GROUP BY 1
ORDER BY 1;

-- Top 10 countries by revenue

SELECT country, ROUND(SUM(revenue)) AS revenue, COUNT(DISTINCT customer_id) AS customers
FROM sales
GROUP BY country
ORDER BY revenue DESC
LIMIT 10;

-- Top 10 customers by revenue

SELECT customer_id, ROUND(SUM(revenue)) AS revenue, COUNT(DISTINCT invoice) AS orders
FROM sales
GROUP BY customer_id
ORDER BY revenue DESC
LIMIT 10;

-- My note: which month peaks, and what would you plan in CRM before it?

Revenue peaks in November, as customers stock up ahead of Christmas. I'd start in September with early access to the seasonal range for Champions, and a win-back email for At risk customers. In October, I'd nudge recent first-time buyers towards a second order and remind everyone of the last order date for Christmas delivery. I'd measure revenue and repeat purchase rate against a holdout group.

-- ---------------------------------------------------------------------
-- Own analysis: customer concentration in the Netherlands
-- ---------------------------------------------------------------------

WITH top_spender_nl AS (
SELECT
    customer_id,
    ROUND(SUM(revenue),1) AS c_rev,
    COUNT(DISTINCT invoice) AS orders
FROM sales
WHERE country LIKE 'Netherlands'
GROUP BY customer_id
ORDER BY c_rev DESC
LIMIT 1
),
nl_total AS (
    SELECT ROUND(SUM(revenue),1) AS total_rev
    FROM sales
    WHERE country LIKE 'Netherlands'
)

    SELECT
    ROUND(100*c_rev/total_rev,1) AS top_spender_pct
    FROM top_spender_nl, nl_total;

--Result: 95.4%

-- ---------------------------------------------------------------------
-- DAY 3 - One row per customer (the table every CRM team lives on)
-- Skills: MIN, MAX, COUNT(DISTINCT)
-- ---------------------------------------------------------------------

CREATE OR REPLACE TABLE customers AS
SELECT
    customer_id,
    MIN(invoice_date)        AS first_purchase,
    MAX(invoice_date)        AS last_purchase,
    COUNT(DISTINCT invoice)  AS frequency,      -- number of orders
    ROUND(SUM(revenue), 2)   AS monetary        -- total spend
FROM sales
GROUP BY customer_id;

SELECT COUNT(*) AS customers FROM customers;

-- Repeat purchase rate: % of customers with more than one order

SELECT ROUND(100.0 * COUNT(*) FILTER (WHERE frequency > 1) / COUNT(*), 1) AS repeat_rate_pct
FROM customers;

-- ---------------------------------------------------------------------
-- DAY 4 - RFM scores and segments
-- Skills: CTEs (WITH), date_diff, window functions (NTILE), CASE
-- Scores run 1 (worst) to 5 (best) for Recency, Frequency, Monetary.
-- ---------------------------------------------------------------------

CREATE OR REPLACE TABLE rfm AS
WITH ref AS (
    SELECT MAX(invoice_date) + INTERVAL 1 DAY AS ref_date FROM sales
),
base AS (
    SELECT c.*, date_diff('day', c.last_purchase, ref.ref_date) AS recency_days
    FROM customers c, ref
)
SELECT
    *,
    NTILE(5) OVER (ORDER BY recency_days DESC) AS r_score,
    CASE                                       
        WHEN frequency = 1 THEN 1
        WHEN frequency = 2 THEN 2
        WHEN frequency BETWEEN 3 AND 4 THEN 3
        WHEN frequency BETWEEN 5 AND 9 THEN 4
        ELSE 5
    END AS f_score,
    NTILE(5) OVER (ORDER BY monetary) AS m_score
FROM base;

CREATE OR REPLACE TABLE rfm_segments AS
SELECT
    *,
    CASE
        WHEN r_score >= 4 AND f_score >= 4 THEN 'Champions'
        WHEN r_score >= 3 AND f_score >= 3 THEN 'Loyal'
        WHEN r_score >= 4 AND f_score <= 2 THEN 'New / Promising'
        WHEN r_score <= 2 AND f_score >= 3 THEN 'At risk'
        WHEN r_score <= 2 AND f_score <= 2 THEN 'Hibernating'
        ELSE 'Needs attention'
    END AS segment
FROM rfm;

--Summary Table

SELECT
    segment,
    COUNT(*)                                                       AS customers,
    ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 1)             AS pct_customers,
    ROUND(SUM(monetary))                                           AS revenue,
    ROUND(100.0 * SUM(monetary) / SUM(SUM(monetary)) OVER (), 1)   AS pct_revenue,
    ROUND(AVG(recency_days))                                       AS avg_days_since_order,
    ROUND(AVG(frequency), 1)                                       AS avg_orders
FROM rfm_segments
GROUP BY segment
ORDER BY revenue DESC;

-- My note: what % of customers bring what % of revenue?


Champions and Loyal customers make up 44% of the base but 83% of revenue, so retaining them is the first priority. After that, Hibernating customers take 28% of the base but contribute only 4% of revenue, meaning they'll get low-cost campaigns.

-- ---------------------------------------------------------------------
-- DAY 5 - Cohort retention (do customers come back?)
-- Skills: joining tables, date_diff in months, FIRST_VALUE window
-- ---------------------------------------------------------------------

WITH first_month AS (
    SELECT customer_id, date_trunc('month', MIN(invoice_date)) AS cohort
    FROM sales
    GROUP BY customer_id
),
activity AS (
    SELECT DISTINCT customer_id, date_trunc('month', invoice_date) AS month
    FROM sales
),
joined AS (
    SELECT f.cohort, date_diff('month', f.cohort, a.month) AS month_n, a.customer_id
    FROM activity a
    JOIN first_month f USING (customer_id)
)
SELECT
    cohort,
    month_n,
    COUNT(DISTINCT customer_id) AS customers,
    ROUND(100.0 * COUNT(DISTINCT customer_id)
          / FIRST_VALUE(COUNT(DISTINCT customer_id)) OVER (PARTITION BY cohort ORDER BY month_n), 1)
                                AS retention_pct
FROM joined
GROUP BY cohort, month_n
ORDER BY cohort, month_n;


-- ---------------------------------------------------------------------
-- DAY 6 - Time between orders (when should a win-back email go out?)
-- Skills: LAG window function, MEDIAN
-- ---------------------------------------------------------------------

WITH orders AS (
    SELECT customer_id, invoice, MIN(invoice_date) AS order_date
    FROM sales
    GROUP BY customer_id, invoice
),
gaps AS (
    SELECT
        customer_id,
        date_diff('day',
                  LAG(order_date) OVER (PARTITION BY customer_id ORDER BY order_date),
                  order_date) AS days_since_previous
    FROM orders
)
SELECT
    ROUND(MEDIAN(days_since_previous)) AS median_days_between_orders,
    ROUND(AVG(days_since_previous))    AS avg_days_between_orders
FROM gaps
WHERE days_since_previous IS NOT NULL;

-- My note: if the median gap is X days, a customer silent for ~2X days is "at risk". That number becomes win-back trigger.
-- In this case, median gap is 25 days, so if a customer doesn't order in ~50 days, we could send specifically catered win-back communications

-- ---------------------------------------------------------------------
-- DAY 7 - Export for charts and the write-up
-- ---------------------------------------------------------------------

COPY rfm_segments TO 'rfm_segments.csv' (HEADER);

-- Chart 1: revenue by segment
COPY (
    SELECT segment, COUNT(*) AS customers, ROUND(SUM(monetary)) AS revenue,
           ROUND(AVG(recency_days)) AS avg_days_since_order, ROUND(AVG(frequency), 1) AS avg_orders
    FROM rfm_segments
    GROUP BY segment
    ORDER BY revenue DESC
) TO 'segment_summary.csv' (HEADER);

-- Chart 2: share of customers vs share of revenue
COPY (
    SELECT segment,
           ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 1) AS pct_customers,
           ROUND(100.0 * SUM(monetary) / SUM(SUM(monetary)) OVER (), 1) AS pct_revenue
    FROM rfm_segments
    GROUP BY segment
    ORDER BY pct_revenue DESC
) TO 'segment_share.csv' (HEADER);

-- Chart 3: monthly revenue (unfinished December 2011 left out)
COPY (
    SELECT strftime(date_trunc('month', invoice_date), '%b %Y') AS month,    --strftime turns a date in a label
           ROUND(SUM(revenue)) AS revenue
    FROM sales
    WHERE invoice_date < DATE '2011-12-01'
    GROUP BY date_trunc('month', invoice_date)
    ORDER BY date_trunc('month', invoice_date)
) TO 'monthly_revenue.csv' (HEADER);



