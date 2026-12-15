/* =====================================================================
   Dream Homes NYC - small test data set + trigger checks
   Run AFTER dream_homes_schema.sql.
   Statements marked "EXPECT ERROR" are wrapped in DO blocks that catch the
   error and print a NOTICE, so the script runs top to bottom.
   ===================================================================== */

-- ---------- Offices & staff ----------
INSERT INTO zip_code VALUES
    ('10001', 'New York', 'NY'), ('11201', 'Brooklyn', 'NY'),
    ('07030', 'Hoboken',  'NJ'), ('06830', 'Greenwich', 'CT');

INSERT INTO office (office_name, street_address, zip_code, phone, opened_date) VALUES
    ('Manhattan HQ', '350 5th Ave',      '10001', '212-555-0100', '2015-03-01'),
    ('Hoboken',      '100 Washington St','07030', '201-555-0100', '2018-06-15'),
    ('Greenwich',    '20 Greenwich Ave', '06830', '203-555-0100', '2020-01-10');

INSERT INTO employee (office_id, first_name, last_name, email, phone, job_category,
                      employment_type, hire_date) VALUES
    (1, 'Maria', 'Lopez',  'mlopez@dreamhomes.com',  '212-555-0101', 'staff', 'full-time', '2015-03-01'),
    (1, 'James', 'Chen',   'jchen@dreamhomes.com',   '212-555-0102', 'agent', 'full-time', '2016-05-01'),
    (1, 'Aisha', 'Khan',   'akhan@dreamhomes.com',   '212-555-0103', 'agent', 'part-time', '2021-09-01'),
    (2, 'Tom',   'Walsh',  'twalsh@dreamhomes.com',  '201-555-0101', 'agent', 'full-time', '2018-06-15'),
    (2, 'Nina',  'Patel',  'npatel@dreamhomes.com',  '201-555-0102', 'staff', 'part-time', '2019-02-01');

INSERT INTO staff VALUES (1, 'Office Manager', 85000), (5, 'Administrative Assistant', 32000);
INSERT INTO agent VALUES
    (2, 'NY-10301234', 'NY', '2027-05-01', 60.00),
    (3, 'NY-10405678', 'NY', '2026-12-31', 50.00),
    (4, 'NJ-0987654',  'NJ', '2027-08-01', 65.00);

UPDATE office SET manager_employee_id = 1 WHERE office_id = 1;

-- EXPECT ERROR: employee 5 is staff, cannot be an agent
DO $$ BEGIN
    INSERT INTO agent VALUES (5, 'NJ-1111', 'NJ', '2027-01-01', 50);
EXCEPTION WHEN others THEN RAISE NOTICE 'OK (blocked): %', SQLERRM; END $$;

-- EXPECT ERROR: employee 4 works in Hoboken, cannot manage Greenwich
DO $$ BEGIN
    UPDATE office SET manager_employee_id = 4 WHERE office_id = 3;
EXCEPTION WHEN others THEN RAISE NOTICE 'OK (blocked): %', SQLERRM; END $$;

INSERT INTO office_expense (office_id, expense_category, amount, expense_date, vendor) VALUES
    (1, 'rent',      25000, '2026-11-01', 'Empire Realty'),
    (1, 'utilities',  1800, '2026-11-05', 'Con Edison'),
    (2, 'rent',       9000, '2026-11-01', 'Hudson Props');

-- ---------- Clients ----------
INSERT INTO lead_source (source_name, source_type) VALUES
    ('Zillow', 'online'), ('StreetEasy', 'online'),
    ('Past client referral', 'referral'), ('Open house sign-in', 'open house');

INSERT INTO client (first_name, last_name, email, phone, lead_source_id, primary_agent_id) VALUES
    ('Robert', 'King',   'rking@example.com',  '917-555-0001', 3, 2),   -- seller
    ('Emily',  'Park',   'epark@example.com',  '917-555-0002', 1, 2),   -- buyer
    ('Daniel', 'Ruiz',   'druiz@example.com',  '917-555-0003', 2, 3),   -- landlord
    ('Sofia',  'Rossi',  'srossi@example.com', '917-555-0004', 2, 3),   -- renter
    ('Kevin',  'Moore',  'kmoore@example.com', NULL,           4, 4);   -- buyer
INSERT INTO client_role VALUES (1, 'seller'), (2, 'buyer'), (3, 'landlord'),
                               (4, 'renter'), (5, 'buyer'), (1, 'buyer');

-- ---------- Location ----------
INSERT INTO neighborhood (neighborhood_name, city, state, walk_score, transit_score, avg_commute_minutes) VALUES
    ('Chelsea', 'New York', 'NY', 99, 100, 15), ('Brooklyn Heights', 'Brooklyn', 'NY', 97, 98, 25),
    ('Downtown Hoboken', 'Hoboken', 'NJ', 95, 85, 30);
INSERT INTO point_of_interest (neighborhood_id, poi_name, poi_type) VALUES
    (1, 'High Line', 'park'), (1, '23 St (C/E)', 'subway station'),
    (3, 'Hoboken Terminal', 'train station'), (2, 'Brooklyn Bridge Park', 'park');
INSERT INTO school_district (district_name, state, district_rating) VALUES
    ('NYC Geographic District 2', 'NY', 8), ('Hoboken Public Schools', 'NJ', 7);
INSERT INTO school (district_id, school_name, school_type, lowest_grade, highest_grade, rating) VALUES
    (1, 'PS 11 Sarah J. Garnet', 'public', -1, 5, 8), (2, 'Wallace Elementary', 'public', -1, 8, 7);
INSERT INTO risk_zone (zone_type, zone_code, risk_level, source) VALUES
    ('flood', 'AE', 'high', 'FEMA NFHL'), ('flood', 'X', 'low', 'FEMA NFHL'),
    ('storm surge', 'Zone 1', 'very high', 'NYC Emergency Mgmt');

-- ---------- Homes ----------
INSERT INTO hoa (hoa_name, phone) VALUES ('Greenwich Commons HOA', '203-555-0199');
INSERT INTO building (building_name, street_address, zip_code, building_type, year_built,
                      num_floors, num_units) VALUES
    ('The Chelsea Arms', '200 W 23rd St', '10001', 'condo', 2008, 20, 120),
    (NULL, '300 Hudson St', '07030', 'rental', 1925, 5, 10);
INSERT INTO amenity (amenity_name) VALUES ('doorman'), ('gym'), ('elevator'), ('laundry room');
INSERT INTO building_amenity VALUES (1, 1), (1, 2), (1, 3), (2, 4);

INSERT INTO property (street_address, unit_number, zip_code, neighborhood_id, building_id, hoa_id,
                      property_type, bedrooms, bathrooms, square_feet, lot_size_sqft, year_built,
                      hoa_monthly_fee) VALUES
    ('200 W 23rd St', '12B', '10001', 1, 1,    NULL, 'condo',         2, 2.0, 1100, NULL, 2008, 950),
    ('300 Hudson St', '3',   '07030', 3, 2,    NULL, 'apartment',     1, 1.0,  700, NULL, 1925, NULL),
    ('15 Lake Ave',   NULL,  '06830', NULL, NULL, 1, 'single-family', 4, 3.5, 3200, 21780, 1998, 250);
INSERT INTO property_school VALUES (1, 1, 0.40, TRUE), (2, 2, 0.30, TRUE);
INSERT INTO property_risk_zone VALUES (2, 1), (2, 3), (1, 2);

INSERT INTO client_preference (client_id, listing_type, property_type, min_price, max_price,
                               min_bedrooms, school_district_id) VALUES
    (2, 'sale', 'condo', 900000, 1600000, 2, 1),
    (4, 'rent', NULL, NULL, 3500, 1, NULL),
    (5, 'sale', 'single-family', NULL, 2500000, 3, NULL);

-- ---------- Listings ----------
INSERT INTO listing (property_id, listing_agent_id, owner_client_id, listing_type, list_price,
                     listed_date) VALUES
    (1, 2, 1, 'sale', 1500000, '2026-09-01'),
    (2, 3, 3, 'rent',    3200, '2026-10-01'),
    (3, 4, 1, 'sale', 2400000, '2026-11-20');
UPDATE listing SET list_price = 1450000 WHERE listing_id = 1;   -- price cut -> history row

-- EXPECT ERROR: property 1 already has an open listing
DO $$ BEGIN
    INSERT INTO listing (property_id, listing_agent_id, owner_client_id, listing_type, list_price)
    VALUES (1, 3, 1, 'sale', 1400000);
EXCEPTION WHEN others THEN RAISE NOTICE 'OK (blocked): %', SQLERRM; END $$;

INSERT INTO rental_listing (listing_id, security_deposit, available_date, pet_policy, parking_option)
VALUES (2, 3200, '2026-11-01', 'cats only', 'street');
INSERT INTO listing_lease_term VALUES (2, 12), (2, 24);

-- EXPECT ERROR: listing 1 is a sale listing
DO $$ BEGIN
    INSERT INTO rental_listing (listing_id, security_deposit, available_date) VALUES (1, 1, '2026-11-01');
EXCEPTION WHEN others THEN RAISE NOTICE 'OK (blocked): %', SQLERRM; END $$;

INSERT INTO marketing_campaign (listing_id, channel, start_date, end_date, ad_spend, impressions, leads_generated)
VALUES (1, 'StreetEasy', '2026-09-01', '2026-10-01', 1200, 45000, 18),
       (2, 'Zillow',     '2026-10-01', '2026-10-31',  300, 12000,  9);
INSERT INTO prep_work (listing_id, work_type, vendor_name, cost, paid_by, start_date, completed_date)
VALUES (1, 'staging', 'Stage NYC', 4500, 'agency', '2026-08-20', '2026-08-30'),
       (1, 'painting', 'ProPaint',  2200, 'owner',  '2026-08-15', '2026-08-18');

-- ---------- Showings ----------
INSERT INTO appointment (listing_id, agent_id, appointment_type, start_time, end_time, status) VALUES
    (1, 2, 'private showing', '2026-09-10 10:00', '2026-09-10 10:45', 'completed'),
    (1, 2, 'open house',      '2026-09-13 12:00', '2026-09-13 14:00', 'completed'),
    (2, 3, 'private showing', '2026-10-05 18:00', '2026-10-05 18:30', 'completed');

-- EXPECT ERROR: agent 2 is already at the open house 12:00-14:00
DO $$ BEGIN
    INSERT INTO appointment (listing_id, agent_id, appointment_type, start_time, end_time)
    VALUES (2, 2, 'private showing', '2026-09-13 13:30', '2026-09-13 14:15');
EXCEPTION WHEN others THEN RAISE NOTICE 'OK (blocked): %', SQLERRM; END $$;

-- EXPECT ERROR: listing 1 (the home) is already booked then, even with another agent
DO $$ BEGIN
    INSERT INTO appointment (listing_id, agent_id, appointment_type, start_time, end_time)
    VALUES (1, 3, 'private showing', '2026-09-10 10:30', '2026-09-10 11:00');
EXCEPTION WHEN others THEN RAISE NOTICE 'OK (blocked): %', SQLERRM; END $$;

-- A cancelled slot can be re-booked
INSERT INTO appointment (listing_id, agent_id, appointment_type, start_time, end_time, status)
VALUES (2, 3, 'private showing', '2026-10-06 09:00', '2026-10-06 09:30', 'cancelled');
INSERT INTO appointment (listing_id, agent_id, appointment_type, start_time, end_time)
VALUES (2, 3, 'virtual tour',    '2026-10-06 09:00', '2026-10-06 09:30');

INSERT INTO appointment_attendee VALUES
    (1, 2, '2026-09-10 10:02'), (2, 2, '2026-09-13 12:15'), (2, 5, '2026-09-13 12:40'),
    (3, 4, '2026-10-05 18:01');

-- EXPECT ERROR: private showing 1 already has a client
DO $$ BEGIN
    INSERT INTO appointment_attendee VALUES (1, 5, NULL);
EXCEPTION WHEN others THEN RAISE NOTICE 'OK (blocked): %', SQLERRM; END $$;

-- ---------- Sale deal ----------
INSERT INTO offer (listing_id, buyer_client_id, buyer_agent_id, offered_by, offer_amount,
                   earnest_money, financing_type, offer_date) VALUES
    (1, 2, 3, 'buyer', 1350000, 50000, 'conventional', '2026-09-15 09:00');
INSERT INTO offer (listing_id, buyer_client_id, buyer_agent_id, parent_offer_id, offered_by,
                   offer_amount, financing_type, offer_date) VALUES
    (1, 2, 3, 1, 'seller', 1420000, 'conventional', '2026-09-16 09:00'),   -- counter
    (1, 2, 3, 2, 'buyer',  1400000, 'conventional', '2026-09-17 09:00');   -- counter-counter

-- EXPECT ERROR: offers are not allowed on rental listings
DO $$ BEGIN
    INSERT INTO offer (listing_id, buyer_client_id, offered_by, offer_amount, financing_type)
    VALUES (2, 4, 'buyer', 3000, 'cash');
EXCEPTION WHEN others THEN RAISE NOTICE 'OK (blocked): %', SQLERRM; END $$;

INSERT INTO sale_transaction (offer_id, contract_date, scheduled_closing_date, sale_price)
VALUES (3, '2026-09-20', '2026-11-15', 1400000);       -- offer 3 accepted, listing -> pending
-- EXPECT ERROR: stage 9 is a lease stage, not a sale stage
DO $$ BEGIN
    INSERT INTO sale_stage VALUES (1, 9, '2026-09-20', NULL, NULL);
EXCEPTION WHEN others THEN RAISE NOTICE 'OK (blocked): %', SQLERRM; END $$;

INSERT INTO sale_stage VALUES
    (1, 1, '2026-09-20', '2026-09-20', NULL), (1, 3, '2026-09-25', '2026-09-27', 'Minor issues'),
    (1, 8, '2026-11-14', '2026-11-14', NULL);
UPDATE sale_transaction SET status = 'closed', closing_date = '2026-11-14' WHERE sale_id = 1;

INSERT INTO agent_commission (agent_id, sale_id, agent_role, gross_commission, agent_payout, paid_date)
VALUES (2, 1, 'listing agent', 42000, NULL, '2026-11-20'),  -- payout set by trigger (60%)
       (3, 1, 'buyer agent',   42000, NULL, '2026-11-20');  -- 50%

-- ---------- Rental deal ----------
INSERT INTO rental_application (listing_id, applicant_client_id, application_date, annual_income,
                                credit_score, background_check_passed, status, decision_date)
VALUES (2, 4, '2026-10-06', 140000, 742, TRUE, 'screening', NULL);

-- EXPECT ERROR: application not approved yet
DO $$ BEGIN
    INSERT INTO lease (application_id, signed_date, start_date, end_date, monthly_rent, security_deposit)
    VALUES (1, '2026-10-10', '2026-11-01', '2027-10-31', 3200, 3200);
EXCEPTION WHEN others THEN RAISE NOTICE 'OK (blocked): %', SQLERRM; END $$;

UPDATE rental_application SET status = 'approved', decision_date = '2026-10-09' WHERE application_id = 1;
INSERT INTO lease (application_id, signed_date, start_date, end_date, monthly_rent, security_deposit)
VALUES (1, '2026-10-10', '2026-11-01', '2027-10-31', 3200, 3200);     -- listing -> rented
INSERT INTO agent_commission (agent_id, lease_id, agent_role, gross_commission, agent_payout)
SELECT 3, MAX(lease_id), 'leasing agent', 3200, NULL FROM lease;   -- id 1 was used by the blocked insert
INSERT INTO lease_stage (lease_id, stage_id, started_date, completed_date)
SELECT MAX(lease_id), s.stage_id, '2026-10-10', '2026-10-10'
FROM lease, (VALUES (9), (10)) AS s(stage_id) GROUP BY s.stage_id;

-- Office attribution keeps history: agent 3 moves to Hoboken after the deals,
-- but her listing, deals and commissions stay credited to Manhattan HQ (office 1).
UPDATE employee SET office_id = 2 WHERE employee_id = 3;

-- ---------- Documents & feedback ----------
INSERT INTO document (document_type, file_name, file_url, uploaded_by_employee_id, property_id)
VALUES ('disclosure', 'lead_paint.pdf', 'https://files.dreamhomes.com/p1/lead_paint.pdf', 2, 1);
INSERT INTO document (document_type, file_name, file_url, uploaded_by_employee_id, sale_id)
VALUES ('purchase contract', 'contract.pdf', 'https://files.dreamhomes.com/s1/contract.pdf', 1, 1);
INSERT INTO client_feedback (client_id, appointment_id, rating, comments)
VALUES (2, 1, 5, 'Great light, James was very helpful');
INSERT INTO client_feedback (client_id, sale_id, rating) VALUES (1, 1, 5);

-- EXPECT ERROR: client 4 never attended appointment 1
DO $$ BEGIN
    INSERT INTO client_feedback (client_id, appointment_id, rating) VALUES (4, 1, 2);
EXCEPTION WHEN others THEN RAISE NOTICE 'OK (blocked): %', SQLERRM; END $$;

-- ---------- Check results ----------
SELECT listing_id, status, list_price FROM listing ORDER BY listing_id;
SELECT offer_id, offered_by, offer_amount, status FROM offer ORDER BY offer_id;
SELECT * FROM listing_price_history ORDER BY history_id;
SELECT agent_id, office_id, agent_role, gross_commission, agent_payout FROM agent_commission;
SELECT listing_id, listing_agent_id, office_id, status FROM listing ORDER BY listing_id;
SELECT * FROM v_agent_performance;
SELECT * FROM v_monthly_office_sales ORDER BY month;
SELECT office_name, month, commission_income, agent_payouts, office_expenses,
       staff_salaries, marketing_spend, prep_costs, net_profit
FROM v_office_profit_loss ORDER BY month, office_id;
SELECT * FROM v_client_listing_matches;
