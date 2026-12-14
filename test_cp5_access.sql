/* =====================================================================
   Dream Homes NYC - Checkpoint 5: tests for roles and row-level security
   Run after dream_homes_cp5_reporting_security.sql, as postgres:
       psql -d dream_homes -f test_cp5_access.sql
   Everything runs inside one transaction that is rolled back at the end,
   so the data is not changed. Lines marked "expect error" should fail.
   ===================================================================== */
\set ON_ERROR_ROLLBACK on
\set QUIET on
\pset footer off
BEGIN;

-- Pick test subjects from the loaded data
SELECT l.listing_agent_id AS agent_a, l.listing_id AS my_listing, st.sale_id AS my_sale
FROM listing l JOIN offer o ON o.listing_id = l.listing_id
JOIN sale_transaction st ON st.offer_id = o.offer_id
WHERE l.status = 'pending' AND st.status = 'in escrow'
ORDER BY l.listing_id LIMIT 1 \gset
SELECT listing_id AS other_listing, listing_agent_id AS agent_b
FROM listing WHERE status = 'active' AND listing_agent_id <> :agent_a
ORDER BY listing_id LIMIT 1 \gset
SELECT p.property_id AS free_property FROM property p
WHERE NOT EXISTS (SELECT 1 FROM listing l WHERE l.property_id = p.property_id
                  AND l.status IN ('coming soon', 'active', 'pending'))
ORDER BY 1 LIMIT 1 \gset
SELECT owner_client_id AS owner FROM listing WHERE listing_id = :my_listing \gset
\echo 'Agent A =' :agent_a ', own listing' :my_listing ', sale' :my_sale '| Agent B =' :agent_b ', listing' :other_listing

SET ROLE agent_:agent_a;
\echo '\n1. Agent A can see every listing (expect 426):'
SELECT count(*) AS listings_visible FROM listing;

\echo '\n2. Agent A edits own listing description (expect 1 row):'
UPDATE listing SET description = 'Updated by agent' WHERE listing_id = :my_listing;
SELECT count(*) AS rows_changed FROM listing WHERE listing_id = :my_listing AND description = 'Updated by agent';

\echo '\n3. Agent A tries to cut the price on agent B''s listing (expect 0 rows changed):'
WITH u AS (UPDATE listing SET list_price = list_price - 1000
           WHERE listing_id = :other_listing RETURNING 1)
SELECT count(*) AS rows_changed FROM u;

\echo '\n4. Agent A tries to create a listing under agent B (expect error):'
INSERT INTO listing (property_id, listing_agent_id, office_id, owner_client_id, listing_type, list_price)
VALUES (:free_property, :agent_b, 1, :owner, 'sale', 500000);

\echo '\n5. Agent A creates a listing under their own name (expect 1 row):'
WITH i AS (
  INSERT INTO listing (property_id, listing_agent_id, office_id, owner_client_id, listing_type, list_price)
  VALUES (:free_property, :agent_a, 1, :owner, 'sale', 500000) RETURNING 1)
SELECT count(*) AS rows_added FROM i;

\echo '\n6. Agent A books a showing for agent B (expect error):'
INSERT INTO appointment (listing_id, agent_id, appointment_type, start_time, end_time)
VALUES (:other_listing, :agent_b, 'private showing', '2027-01-05 10:00', '2027-01-05 10:30');

\echo '\n7. Agent A books a showing for themselves on B''s listing (expect 1 row):'
WITH i AS (
  INSERT INTO appointment (listing_id, agent_id, appointment_type, start_time, end_time)
  VALUES (:other_listing, :agent_a, 'private showing', '2027-01-05 10:00', '2027-01-05 10:30') RETURNING 1)
SELECT count(*) AS rows_added FROM i;

\echo '\n8. Agent A only sees their own commission rows (expect other_agents_rows = 0):'
SELECT count(*) AS my_rows,
       count(*) FILTER (WHERE agent_id <> :agent_a) AS other_agents_rows
FROM agent_commission;

\echo '\n9. Agent A cannot read office expenses or the P&L (expect 2 errors):'
SELECT count(*) FROM office_expense;
SELECT count(*) FROM mv_office_profit_loss;

\echo '\n10. Agent A closes their own sale; trigger marks the listing sold (expect sold):'
UPDATE sale_transaction SET status = 'closed', closing_date = CURRENT_DATE WHERE sale_id = :my_sale;
SELECT status AS listing_status FROM listing WHERE listing_id = :my_listing;
RESET ROLE;

SET ROLE agent_:agent_b;
\echo '\n11. Agent B tries to cancel agent A''s sale (expect 0 rows changed):'
WITH u AS (UPDATE sale_transaction SET status = 'cancelled' WHERE sale_id = :my_sale RETURNING 1)
SELECT count(*) AS rows_changed FROM u;
RESET ROLE;

SET ROLE staff_demo;
\echo '\n12. Office staff can edit any listing (expect 1 row):'
WITH u AS (UPDATE listing SET description = 'Edited by office staff'
           WHERE listing_id = :other_listing RETURNING 1)
SELECT count(*) AS rows_changed FROM u;
RESET ROLE;

SET ROLE metabase_app;
SET default_transaction_read_only = on;   -- what the login setting does on connect
\echo '\n13. Metabase login reads the dashboard views (expect counts):'
SELECT (SELECT count(*) FROM mv_closed_deals)       AS closed_deals_rows,
       (SELECT count(*) FROM mv_office_profit_loss) AS pl_rows;
\echo '\n14. Metabase login tries to change data (expect error):'
UPDATE listing SET list_price = 1 WHERE listing_id = :other_listing;
RESET default_transaction_read_only;
RESET ROLE;

SET ROLE analyst_demo;
\echo '\n15. Analyst can query any table and view (expect counts):'
SELECT (SELECT count(*) FROM agent_commission) AS commission_rows,
       (SELECT count(*) FROM v_agent_performance) AS agents;
\echo '\n16. Analyst tries to delete a client (expect error):'
DELETE FROM client WHERE client_id = 1;
RESET ROLE;

ROLLBACK;
\echo '\nDone. Rolled back, no data changed.'
