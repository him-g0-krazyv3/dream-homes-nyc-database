-- =====================================================================
-- Dream Homes NYC: 12 analytical procedures (APAN 5310 final project)
-- Run in pgAdmin or psql on the dream_homes database, after the
-- schema (cp3), the R load (cp4) and the reporting/security script (cp5).
-- Each query starts with a "-- Q<n>:" line so it can be run on its own.
-- =====================================================================

-- Q1: Which offices are profitable, and how does profit build up over the year?
-- Monthly P&L per office, the running year-to-date profit, and the office's
-- rank on total profit (CTE + SUM() OVER + RANK()).
WITH monthly AS (
    SELECT office_name, month,
           commission_income - agent_payouts AS agency_revenue,
           office_expenses + staff_salaries + marketing_spend + prep_costs AS costs,
           net_profit
    FROM v_office_profit_loss
    WHERE month >= DATE '2025-12-01' AND month < DATE '2026-12-01'
), office_year AS (
    SELECT office_name,
           SUM(agency_revenue) AS agency_revenue,
           SUM(costs)          AS total_costs,
           SUM(net_profit)     AS net_profit,
           COUNT(*) FILTER (WHERE net_profit < 0) AS loss_months
    FROM monthly
    GROUP BY office_name
)
SELECT RANK() OVER (ORDER BY net_profit DESC) AS profit_rank,
       office_name,
       ROUND(agency_revenue) AS agency_revenue,
       ROUND(total_costs)    AS total_costs,
       ROUND(net_profit)     AS net_profit,
       ROUND(100 * net_profit / NULLIF(agency_revenue, 0), 1) AS margin_pct,
       loss_months
FROM office_year
ORDER BY profit_rank;

-- Q2: Who are the top agents inside each office, and what share of the
-- office's commission do they bring in? (DENSE_RANK + share of window total)
WITH agent_year AS (
    SELECT ac.agent_id, ac.office_id,
           SUM(ac.gross_commission) AS gross_commission,
           COUNT(*)                 AS deals
    FROM agent_commission ac
    LEFT JOIN sale_transaction st ON st.sale_id = ac.sale_id
    LEFT JOIN lease le            ON le.lease_id = ac.lease_id
    WHERE COALESCE(st.closing_date, le.signed_date) >= DATE '2025-12-01'
      AND (ac.lease_id IS NOT NULL OR st.status = 'closed')
    GROUP BY ac.agent_id, ac.office_id
), shows AS (
    SELECT agent_id, COUNT(*) AS showings_done
    FROM appointment WHERE status = 'completed'
    GROUP BY agent_id
), ranked AS (
    SELECT o.office_name,
           e.first_name || ' ' || e.last_name AS agent,
           e.employment_type,
           ay.deals, COALESCE(s.showings_done, 0) AS showings_done,
           ay.gross_commission,
           DENSE_RANK() OVER (PARTITION BY ay.office_id ORDER BY ay.gross_commission DESC) AS rank_in_office,
           ay.gross_commission / SUM(ay.gross_commission) OVER (PARTITION BY ay.office_id) AS share_of_office
    FROM agent_year ay
    JOIN employee e ON e.employee_id = ay.agent_id
    JOIN office o   ON o.office_id = ay.office_id
    LEFT JOIN shows s ON s.agent_id = ay.agent_id
)
SELECT office_name, rank_in_office, agent, employment_type, deals, showings_done,
       ROUND(gross_commission) AS gross_commission,
       ROUND(100 * share_of_office, 1) AS pct_of_office
FROM ranked
WHERE rank_in_office <= 3
ORDER BY office_name, rank_in_office;

-- Q3: Is business growing? Company-wide sales and leases per month, the
-- month-over-month change (LAG), a 3-month moving average, and the office
-- that earned the most each month (ROW_NUMBER inside a CTE).
WITH office_month AS (
    SELECT office_name, month,
           SUM(closed_deals) FILTER (WHERE deal_type = 'sale')  AS sales,
           SUM(closed_deals) FILTER (WHERE deal_type = 'lease') AS leases,
           SUM(total_commission) AS commission
    FROM v_monthly_office_sales
    WHERE month >= DATE '2025-12-01' AND month < DATE '2026-12-01'
    GROUP BY office_name, month
), best AS (
    SELECT month, office_name,
           ROW_NUMBER() OVER (PARTITION BY month ORDER BY commission DESC) AS rn
    FROM office_month
), company AS (
    SELECT month, SUM(sales) AS sales, SUM(leases) AS leases, SUM(commission) AS commission
    FROM office_month GROUP BY month
)
SELECT TO_CHAR(c.month, 'YYYY-MM') AS month,
       COALESCE(c.sales, 0) AS sales, COALESCE(c.leases, 0) AS leases,
       ROUND(c.commission) AS commission,
       ROUND(100 * (c.commission / LAG(c.commission) OVER w - 1), 1) AS pct_change_vs_last_month,
       ROUND(AVG(c.commission) OVER (w ROWS BETWEEN 2 PRECEDING AND CURRENT ROW)) AS moving_avg_3m,
       b.office_name AS top_office
FROM company c
JOIN best b ON b.month = c.month AND b.rn = 1
WINDOW w AS (ORDER BY c.month)
ORDER BY c.month;

-- Q4: How long do homes take to sell, by neighborhood and type?
-- Median and 90th percentile days on market (PERCENTILE_CONT), compared
-- with the company-wide median.
WITH sold AS (
    SELECT n.neighborhood_name, p.property_type,
           st.closing_date - li.listed_date AS days_on_market,
           st.sale_price / li.list_price    AS sale_to_list
    FROM sale_transaction st
    JOIN offer o    ON o.offer_id = st.offer_id
    JOIN listing li ON li.listing_id = o.listing_id
    JOIN property p ON p.property_id = li.property_id
    JOIN neighborhood n ON n.neighborhood_id = p.neighborhood_id
    WHERE st.status = 'closed'
), overall AS (
    SELECT PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY days_on_market) AS company_median FROM sold
)
SELECT s.neighborhood_name,
       COUNT(*) AS sales,
       PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY s.days_on_market) AS median_dom,
       ROUND(PERCENTILE_CONT(0.9) WITHIN GROUP (ORDER BY s.days_on_market)::numeric) AS p90_dom,
       ROUND(100 * AVG(s.sale_to_list), 1) AS avg_sale_to_list_pct,
       PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY s.days_on_market) - MAX(ov.company_median) AS vs_company_median
FROM sold s CROSS JOIN overall ov
GROUP BY s.neighborhood_name
HAVING COUNT(*) >= 5
ORDER BY median_dom DESC;

-- Q5: Do long negotiations cost the seller? Walk each offer chain with a
-- recursive CTE, count counteroffer rounds, and compare sale-to-list ratio.
WITH RECURSIVE chain AS (
    SELECT offer_id, offer_id AS root_offer_id, 0 AS round_no
    FROM offer WHERE parent_offer_id IS NULL
    UNION ALL
    SELECT o.offer_id, c.root_offer_id, c.round_no + 1
    FROM offer o JOIN chain c ON o.parent_offer_id = c.offer_id
), sale_rounds AS (
    SELECT st.sale_id, st.sale_price, li.list_price,
           st.closing_date - li.listed_date AS days_on_market,
           (SELECT MAX(c2.round_no) FROM chain c2 WHERE c2.root_offer_id = c.root_offer_id) AS counter_rounds
    FROM sale_transaction st
    JOIN chain c    ON c.offer_id = st.offer_id
    JOIN offer o    ON o.offer_id = st.offer_id
    JOIN listing li ON li.listing_id = o.listing_id
    WHERE st.status = 'closed'
)
SELECT CASE WHEN counter_rounds = 0 THEN '0 (first offer accepted)'
            ELSE counter_rounds || ' round(s)' END AS negotiation,
       COUNT(*) AS sales,
       ROUND(100 * AVG(sale_price / list_price), 1) AS avg_sale_to_list_pct,
       ROUND(AVG(days_on_market)) AS avg_days_on_market
FROM sale_rounds
GROUP BY counter_rounds
ORDER BY counter_rounds;

-- Q6: Which lead sources turn into paying clients? A funnel per source:
-- clients -> attended a showing -> closed a deal -> commission per lead.
WITH attended AS (
    SELECT DISTINCT aa.client_id
    FROM appointment_attendee aa JOIN appointment a ON a.appointment_id = aa.appointment_id
    WHERE a.status = 'completed'
), deal_clients AS (
    SELECT o.buyer_client_id AS client_id, ac.gross_commission
    FROM sale_transaction st
    JOIN offer o ON o.offer_id = st.offer_id
    JOIN agent_commission ac ON ac.sale_id = st.sale_id
    WHERE st.status = 'closed'
    UNION ALL
    SELECT ra.applicant_client_id, ac.gross_commission
    FROM lease le
    JOIN rental_application ra ON ra.application_id = le.application_id
    JOIN agent_commission ac ON ac.lease_id = le.lease_id
), per_client AS (
    SELECT client_id, SUM(gross_commission) AS commission FROM deal_clients GROUP BY client_id
)
SELECT ls.source_name, ls.source_type,
       COUNT(c.client_id) AS leads,
       COUNT(a.client_id) AS went_to_showing,
       COUNT(pc.client_id) AS closed_deal,
       ROUND(100.0 * COUNT(pc.client_id) / COUNT(c.client_id), 1) AS lead_to_deal_pct,
       ROUND(COALESCE(SUM(pc.commission), 0) / COUNT(c.client_id)) AS commission_per_lead,
       RANK() OVER (ORDER BY COALESCE(SUM(pc.commission), 0) / COUNT(c.client_id) DESC) AS value_rank
FROM lead_source ls
JOIN client c        ON c.lead_source_id = ls.lead_source_id
LEFT JOIN attended a ON a.client_id = c.client_id
LEFT JOIN per_client pc ON pc.client_id = c.client_id
GROUP BY ls.source_name, ls.source_type
ORDER BY value_rank;

-- Q7: Do price cuts help or hurt? For sold listings, compare the first and
-- final asking price (FIRST_VALUE / LAST_VALUE over price history) with the
-- days on market and the final sale price.
WITH hist AS (
    SELECT DISTINCT listing_id,
           FIRST_VALUE(COALESCE(old_price, new_price)) OVER w AS first_price,
           LAST_VALUE(new_price) OVER w                       AS final_price,
           COUNT(*) FILTER (WHERE new_price < old_price) OVER (PARTITION BY listing_id) AS price_cuts
    FROM listing_price_history
    WINDOW w AS (PARTITION BY listing_id ORDER BY changed_at
                 ROWS BETWEEN UNBOUNDED PRECEDING AND UNBOUNDED FOLLOWING)
), sold AS (
    SELECT h.*, st.sale_price, st.closing_date - li.listed_date AS dom
    FROM hist h
    JOIN listing li ON li.listing_id = h.listing_id AND li.listing_type = 'sale'
    JOIN offer o ON o.listing_id = li.listing_id
    JOIN sale_transaction st ON st.offer_id = o.offer_id AND st.status = 'closed'
)
SELECT CASE WHEN price_cuts = 0 THEN 'no price cut' ELSE 'cut ' || price_cuts || 'x' END AS price_history,
       COUNT(*) AS sales,
       ROUND(AVG(dom)) AS avg_days_on_market,
       ROUND(100 * AVG(sale_price / first_price), 1) AS sale_vs_first_ask_pct,
       ROUND(100 * AVG(sale_price / final_price), 1) AS sale_vs_final_ask_pct
FROM sold
GROUP BY price_cuts
ORDER BY price_cuts;

-- Q8: Which marketing channels pay off? Cost per lead by channel, and how
-- fast campaign listings sold, split into spend quartiles (NTILE).
WITH camp AS (
    SELECT mc.*, NTILE(4) OVER (ORDER BY mc.ad_spend) AS spend_quartile
    FROM marketing_campaign mc
), sold AS (
    SELECT o.listing_id, MIN(st.closing_date) AS closing_date
    FROM sale_transaction st JOIN offer o ON o.offer_id = st.offer_id
    WHERE st.status = 'closed' GROUP BY o.listing_id
)
SELECT c.channel,
       COUNT(*) AS campaigns,
       ROUND(SUM(c.ad_spend)) AS total_spend,
       SUM(c.leads_generated) AS leads,
       ROUND(SUM(c.ad_spend) / NULLIF(SUM(c.leads_generated), 0), 2) AS cost_per_lead,
       ROUND(1000 * SUM(c.ad_spend) / NULLIF(SUM(c.impressions), 0), 2) AS cost_per_1000_views,
       ROUND(AVG(s.closing_date - li.listed_date)) AS avg_dom_of_sold_listings,
       RANK() OVER (ORDER BY SUM(c.ad_spend) / NULLIF(SUM(c.leads_generated), 0)) AS cheapest_rank
FROM camp c
JOIN listing li ON li.listing_id = c.listing_id
LEFT JOIN sold s ON s.listing_id = c.listing_id
GROUP BY c.channel
ORDER BY cheapest_rank;

-- Q9: Which active listings should each client see first? Score each match
-- from v_client_listing_matches (price fit, extra bedrooms, school rating)
-- and keep the top 3 per client (ROW_NUMBER).
WITH scored AS (
    SELECT m.client_id, m.listing_id, m.list_price, m.property_type, m.bedrooms,
           m.neighborhood_name,
           -- closer to the middle of the budget = better fit (0 to 50 points)
           50 * (1 - ABS(m.list_price - (cp.min_price + cp.max_price) / 2)
                     / NULLIF((cp.max_price - cp.min_price) / 2, 0)) AS price_fit,
           10 * LEAST(m.bedrooms - COALESCE(cp.min_bedrooms, 0), 2) AS bedroom_bonus,
           COALESCE((SELECT 4 * MAX(s.rating) FROM property_school ps
                     JOIN school s ON s.school_id = ps.school_id
                     JOIN listing li ON li.property_id = ps.property_id
                     WHERE li.listing_id = m.listing_id AND ps.is_zoned), 0) AS school_points
    FROM v_client_listing_matches m
    JOIN client_preference cp ON cp.preference_id = m.preference_id
), ranked AS (
    SELECT s.*, ROUND(COALESCE(price_fit, 25) + bedroom_bonus + school_points) AS match_score,
           ROW_NUMBER() OVER (PARTITION BY client_id
                              ORDER BY COALESCE(price_fit, 25) + bedroom_bonus + school_points DESC) AS pick
    FROM scored s
)
SELECT c.first_name || ' ' || LEFT(c.last_name, 1) || '.' AS client,
       r.pick, r.listing_id, r.property_type, r.bedrooms, r.neighborhood_name,
       r.list_price, r.match_score
FROM ranked r JOIN client c ON c.client_id = r.client_id
WHERE r.pick <= 3
  AND r.client_id IN (SELECT client_id FROM ranked GROUP BY client_id
                      ORDER BY MAX(match_score) DESC LIMIT 4)
ORDER BY r.client_id, r.pick;

-- Q10: Which rental applicants get approved? Approval rate by credit band
-- and rent-to-income ratio (CASE bands + FILTER), to set screening rules.
WITH apps AS (
    SELECT ra.status,
           CASE WHEN ra.credit_score >= 740 THEN '1. 740+'
                WHEN ra.credit_score >= 680 THEN '2. 680-739'
                WHEN ra.credit_score >= 620 THEN '3. 620-679'
                ELSE '4. under 620' END AS credit_band,
           12 * li.list_price / NULLIF(ra.annual_income, 0) AS rent_to_income
    FROM rental_application ra
    JOIN listing li ON li.listing_id = ra.listing_id
    WHERE ra.status IN ('approved', 'denied')
)
SELECT credit_band,
       CASE WHEN rent_to_income <= 1.0/40*12 THEN 'income 40x rent or more'
            ELSE 'income under 40x rent' END AS income_test,
       COUNT(*) AS decided,
       COUNT(*) FILTER (WHERE status = 'approved') AS approved,
       ROUND(100.0 * COUNT(*) FILTER (WHERE status = 'approved') / COUNT(*), 1) AS approval_pct,
       ROUND(100 * AVG(rent_to_income), 1) AS avg_rent_pct_of_income
FROM apps
GROUP BY credit_band, income_test
ORDER BY credit_band, income_test;

-- Q11: Where is buying a better deal than renting? Sale price per sq ft vs
-- yearly rent per sq ft by neighborhood, giving a gross rental yield, ranked.
WITH sales AS (
    SELECT p.neighborhood_id, st.sale_price / p.square_feet AS sale_ppsf
    FROM sale_transaction st
    JOIN offer o ON o.offer_id = st.offer_id
    JOIN listing li ON li.listing_id = o.listing_id
    JOIN property p ON p.property_id = li.property_id
    WHERE st.status = 'closed' AND p.square_feet > 0
), rents AS (
    SELECT p.neighborhood_id, 12 * le.monthly_rent / p.square_feet AS rent_ppsf_year
    FROM lease le
    JOIN rental_application ra ON ra.application_id = le.application_id
    JOIN listing li ON li.listing_id = ra.listing_id
    JOIN property p ON p.property_id = li.property_id
    WHERE p.square_feet > 0
), joined AS (
    SELECT n.neighborhood_name,
           (SELECT COUNT(*) FROM sales s WHERE s.neighborhood_id = n.neighborhood_id) AS sales,
           (SELECT COUNT(*) FROM rents r WHERE r.neighborhood_id = n.neighborhood_id) AS leases,
           (SELECT AVG(sale_ppsf) FROM sales s WHERE s.neighborhood_id = n.neighborhood_id) AS sale_ppsf,
           (SELECT AVG(rent_ppsf_year) FROM rents r WHERE r.neighborhood_id = n.neighborhood_id) AS rent_ppsf
    FROM neighborhood n
)
SELECT RANK() OVER (ORDER BY rent_ppsf / sale_ppsf DESC) AS yield_rank,
       neighborhood_name, sales, leases,
       ROUND(sale_ppsf) AS sale_price_per_sqft,
       ROUND(rent_ppsf, 2) AS yearly_rent_per_sqft,
       ROUND(100 * rent_ppsf / sale_ppsf, 2) AS gross_yield_pct
FROM joined
WHERE sale_ppsf IS NOT NULL AND rent_ppsf IS NOT NULL
ORDER BY yield_rank;

-- Q12: Do happy clients follow good agents? Average rating per agent,
-- adjusted for few reviews (weighted toward the company average), with the
-- agent's no-show/cancel rate, and a percentile rank (PERCENT_RANK).
WITH fb AS (
    SELECT COALESCE(a.agent_id, ac.agent_id) AS agent_id, f.rating
    FROM client_feedback f
    LEFT JOIN appointment a ON a.appointment_id = f.appointment_id
    LEFT JOIN agent_commission ac ON (ac.sale_id = f.sale_id OR ac.lease_id = f.lease_id)
                                 AND ac.agent_role IN ('listing agent', 'leasing agent')
), company AS (SELECT AVG(rating) AS avg_all FROM fb), per_agent AS (
    SELECT agent_id, COUNT(*) AS reviews, AVG(rating) AS raw_avg FROM fb
    WHERE agent_id IS NOT NULL GROUP BY agent_id
), reliability AS (
    SELECT agent_id,
           AVG(CASE WHEN status IN ('no-show', 'cancelled') THEN 1.0 ELSE 0 END) AS missed_rate
    FROM appointment WHERE status <> 'scheduled' GROUP BY agent_id
), scored AS (
    SELECT pa.agent_id, pa.reviews, pa.raw_avg,
           (pa.reviews * pa.raw_avg + 10 * c.avg_all) / (pa.reviews + 10) AS adjusted_avg,
           r.missed_rate
    FROM per_agent pa CROSS JOIN company c
    LEFT JOIN reliability r ON r.agent_id = pa.agent_id
)
SELECT e.first_name || ' ' || e.last_name AS agent, o.office_name, s.reviews,
       ROUND(s.raw_avg, 2) AS raw_avg_rating,
       ROUND(s.adjusted_avg, 2) AS adjusted_rating,
       ROUND(100 * s.missed_rate, 1) AS missed_appt_pct,
       ROUND(100 * PERCENT_RANK() OVER (ORDER BY s.adjusted_avg)) AS percentile
FROM scored s
JOIN employee e ON e.employee_id = s.agent_id
JOIN office o ON o.office_id = e.office_id
ORDER BY s.adjusted_avg DESC;
