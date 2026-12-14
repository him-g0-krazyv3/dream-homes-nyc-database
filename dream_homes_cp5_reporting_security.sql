/* =====================================================================
   Dream Homes NYC - Checkpoint 5: reporting + access setup
   APAN 5310 - SQL & Relational Databases
   Target: PostgreSQL 13+ (tested on PostgreSQL 16)

   Run AFTER ../cp3/dream_homes_schema.sql (and the CP4 data load),
   as the database owner (postgres). Safe to run again.

     1. Indexes on the columns reports filter and join on
     2. Materialized views for the dashboard, plus a refresh function
     3. Roles: office staff, agents, read-only (analysts, executives, Metabase)
     4. Row-level security: agents edit only their own listings and deals
   ===================================================================== */


/* ---------------------------------------------------------------------
   1. INDEXES
   The CP3 schema already indexes employee, listing agent, appointments,
   offers by listing and commissions by agent. These add the date and
   office columns the reports filter on, and the FK columns they join on.
   --------------------------------------------------------------------- */
CREATE INDEX IF NOT EXISTS ix_sale_closing_date  ON sale_transaction (closing_date) WHERE status = 'closed';
CREATE INDEX IF NOT EXISTS ix_lease_signed_date  ON lease (signed_date);
CREATE INDEX IF NOT EXISTS ix_lease_application  ON lease (application_id);
CREATE INDEX IF NOT EXISTS ix_listing_office     ON listing (office_id, status);
CREATE INDEX IF NOT EXISTS ix_offer_buyer_agent  ON offer (buyer_agent_id);
CREATE INDEX IF NOT EXISTS ix_commission_office  ON agent_commission (office_id);
CREATE INDEX IF NOT EXISTS ix_commission_sale    ON agent_commission (sale_id);
CREATE INDEX IF NOT EXISTS ix_commission_lease   ON agent_commission (lease_id);
CREATE INDEX IF NOT EXISTS ix_expense_office_date ON office_expense (office_id, expense_date);
CREATE INDEX IF NOT EXISTS ix_feedback_sale      ON client_feedback (sale_id);
CREATE INDEX IF NOT EXISTS ix_feedback_lease     ON client_feedback (lease_id);
CREATE INDEX IF NOT EXISTS ix_feedback_appt      ON client_feedback (appointment_id);


/* ---------------------------------------------------------------------
   2. MATERIALIZED VIEWS
   The three report views from CP3 (v_office_profit_loss,
   v_agent_performance, v_monthly_office_sales) stay as the "live"
   versions for analysts. The mv_ copies below are what Metabase reads:
   they are computed once a night instead of every time a page loads.
   Each one has a unique index so it can be refreshed CONCURRENTLY
   (the dashboard can still be read while it refreshes).
   --------------------------------------------------------------------- */
DROP MATERIALIZED VIEW IF EXISTS mv_office_profit_loss, mv_agent_performance,
                                 mv_monthly_office_sales, mv_closed_deals;

CREATE MATERIALIZED VIEW mv_office_profit_loss AS
SELECT * FROM v_office_profit_loss;
CREATE UNIQUE INDEX ux_mv_pl ON mv_office_profit_loss (office_id, month);

CREATE MATERIALIZED VIEW mv_agent_performance AS
SELECT * FROM v_agent_performance;
CREATE UNIQUE INDEX ux_mv_agent ON mv_agent_performance (agent_id);

CREATE MATERIALIZED VIEW mv_monthly_office_sales AS
SELECT * FROM v_monthly_office_sales;
CREATE UNIQUE INDEX ux_mv_monthly ON mv_monthly_office_sales (office_id, month, deal_type);

-- One row per closed deal (closed sale or signed lease), credited to the
-- listing office. Feeds the KPI tiles, the 12-month trend and the
-- dashboard filters (office, month, sale/rent).
--   closed_date    = sale_transaction.closing_date or lease.signed_date
--   days_on_market = closed_date - listing.listed_date
--   avg_rating     = average client_feedback.rating left on this deal
CREATE MATERIALIZED VIEW mv_closed_deals AS
SELECT 'S' || st.sale_id          AS deal_key,
       'sale'::varchar(4)         AS deal_type,
       li.listing_id, li.office_id, o.office_name, li.listing_agent_id,
       li.listed_date,
       st.closing_date            AS closed_date,
       date_trunc('month', st.closing_date)::date AS closed_month,
       st.closing_date - li.listed_date           AS days_on_market,
       st.sale_price              AS deal_value,
       (SELECT COALESCE(SUM(ac.gross_commission), 0) FROM agent_commission ac
         WHERE ac.sale_id = st.sale_id)           AS commission,
       (SELECT AVG(cf.rating) FROM client_feedback cf
         WHERE cf.sale_id = st.sale_id)           AS avg_rating
FROM sale_transaction st
JOIN offer ofr  ON ofr.offer_id  = st.offer_id
JOIN listing li ON li.listing_id = ofr.listing_id
JOIN office o   ON o.office_id   = li.office_id
WHERE st.status = 'closed'
UNION ALL
SELECT 'L' || l.lease_id, 'rent',
       li.listing_id, li.office_id, o.office_name, li.listing_agent_id,
       li.listed_date,
       l.signed_date,
       date_trunc('month', l.signed_date)::date,
       l.signed_date - li.listed_date,
       l.monthly_rent * ROUND((l.end_date - l.start_date) / 30.0),
       (SELECT COALESCE(SUM(ac.gross_commission), 0) FROM agent_commission ac
         WHERE ac.lease_id = l.lease_id),
       (SELECT AVG(cf.rating) FROM client_feedback cf
         WHERE cf.lease_id = l.lease_id)
FROM lease l
JOIN rental_application ra ON ra.application_id = l.application_id
JOIN listing li            ON li.listing_id     = ra.listing_id
JOIN office o              ON o.office_id       = li.office_id;
CREATE UNIQUE INDEX ux_mv_closed_deals ON mv_closed_deals (deal_key);
CREATE INDEX ix_mv_closed_deals_month  ON mv_closed_deals (closed_month, office_id);

-- Run every night (cron at 2:00 AM: psql -d dream_homes -c "SELECT refresh_report_views();")
CREATE OR REPLACE FUNCTION refresh_report_views() RETURNS void
LANGUAGE plpgsql AS $$
BEGIN
    REFRESH MATERIALIZED VIEW CONCURRENTLY mv_office_profit_loss;
    REFRESH MATERIALIZED VIEW CONCURRENTLY mv_agent_performance;
    REFRESH MATERIALIZED VIEW CONCURRENTLY mv_monthly_office_sales;
    REFRESH MATERIALIZED VIEW CONCURRENTLY mv_closed_deals;
END $$;


/* ---------------------------------------------------------------------
   3. ROLES
   Group roles (NOLOGIN) hold the permissions; each person gets a login
   that is a member of one group.
     dh_office_staff : office managers/admins, full read/write, no deletes
                       on deal history
     dh_agent        : agents, through the web form; RLS limits writes to
                       their own listings and deals (section 4)
     dh_readonly     : analysts (pgAdmin), executives and the Metabase
                       service login; SELECT only, read-only transactions
   Agent logins are named agent_<employee_id> (e.g. agent_7), so the
   database knows which agent is signed in.
   --------------------------------------------------------------------- */
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'dh_office_staff') THEN
        CREATE ROLE dh_office_staff NOLOGIN; END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'dh_agent') THEN
        CREATE ROLE dh_agent NOLOGIN; END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'dh_readonly') THEN
        CREATE ROLE dh_readonly NOLOGIN; END IF;
END $$;

REVOKE ALL ON ALL TABLES IN SCHEMA public FROM PUBLIC;
GRANT USAGE ON SCHEMA public TO dh_office_staff, dh_agent, dh_readonly;

-- Read-only: every table, view and materialized view, nothing else
GRANT SELECT ON ALL TABLES IN SCHEMA public TO dh_readonly;
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT SELECT ON TABLES TO dh_readonly;

-- Office staff: read and write everything
GRANT SELECT, INSERT, UPDATE ON ALL TABLES IN SCHEMA public TO dh_office_staff;
GRANT DELETE ON appointment, appointment_attendee, document, client_preference,
                marketing_campaign, prep_work TO dh_office_staff;
GRANT USAGE ON ALL SEQUENCES IN SCHEMA public TO dh_office_staff, dh_agent;

-- Agents: read the shared data they need, write only the tables of their work
GRANT SELECT ON zip_code, office, employee, agent, lead_source, client, client_role,
                client_preference, neighborhood, point_of_interest, school_district,
                school, property_school, risk_zone, property_risk_zone, hoa, building,
                amenity, building_amenity, property, listing, rental_listing,
                listing_lease_term, listing_price_history, marketing_campaign,
                prep_work, appointment, appointment_attendee, offer,
                sale_transaction, rental_application, lease, deal_stage,
                sale_stage, lease_stage, agent_commission, document,
                client_feedback, v_client_listing_matches
             TO dh_agent;
GRANT INSERT, UPDATE ON client, client_role, client_preference, property, building,
                        listing, rental_listing, listing_lease_term,
                        marketing_campaign, prep_work, appointment,
                        appointment_attendee, offer, sale_transaction,
                        rental_application, lease, sale_stage, lease_stage, document
             TO dh_agent;
-- the price-history trigger writes this table on the agent's behalf
GRANT INSERT ON listing_price_history TO dh_agent;
-- agents never see staff salaries, office expenses or the P&L
REVOKE SELECT ON staff, office_expense FROM dh_agent;

-- Example logins (real passwords are set by the admin, never stored in files)
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'metabase_app') THEN
        CREATE ROLE metabase_app LOGIN IN ROLE dh_readonly; END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'analyst_demo') THEN
        CREATE ROLE analyst_demo LOGIN IN ROLE dh_readonly; END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'staff_demo') THEN
        CREATE ROLE staff_demo LOGIN IN ROLE dh_office_staff; END IF;
END $$;
-- read-only even if someone tries, and a runaway query stops after 2 minutes
ALTER ROLE metabase_app SET default_transaction_read_only = on;
ALTER ROLE analyst_demo SET default_transaction_read_only = on;
ALTER ROLE analyst_demo SET statement_timeout = '2min';

-- One login per agent: agent_<employee_id>
DO $$
DECLARE r record;
BEGIN
    FOR r IN SELECT employee_id FROM agent LOOP
        IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'agent_' || r.employee_id) THEN
            EXECUTE format('CREATE ROLE %I LOGIN IN ROLE dh_agent', 'agent_' || r.employee_id);
        END IF;
    END LOOP;
END $$;


/* ---------------------------------------------------------------------
   4. ROW-LEVEL SECURITY
   Agents can see all listings and showings (they show each other's
   homes), but can only add or change:
     - their own listings (and the rental terms, marketing, prep under them)
     - their own appointments
     - offers they submit as buyer's agent, or offers on their own listings
     - sales and leases on their own listings
   They only see their own commission rows, and offers/deals they are on.
   Office staff and read-only roles get a policy that lets them see all
   rows. The postgres owner (used by the CP4 load) is not affected.
   --------------------------------------------------------------------- */

-- Which agent is signed in: agent_7 -> 7, anyone else -> NULL
CREATE OR REPLACE FUNCTION current_agent_id() RETURNS int
LANGUAGE sql STABLE AS $$
    SELECT CASE WHEN current_user ~ '^agent_[0-9]+$'
                THEN substr(current_user, 7)::int END
$$;

-- Is this listing one of mine?
CREATE OR REPLACE FUNCTION is_my_listing(p_listing_id int) RETURNS boolean
LANGUAGE sql STABLE AS $$
    SELECT EXISTS (SELECT 1 FROM listing
                   WHERE listing_id = p_listing_id
                     AND listing_agent_id = current_agent_id())
$$;

DO $$
DECLARE t text;
BEGIN
    FOR t IN SELECT unnest(ARRAY['listing', 'rental_listing', 'listing_lease_term',
                                 'marketing_campaign', 'prep_work', 'appointment',
                                 'offer', 'sale_transaction', 'rental_application',
                                 'lease', 'agent_commission'])
    LOOP
        EXECUTE format('ALTER TABLE %I ENABLE ROW LEVEL SECURITY', t);
        EXECUTE format('DROP POLICY IF EXISTS staff_all ON %I', t);
        EXECUTE format('DROP POLICY IF EXISTS readonly_all ON %I', t);
        EXECUTE format('CREATE POLICY staff_all ON %I TO dh_office_staff USING (true) WITH CHECK (true)', t);
        EXECUTE format('CREATE POLICY readonly_all ON %I FOR SELECT TO dh_readonly USING (true)', t);
    END LOOP;
END $$;

-- listing: everyone sees all; only the listing agent adds or edits
DROP POLICY IF EXISTS agent_read  ON listing;
DROP POLICY IF EXISTS agent_write ON listing;
DROP POLICY IF EXISTS agent_edit  ON listing;
CREATE POLICY agent_read  ON listing FOR SELECT TO dh_agent USING (true);
CREATE POLICY agent_write ON listing FOR INSERT TO dh_agent
    WITH CHECK (listing_agent_id = current_agent_id());
CREATE POLICY agent_edit  ON listing FOR UPDATE TO dh_agent
    USING (listing_agent_id = current_agent_id())
    WITH CHECK (listing_agent_id = current_agent_id());

-- tables that hang off one listing: same rule through is_my_listing()
DO $$
DECLARE t text;
BEGIN
    FOR t IN SELECT unnest(ARRAY['rental_listing', 'listing_lease_term',
                                 'marketing_campaign', 'prep_work'])
    LOOP
        EXECUTE format('DROP POLICY IF EXISTS agent_read  ON %I', t);
        EXECUTE format('DROP POLICY IF EXISTS agent_write ON %I', t);
        EXECUTE format('DROP POLICY IF EXISTS agent_edit  ON %I', t);
        EXECUTE format('CREATE POLICY agent_read  ON %I FOR SELECT TO dh_agent USING (true)', t);
        EXECUTE format('CREATE POLICY agent_write ON %I FOR INSERT TO dh_agent WITH CHECK (is_my_listing(listing_id))', t);
        EXECUTE format('CREATE POLICY agent_edit  ON %I FOR UPDATE TO dh_agent USING (is_my_listing(listing_id)) WITH CHECK (is_my_listing(listing_id))', t);
    END LOOP;
END $$;

-- appointment: everyone sees all (needed for the double-booking check);
-- an agent only books or changes their own
DROP POLICY IF EXISTS agent_read  ON appointment;
DROP POLICY IF EXISTS agent_write ON appointment;
DROP POLICY IF EXISTS agent_edit  ON appointment;
CREATE POLICY agent_read  ON appointment FOR SELECT TO dh_agent USING (true);
CREATE POLICY agent_write ON appointment FOR INSERT TO dh_agent
    WITH CHECK (agent_id = current_agent_id());
CREATE POLICY agent_edit  ON appointment FOR UPDATE TO dh_agent
    USING (agent_id = current_agent_id())
    WITH CHECK (agent_id = current_agent_id());

-- offer: the buyer's agent and the listing agent see and work on it
DROP POLICY IF EXISTS agent_own ON offer;
CREATE POLICY agent_own ON offer TO dh_agent
    USING      (buyer_agent_id = current_agent_id() OR is_my_listing(listing_id))
    WITH CHECK (buyer_agent_id = current_agent_id() OR is_my_listing(listing_id));

-- sale_transaction: the listing agent runs the deal; the buyer's agent can see it
DROP POLICY IF EXISTS agent_read ON sale_transaction;
DROP POLICY IF EXISTS agent_own  ON sale_transaction;
CREATE POLICY agent_read ON sale_transaction FOR SELECT TO dh_agent
    USING (EXISTS (SELECT 1 FROM offer o WHERE o.offer_id = sale_transaction.offer_id));
CREATE POLICY agent_own  ON sale_transaction TO dh_agent
    USING      (EXISTS (SELECT 1 FROM offer o WHERE o.offer_id = sale_transaction.offer_id
                        AND is_my_listing(o.listing_id)))
    WITH CHECK (EXISTS (SELECT 1 FROM offer o WHERE o.offer_id = sale_transaction.offer_id
                        AND is_my_listing(o.listing_id)));

-- rental_application and lease: only on my own rental listings
DROP POLICY IF EXISTS agent_own ON rental_application;
CREATE POLICY agent_own ON rental_application TO dh_agent
    USING (is_my_listing(listing_id)) WITH CHECK (is_my_listing(listing_id));

DROP POLICY IF EXISTS agent_own ON lease;
CREATE POLICY agent_own ON lease TO dh_agent
    USING      (EXISTS (SELECT 1 FROM rental_application ra
                        WHERE ra.application_id = lease.application_id))
    WITH CHECK (EXISTS (SELECT 1 FROM rental_application ra
                        WHERE ra.application_id = lease.application_id));

-- agent_commission: read your own rows only; office staff enter commissions
DROP POLICY IF EXISTS agent_read ON agent_commission;
CREATE POLICY agent_read ON agent_commission FOR SELECT TO dh_agent
    USING (agent_id = current_agent_id());

-- Load the dashboard data now (later it is refreshed every night)
SELECT refresh_report_views();
