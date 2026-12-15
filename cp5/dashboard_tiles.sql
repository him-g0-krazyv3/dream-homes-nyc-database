/* =====================================================================
   Dream Homes NYC - Checkpoint 5: SQL behind each dashboard tile
   Each query is one Metabase "question" on the Executive dashboard.
   They read the materialized views from dream_homes_cp5_reporting_security.sql
   (refreshed every night), so the dashboard loads fast.

   Filters: the params line at the top of each query holds the dashboard
   filters (office, first and last month, sale/rent). In Metabase each value
   is a {{variable}} wired to the filter widget at the top of the page, e.g.
       SELECT {{office}} AS office, {{from_month}} AS from_month, ...
   Here they are set to the defaults: all offices, the last 12 closed
   months (Dec 2025 - Nov 2026), sales and rentals. NULL = "all".
   Run any block in pgAdmin or psql to see the numbers.
   ===================================================================== */

-- @tile kpi_closed_deals: Closed deals
WITH p AS (SELECT NULL::varchar AS office, DATE '2025-12-01' AS from_month,
                  DATE '2026-11-01' AS to_month, NULL::varchar AS deal_type)
SELECT count(*) AS closed_deals
FROM mv_closed_deals d, p
WHERE d.closed_month BETWEEN p.from_month AND p.to_month
  AND (p.office IS NULL OR d.office_name = p.office)
  AND (p.deal_type IS NULL OR d.deal_type = p.deal_type);

-- @tile kpi_commission: Total commission (gross, earned by Dream Homes)
WITH p AS (SELECT NULL::varchar AS office, DATE '2025-12-01' AS from_month,
                  DATE '2026-11-01' AS to_month, NULL::varchar AS deal_type)
SELECT sum(d.commission) AS total_commission
FROM mv_closed_deals d, p
WHERE d.closed_month BETWEEN p.from_month AND p.to_month
  AND (p.office IS NULL OR d.office_name = p.office)
  AND (p.deal_type IS NULL OR d.deal_type = p.deal_type);

-- @tile kpi_active_listings: Active listings (today, so the month filter does not apply)
WITH p AS (SELECT NULL::varchar AS office, NULL::varchar AS deal_type)
SELECT count(*) AS active_listings
FROM listing li
JOIN office o ON o.office_id = li.office_id, p
WHERE li.status = 'active'
  AND (p.office IS NULL OR o.office_name = p.office)
  AND (p.deal_type IS NULL OR li.listing_type = p.deal_type);

-- @tile kpi_days_on_market: Average days on market (listed_date to closing_date / signed_date)
WITH p AS (SELECT NULL::varchar AS office, DATE '2025-12-01' AS from_month,
                  DATE '2026-11-01' AS to_month, NULL::varchar AS deal_type)
SELECT round(avg(d.days_on_market)) AS avg_days_on_market
FROM mv_closed_deals d, p
WHERE d.closed_month BETWEEN p.from_month AND p.to_month
  AND (p.office IS NULL OR d.office_name = p.office)
  AND (p.deal_type IS NULL OR d.deal_type = p.deal_type);

-- @tile pl_by_office: Profit and loss by office (bar chart: income vs. expenses)
WITH p AS (SELECT NULL::varchar AS office, DATE '2025-12-01' AS from_month,
                  DATE '2026-11-01' AS to_month)
SELECT pl.office_name,
       sum(pl.commission_income) AS income,
       sum(pl.agent_payouts + pl.office_expenses + pl.staff_salaries
           + pl.marketing_spend + pl.prep_costs) AS expenses,
       sum(pl.net_profit) AS net_profit
FROM mv_office_profit_loss pl, p
WHERE pl.month BETWEEN p.from_month AND p.to_month
  AND (p.office IS NULL OR pl.office_name = p.office)
GROUP BY pl.office_id, pl.office_name
ORDER BY pl.office_id;

-- @tile trend_12m: Closed deals, last 12 months (line chart, one line per office)
WITH p AS (SELECT NULL::varchar AS office, DATE '2025-12-01' AS from_month,
                  DATE '2026-11-01' AS to_month, NULL::varchar AS deal_type)
SELECT d.closed_month AS month, d.office_name, count(*) AS closed_deals
FROM mv_closed_deals d, p
WHERE d.closed_month BETWEEN p.from_month AND p.to_month
  AND (p.office IS NULL OR d.office_name = p.office)
  AND (p.deal_type IS NULL OR d.deal_type = p.deal_type)
GROUP BY d.closed_month, d.office_id, d.office_name
ORDER BY d.closed_month, d.office_id;

-- @tile leaderboard: Agent leaderboard (top 10 by commission; deals counted
-- for every agent on the deal, listing or buyer side)
WITH p AS (SELECT NULL::varchar AS office, DATE '2025-12-01' AS from_month,
                  DATE '2026-11-01' AS to_month, NULL::varchar AS deal_type),
period AS (
    SELECT ac.agent_id,
           count(DISTINCT d.deal_key) AS deals,
           sum(ac.gross_commission)   AS commission
    FROM agent_commission ac
    JOIN mv_closed_deals d
      ON d.deal_key = COALESCE('S' || ac.sale_id, 'L' || ac.lease_id), p
    WHERE d.closed_month BETWEEN p.from_month AND p.to_month
      AND (p.deal_type IS NULL OR d.deal_type = p.deal_type)
    GROUP BY ac.agent_id
)
SELECT ap.agent_name AS agent, ap.office_name AS office,
       per.deals, per.commission,
       ap.active_listings AS listings, ap.showings_run AS showings
FROM period per
JOIN mv_agent_performance ap ON ap.agent_id = per.agent_id, p
WHERE (p.office IS NULL OR ap.office_name = p.office)
ORDER BY per.commission DESC
LIMIT 10;

-- @tile ratings: Client rating by office (1-5, after showings, sales and leases;
-- credited to the listing office)
WITH p AS (SELECT NULL::varchar AS office, DATE '2025-12-01' AS from_month,
                  DATE '2026-11-01' AS to_month, NULL::varchar AS deal_type)
SELECT o.office_name,
       round(avg(cf.rating), 2) AS avg_rating,
       count(*)                 AS ratings
FROM client_feedback cf
LEFT JOIN appointment ap        ON ap.appointment_id  = cf.appointment_id
LEFT JOIN sale_transaction st   ON st.sale_id         = cf.sale_id
LEFT JOIN offer ofr             ON ofr.offer_id       = st.offer_id
LEFT JOIN lease l               ON l.lease_id         = cf.lease_id
LEFT JOIN rental_application ra ON ra.application_id  = l.application_id
JOIN listing li ON li.listing_id = COALESCE(ap.listing_id, ofr.listing_id, ra.listing_id)
JOIN office o   ON o.office_id   = li.office_id, p
WHERE date_trunc('month', cf.submitted_at)::date BETWEEN p.from_month AND p.to_month
  AND (p.office IS NULL OR o.office_name = p.office)
  AND (p.deal_type IS NULL OR li.listing_type = p.deal_type)
GROUP BY o.office_id, o.office_name
ORDER BY o.office_id;
