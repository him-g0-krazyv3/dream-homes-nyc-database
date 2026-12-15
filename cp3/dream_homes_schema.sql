/* =====================================================================
   Dream Homes NYC - Database Schema (Project Checkpoint 3)
   APAN 5310 - SQL & Relational Databases
   Target: PostgreSQL 13+ (tested on PostgreSQL 16)

   40 tables in 3NF, grouped in 7 areas:
     A. Offices & staff      zip_code, office, office_expense, employee, agent, staff
     B. Clients              lead_source, client, client_role, client_preference
     C. Location data        neighborhood, point_of_interest, school_district, school,
                             property_school, risk_zone, property_risk_zone
     D. Homes & buildings    hoa, building, amenity, building_amenity, property
     E. Listings             listing, rental_listing, listing_lease_term,
                             listing_price_history, marketing_campaign, prep_work
     F. Showings             appointment, appointment_attendee
     G. Deals                offer, sale_transaction, rental_application, lease,
                             deal_stage, sale_stage, lease_stage,
                             agent_commission, document, client_feedback

   Then: triggers (section H), reporting views (section I),
   and lookup seed data (section J).
   Run the whole file at once; it drops and recreates everything.
   ===================================================================== */

DROP VIEW IF EXISTS v_office_profit_loss, v_agent_performance,
                    v_monthly_office_sales, v_client_listing_matches CASCADE;

DROP TABLE IF EXISTS
    client_feedback, document, agent_commission, lease, rental_application,
    lease_stage, sale_stage, deal_stage, sale_escrow_stage, escrow_stage,
    sale_transaction, offer,
    appointment_attendee, appointment,
    prep_work, marketing_campaign, listing_price_history, listing_lease_term,
    rental_listing, listing,
    property, building_amenity, amenity, building, hoa,
    property_risk_zone, risk_zone, property_school, school, school_district,
    point_of_interest, neighborhood,
    client_preference, client_role, client, lead_source,
    staff, agent, employee, office_expense, office, zip_code
CASCADE;


/* =====================================================================
   A. OFFICES & STAFF  (Req. 1, 2, 3)
   ===================================================================== */

-- zip_code -> city, state is a functional dependency, so it gets its own
-- table instead of repeating city/state on every address (3NF).
CREATE TABLE zip_code (
    zip_code    char(5),
    city        varchar(50)  NOT NULL,
    state       char(2)      NOT NULL,
    PRIMARY KEY (zip_code),
    CHECK (state IN ('NY', 'NJ', 'CT')),
    CHECK (zip_code ~ '^[0-9]{5}$')
);

CREATE TABLE office (
    office_id           serial,
    office_name         varchar(100) NOT NULL UNIQUE,
    street_address      varchar(150) NOT NULL,
    zip_code            char(5)      NOT NULL,
    phone               varchar(20)  NOT NULL,
    opened_date         date,
    manager_employee_id int UNIQUE,          -- one manager per office, one office per manager;
                                             -- FK added after employee exists (see below)
    PRIMARY KEY (office_id),
    FOREIGN KEY (zip_code) REFERENCES zip_code (zip_code)
);

CREATE TABLE office_expense (
    expense_id          serial,
    office_id           int           NOT NULL,
    expense_category    varchar(20)   NOT NULL,
    amount              numeric(12,2) NOT NULL,
    expense_date        date          NOT NULL,
    vendor              varchar(100),
    description         varchar(255),
    PRIMARY KEY (expense_id),
    FOREIGN KEY (office_id) REFERENCES office (office_id),
    CHECK (expense_category IN ('rent', 'utilities', 'supplies', 'technology',
                                'insurance', 'maintenance', 'travel', 'other')),
    CHECK (amount > 0)
);

-- Supertype for everyone on the payroll. Agents and non-agent staff are
-- subtypes (1:1 tables below) so agent-only columns are never NULL for staff.
CREATE TABLE employee (
    employee_id         serial,
    office_id           int          NOT NULL,   -- home office
    first_name          varchar(50)  NOT NULL,
    last_name           varchar(50)  NOT NULL,
    email               varchar(100) NOT NULL UNIQUE,
    phone               varchar(20),
    job_category        varchar(5)   NOT NULL,   -- agent or non-agent staff
    employment_type     varchar(9)   NOT NULL,   -- full-time or part-time
    hire_date           date         NOT NULL,
    termination_date    date,                    -- NULL = currently active
                                                 -- (active/terminated is derived from
                                                 --  this date, so it is not stored twice)
    PRIMARY KEY (employee_id),
    FOREIGN KEY (office_id) REFERENCES office (office_id),
    CHECK (job_category IN ('agent', 'staff')),
    CHECK (employment_type IN ('full-time', 'part-time')),
    CHECK (email LIKE '%_@_%._%'),
    CHECK (termination_date IS NULL OR termination_date >= hire_date)
);

-- office <-> employee is a two-way relationship (employee works at an office,
-- an office is managed by an employee). employee needs office to exist first,
-- so the manager FK is added here, after both tables exist. Load order:
-- 1) insert office with manager NULL, 2) insert employees, 3) UPDATE office
-- to set the manager. Trigger H2 checks the manager works at that office.
ALTER TABLE office
    ADD FOREIGN KEY (manager_employee_id) REFERENCES employee (employee_id);

CREATE TABLE agent (
    employee_id          int,
    license_number       varchar(20)  NOT NULL,
    license_state        char(2)      NOT NULL,
    license_expiration   date         NOT NULL,
    commission_split_pct numeric(5,2) NOT NULL,  -- agent's share of gross commission
    PRIMARY KEY (employee_id),
    UNIQUE (license_state, license_number),   -- license numbers are issued per state
    FOREIGN KEY (employee_id) REFERENCES employee (employee_id) ON DELETE CASCADE,
    CHECK (license_state IN ('NY', 'NJ', 'CT')),
    CHECK (commission_split_pct BETWEEN 0 AND 100)
);

CREATE TABLE staff (
    employee_id     int,
    job_title       varchar(50)   NOT NULL,
    annual_salary   numeric(10,2) NOT NULL,
    PRIMARY KEY (employee_id),
    FOREIGN KEY (employee_id) REFERENCES employee (employee_id) ON DELETE CASCADE,
    CHECK (annual_salary >= 0)
);


/* =====================================================================
   B. CLIENTS  (Req. 5, 6, 19)
   ===================================================================== */

CREATE TABLE lead_source (
    lead_source_id  serial,
    source_name     varchar(50) NOT NULL UNIQUE,     -- e.g. 'Zillow', 'Open house sign-in'
    source_type     varchar(15) NOT NULL,
    PRIMARY KEY (lead_source_id),
    CHECK (source_type IN ('referral', 'online', 'walk-in', 'open house',
                           'advertising', 'other'))
);

CREATE TABLE client (
    client_id           serial,
    first_name          varchar(50)  NOT NULL,
    last_name           varchar(50)  NOT NULL,
    email               varchar(100) UNIQUE,
    phone               varchar(20),
    lead_source_id      int,
    primary_agent_id    int,
    created_at          timestamp    NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (client_id),
    FOREIGN KEY (lead_source_id)   REFERENCES lead_source (lead_source_id),
    FOREIGN KEY (primary_agent_id) REFERENCES agent (employee_id),
    CHECK (email IS NOT NULL OR phone IS NOT NULL),
    CHECK (email IS NULL OR email LIKE '%_@_%._%')
);

-- A client can be a buyer AND a seller (multi-valued attribute -> own table)
CREATE TABLE client_role (
    client_id   int,
    role_type   varchar(8),
    PRIMARY KEY (client_id, role_type),
    FOREIGN KEY (client_id) REFERENCES client (client_id) ON DELETE CASCADE,
    CHECK (role_type IN ('buyer', 'seller', 'renter', 'landlord'))
);


/* =====================================================================
   C. LOCATION DATA  (Req. 16, 17, 18)
   ===================================================================== */

CREATE TABLE neighborhood (
    neighborhood_id     serial,
    neighborhood_name   varchar(60) NOT NULL,
    city                varchar(50) NOT NULL,
    state               char(2)     NOT NULL,
    walk_score          smallint,
    transit_score       smallint,
    avg_commute_minutes smallint,           -- avg commute to Midtown Manhattan
    PRIMARY KEY (neighborhood_id),
    UNIQUE (neighborhood_name, city, state),
    CHECK (state IN ('NY', 'NJ', 'CT')),
    CHECK (walk_score    BETWEEN 0 AND 100),
    CHECK (transit_score BETWEEN 0 AND 100),
    CHECK (avg_commute_minutes > 0)
);

CREATE TABLE point_of_interest (
    poi_id          serial,
    neighborhood_id int          NOT NULL,
    poi_name        varchar(100) NOT NULL,
    poi_type        varchar(15)  NOT NULL,
    street_address  varchar(150),
    PRIMARY KEY (poi_id),
    FOREIGN KEY (neighborhood_id) REFERENCES neighborhood (neighborhood_id),
    CHECK (poi_type IN ('grocery', 'park', 'hospital', 'subway station',
                        'train station', 'bus stop', 'gym', 'pharmacy', 'other'))
);

CREATE TABLE school_district (
    district_id     serial,
    district_name   varchar(100) NOT NULL,
    state           char(2)      NOT NULL,
    district_rating smallint,                   -- 1-10
    PRIMARY KEY (district_id),
    UNIQUE (district_name, state),
    CHECK (state IN ('NY', 'NJ', 'CT')),
    CHECK (district_rating BETWEEN 1 AND 10)
);

CREATE TABLE school (
    school_id       serial,
    district_id     int          NOT NULL,
    school_name     varchar(100) NOT NULL,
    school_type     varchar(7)   NOT NULL,
    lowest_grade    smallint     NOT NULL,      -- -1 = Pre-K, 0 = K
    highest_grade   smallint     NOT NULL,
    rating          smallint,                   -- 1-10
    PRIMARY KEY (school_id),
    FOREIGN KEY (district_id) REFERENCES school_district (district_id),
    CHECK (school_type IN ('public', 'charter', 'private')),
    CHECK (lowest_grade BETWEEN -1 AND 12),
    CHECK (highest_grade BETWEEN -1 AND 12),
    CHECK (lowest_grade <= highest_grade),
    CHECK (rating BETWEEN 1 AND 10)
);

CREATE TABLE risk_zone (
    zone_id     serial,
    zone_type   varchar(12) NOT NULL,
    zone_code   varchar(10) NOT NULL,           -- e.g. FEMA flood zone 'AE'
    risk_level  varchar(9)  NOT NULL,
    source      varchar(60) NOT NULL,           -- e.g. 'FEMA NFHL'
    PRIMARY KEY (zone_id),
    UNIQUE (zone_type, zone_code, source),
    CHECK (zone_type IN ('flood', 'wildfire', 'storm surge', 'hurricane', 'other')),
    CHECK (risk_level IN ('low', 'moderate', 'high', 'very high'))
);


/* =====================================================================
   D. HOMES & BUILDINGS  (Req. 4, 14)
   ===================================================================== */

CREATE TABLE hoa (
    hoa_id      serial,
    hoa_name    varchar(100) NOT NULL UNIQUE,
    phone       varchar(20),
    email       varchar(100),
    PRIMARY KEY (hoa_id)
);

CREATE TABLE building (
    building_id     serial,
    building_name   varchar(100),
    street_address  varchar(150) NOT NULL,
    zip_code        char(5)      NOT NULL,
    building_type   varchar(6)   NOT NULL,
    year_built      smallint,
    num_floors      smallint,
    num_units       smallint,
    hoa_id          int,
    PRIMARY KEY (building_id),
    UNIQUE (street_address, zip_code),
    FOREIGN KEY (zip_code) REFERENCES zip_code (zip_code),
    FOREIGN KEY (hoa_id)   REFERENCES hoa (hoa_id),
    CHECK (building_type IN ('condo', 'co-op', 'rental', 'mixed')),
    CHECK (year_built BETWEEN 1700 AND 2100),
    CHECK (num_floors > 0),
    CHECK (num_units > 0)
);

CREATE TABLE amenity (
    amenity_id      serial,
    amenity_name    varchar(50) NOT NULL UNIQUE,  -- doorman, gym, elevator, pool...
    PRIMARY KEY (amenity_id)
);

CREATE TABLE building_amenity (
    building_id int,
    amenity_id  int,
    PRIMARY KEY (building_id, amenity_id),
    FOREIGN KEY (building_id) REFERENCES building (building_id) ON DELETE CASCADE,
    FOREIGN KEY (amenity_id)  REFERENCES amenity (amenity_id)
);

CREATE TABLE property (
    property_id     serial,
    street_address  varchar(150)  NOT NULL,
    unit_number     varchar(10),
    zip_code        char(5)       NOT NULL,
    neighborhood_id int,
    building_id     int,                        -- NULL for houses
    hoa_id          int,                        -- HOA for houses/townhouses
    property_type   varchar(15)   NOT NULL,
    bedrooms        smallint      NOT NULL,
    bathrooms       numeric(3,1)  NOT NULL,     -- allows half baths (2.5)
    square_feet     int,
    lot_size_sqft   int,
    year_built      smallint,
    floor_plan_url  varchar(500),
    hoa_monthly_fee numeric(8,2),               -- per-unit fee (HOA/common charges)
    PRIMARY KEY (property_id),
    FOREIGN KEY (zip_code)        REFERENCES zip_code (zip_code),
    FOREIGN KEY (neighborhood_id) REFERENCES neighborhood (neighborhood_id),
    FOREIGN KEY (building_id)     REFERENCES building (building_id),
    FOREIGN KEY (hoa_id)          REFERENCES hoa (hoa_id),
    CHECK (property_type IN ('single-family', 'townhouse', 'condo',
                             'co-op', 'apartment', 'multi-family')),
    CHECK (bedrooms >= 0),                      -- 0 = studio
    CHECK (bathrooms >= 0 AND bathrooms * 2 = floor(bathrooms * 2)),
    CHECK (square_feet > 0),
    CHECK (lot_size_sqft >= 0),
    CHECK (year_built BETWEEN 1700 AND 2100),
    CHECK (hoa_monthly_fee >= 0),
    -- a property gets its HOA either directly or through its building, not both
    CHECK (building_id IS NULL OR hoa_id IS NULL)
);

-- One row per address + unit. COALESCE makes houses (unit_number NULL) unique
-- too, since a plain UNIQUE treats NULLs as different values.
CREATE UNIQUE INDEX ux_property_address
    ON property (street_address, COALESCE(unit_number, ''), zip_code);

-- Schools serving a property (M:N)
CREATE TABLE property_school (
    property_id     int,
    school_id       int,
    distance_miles  numeric(4,2),
    is_zoned        boolean NOT NULL DEFAULT FALSE,   -- zoned (assigned) school?
    PRIMARY KEY (property_id, school_id),
    FOREIGN KEY (property_id) REFERENCES property (property_id) ON DELETE CASCADE,
    FOREIGN KEY (school_id)   REFERENCES school (school_id),
    CHECK (distance_miles >= 0)
);

-- Risk zones a property falls in (M:N)
CREATE TABLE property_risk_zone (
    property_id int,
    zone_id     int,
    PRIMARY KEY (property_id, zone_id),
    FOREIGN KEY (property_id) REFERENCES property (property_id) ON DELETE CASCADE,
    FOREIGN KEY (zone_id)     REFERENCES risk_zone (zone_id)
);

-- (Area B) Client search criteria; a client may have several saved searches.
-- Created here because it references neighborhood and school_district.
CREATE TABLE client_preference (
    preference_id           serial,
    client_id               int          NOT NULL,
    listing_type            varchar(4)   NOT NULL,
    property_type           varchar(15),          -- NULL = any type
    min_price               numeric(12,2),
    max_price               numeric(12,2),
    min_bedrooms            smallint,
    min_bathrooms           numeric(3,1),
    neighborhood_id         int,
    school_district_id      int,
    created_at              timestamp    NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (preference_id),
    FOREIGN KEY (client_id)          REFERENCES client (client_id) ON DELETE CASCADE,
    FOREIGN KEY (neighborhood_id)    REFERENCES neighborhood (neighborhood_id),
    FOREIGN KEY (school_district_id) REFERENCES school_district (district_id),
    CHECK (listing_type IN ('sale', 'rent')),
    CHECK (property_type IN ('single-family', 'townhouse', 'condo',
                             'co-op', 'apartment', 'multi-family')),
    CHECK (min_price >= 0),
    CHECK (max_price IS NULL OR min_price IS NULL OR max_price >= min_price),
    CHECK (min_bedrooms >= 0),
    CHECK (min_bathrooms >= 0)
);


/* =====================================================================
   E. LISTINGS  (Req. 4, 15, 20, 21, 22)
   ===================================================================== */

-- One row per time a property goes on the market. list_price is the asking
-- price for a sale or the monthly rent for a rental.
CREATE TABLE listing (
    listing_id          serial,
    property_id         int           NOT NULL,
    listing_agent_id    int           NOT NULL,
    office_id           int           NOT NULL,   -- listing office credited with the
                                                  -- deal (set by trigger H11)
    owner_client_id     int           NOT NULL,   -- seller or landlord
    listing_type        varchar(4)    NOT NULL,
    list_price          numeric(12,2) NOT NULL,
    status              varchar(11)   NOT NULL DEFAULT 'active',  -- 11 fits 'coming soon'
    listed_date         date          NOT NULL DEFAULT CURRENT_DATE,
    expiration_date     date,
    description         varchar(2000),
    PRIMARY KEY (listing_id),
    FOREIGN KEY (property_id)      REFERENCES property (property_id),
    FOREIGN KEY (listing_agent_id) REFERENCES agent (employee_id),
    FOREIGN KEY (office_id)        REFERENCES office (office_id),
    FOREIGN KEY (owner_client_id)  REFERENCES client (client_id),
    CHECK (listing_type IN ('sale', 'rent')),
    CHECK (list_price > 0),
    CHECK (status IN ('coming soon', 'active', 'pending', 'sold', 'rented',
                      'withdrawn', 'expired')),
    CHECK (status <> 'sold'   OR listing_type = 'sale'),
    CHECK (status <> 'rented' OR listing_type = 'rent'),
    CHECK (expiration_date IS NULL OR expiration_date > listed_date)
);

-- A property can only be on the market once at a time
CREATE UNIQUE INDEX ux_listing_one_open_per_property
    ON listing (property_id)
    WHERE status IN ('coming soon', 'active', 'pending');

-- Rental-only terms and policies (1:1 subtype of listing)
CREATE TABLE rental_listing (
    listing_id          int,
    security_deposit    numeric(10,2) NOT NULL,
    broker_fee          numeric(10,2) NOT NULL DEFAULT 0,
    available_date      date          NOT NULL,
    furnished           boolean       NOT NULL DEFAULT FALSE,
    pet_policy          varchar(14)   NOT NULL DEFAULT 'no pets',
    smoking_allowed     boolean       NOT NULL DEFAULT FALSE,
    parking_option      varchar(16)   NOT NULL DEFAULT 'none',
    utilities_included  boolean       NOT NULL DEFAULT FALSE,
    PRIMARY KEY (listing_id),
    FOREIGN KEY (listing_id) REFERENCES listing (listing_id) ON DELETE CASCADE,
    CHECK (security_deposit >= 0),
    CHECK (broker_fee >= 0),
    CHECK (pet_policy IN ('no pets', 'cats only', 'dogs only', 'cats and dogs',
                          'case by case')),
    CHECK (parking_option IN ('none', 'street', 'garage included',
                              'garage extra', 'driveway'))
);

-- Lease lengths offered for a rental (multi-valued attribute -> own table)
CREATE TABLE listing_lease_term (
    listing_id      int,
    term_months     smallint,
    PRIMARY KEY (listing_id, term_months),
    FOREIGN KEY (listing_id) REFERENCES rental_listing (listing_id) ON DELETE CASCADE,
    CHECK (term_months BETWEEN 1 AND 60)
);

-- Filled automatically by trigger trg_listing_price_history
CREATE TABLE listing_price_history (
    history_id      serial,
    listing_id      int           NOT NULL,
    old_price       numeric(12,2),            -- NULL for the first price
    new_price       numeric(12,2) NOT NULL,
    changed_at      timestamp     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (history_id),
    FOREIGN KEY (listing_id) REFERENCES listing (listing_id) ON DELETE CASCADE,
    CHECK (new_price > 0)
);

CREATE TABLE marketing_campaign (
    campaign_id     serial,
    listing_id      int           NOT NULL,
    channel         varchar(15)   NOT NULL,
    start_date      date          NOT NULL,
    end_date        date,
    ad_spend        numeric(10,2) NOT NULL DEFAULT 0,
    impressions     int,
    leads_generated int,
    PRIMARY KEY (campaign_id),
    FOREIGN KEY (listing_id) REFERENCES listing (listing_id),
    CHECK (channel IN ('Zillow', 'StreetEasy', 'Realtor.com', 'Instagram',
                       'Facebook', 'Google Ads', 'print', 'email', 'other')),
    CHECK (end_date IS NULL OR end_date >= start_date),
    CHECK (ad_spend >= 0),
    CHECK (impressions >= 0),
    CHECK (leads_generated >= 0)
);

-- Repairs, staging, etc. before a listing goes live
CREATE TABLE prep_work (
    prep_id         serial,
    listing_id      int           NOT NULL,
    work_type       varchar(12)   NOT NULL,
    vendor_name     varchar(100),
    cost            numeric(10,2) NOT NULL,
    paid_by         varchar(6)    NOT NULL DEFAULT 'owner',
    start_date      date          NOT NULL,
    completed_date  date,
    PRIMARY KEY (prep_id),
    FOREIGN KEY (listing_id) REFERENCES listing (listing_id),
    CHECK (work_type IN ('repair', 'staging', 'cleaning', 'painting',
                         'photography', 'landscaping', 'inspection', 'other')),
    CHECK (cost >= 0),
    CHECK (paid_by IN ('owner', 'agency')),
    CHECK (completed_date IS NULL OR completed_date >= start_date)
);


/* =====================================================================
   F. SHOWINGS, APPOINTMENTS & OPEN HOUSES  (Req. 13)
   ===================================================================== */

CREATE TABLE appointment (
    appointment_id      serial,
    listing_id          int         NOT NULL,
    agent_id            int         NOT NULL,
    appointment_type    varchar(15) NOT NULL,
    start_time          timestamp   NOT NULL,
    end_time            timestamp   NOT NULL,
    status              varchar(9)  NOT NULL DEFAULT 'scheduled',
    PRIMARY KEY (appointment_id),
    FOREIGN KEY (listing_id) REFERENCES listing (listing_id),
    FOREIGN KEY (agent_id)   REFERENCES agent (employee_id),
    CHECK (appointment_type IN ('private showing', 'open house', 'virtual tour')),
    CHECK (status IN ('scheduled', 'completed', 'cancelled', 'no-show')),
    CHECK (end_time > start_time)
);

-- Clients at a showing (one) or open house (many)
CREATE TABLE appointment_attendee (
    appointment_id  int,
    client_id       int,
    signed_in_at    timestamp,                  -- NULL until they show up
    PRIMARY KEY (appointment_id, client_id),
    FOREIGN KEY (appointment_id) REFERENCES appointment (appointment_id) ON DELETE CASCADE,
    FOREIGN KEY (client_id)      REFERENCES client (client_id)
);


/* =====================================================================
   G. DEALS: OFFERS, SALES, RENTALS, COMMISSIONS  (Req. 7-12, 23)
   ===================================================================== */

-- Offers and counteroffers. A counteroffer points to the offer it answers.
CREATE TABLE offer (
    offer_id            serial,
    listing_id          int           NOT NULL,
    buyer_client_id     int           NOT NULL,
    buyer_agent_id      int,                       -- NULL if buyer is unrepresented
    parent_offer_id     int,                       -- NULL for the opening offer
    offered_by          varchar(6)    NOT NULL,
    offer_amount        numeric(12,2) NOT NULL,
    earnest_money       numeric(10,2),
    financing_type      varchar(12)   NOT NULL,
    offer_date          timestamp     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    expiration_date     timestamp,
    status              varchar(9)    NOT NULL DEFAULT 'submitted',
    PRIMARY KEY (offer_id),
    FOREIGN KEY (listing_id)      REFERENCES listing (listing_id),
    FOREIGN KEY (buyer_client_id) REFERENCES client (client_id),
    FOREIGN KEY (buyer_agent_id)  REFERENCES agent (employee_id),
    FOREIGN KEY (parent_offer_id) REFERENCES offer (offer_id),
    CHECK (offered_by IN ('buyer', 'seller')),
    CHECK (offered_by = 'buyer' OR parent_offer_id IS NOT NULL),  -- seller only counters
    CHECK (offer_amount > 0),
    CHECK (earnest_money >= 0),
    CHECK (financing_type IN ('cash', 'conventional', 'FHA', 'VA', 'jumbo', 'other')),
    CHECK (expiration_date IS NULL OR expiration_date > offer_date),
    CHECK (status IN ('submitted', 'countered', 'accepted', 'rejected',
                      'withdrawn', 'expired'))
);

-- A sale deal: starts when an offer is accepted (in escrow), ends closed or cancelled
CREATE TABLE sale_transaction (
    sale_id                 serial,
    offer_id                int           NOT NULL UNIQUE,   -- the accepted offer
    contract_date           date          NOT NULL,
    scheduled_closing_date  date,
    closing_date            date,
    sale_price              numeric(12,2) NOT NULL,
    status                  varchar(9)    NOT NULL DEFAULT 'in escrow',
    PRIMARY KEY (sale_id),
    FOREIGN KEY (offer_id) REFERENCES offer (offer_id),
    CHECK (sale_price > 0),
    CHECK (status IN ('in escrow', 'closed', 'cancelled')),
    CHECK (status <> 'closed' OR closing_date IS NOT NULL),
    CHECK (closing_date IS NULL OR closing_date >= contract_date),
    CHECK (scheduled_closing_date IS NULL OR scheduled_closing_date >= contract_date)
);

CREATE TABLE rental_application (
    application_id          serial,
    listing_id              int           NOT NULL,
    applicant_client_id     int           NOT NULL,
    application_date        date          NOT NULL DEFAULT CURRENT_DATE,
    annual_income           numeric(12,2) NOT NULL,
    credit_score            smallint,
    background_check_passed boolean,                  -- NULL = not run yet
    status                  varchar(9)    NOT NULL DEFAULT 'submitted',
    decision_date           date,
    PRIMARY KEY (application_id),
    UNIQUE (listing_id, applicant_client_id),
    FOREIGN KEY (listing_id)          REFERENCES rental_listing (listing_id),
    FOREIGN KEY (applicant_client_id) REFERENCES client (client_id),
    CHECK (annual_income >= 0),
    CHECK (credit_score BETWEEN 300 AND 850),
    CHECK (status IN ('submitted', 'screening', 'approved', 'denied', 'withdrawn')),
    CHECK (decision_date IS NULL OR decision_date >= application_date)
);

-- Tenant and listing come from the application, so they are not repeated here.
-- A renewal is a new lease row that points to the lease it renews.
CREATE TABLE lease (
    lease_id            serial,
    application_id      int           NOT NULL,
    previous_lease_id   int           UNIQUE,     -- set when this lease is a renewal
    signed_date         date          NOT NULL,
    start_date          date          NOT NULL,
    end_date            date          NOT NULL,
    monthly_rent        numeric(10,2) NOT NULL,
    security_deposit    numeric(10,2) NOT NULL DEFAULT 0,
    status              varchar(10)   NOT NULL DEFAULT 'active',
    PRIMARY KEY (lease_id),
    FOREIGN KEY (application_id)    REFERENCES rental_application (application_id),
    FOREIGN KEY (previous_lease_id) REFERENCES lease (lease_id),
    CHECK (end_date > start_date),
    CHECK (signed_date <= start_date),
    CHECK (monthly_rent > 0),
    CHECK (security_deposit >= 0),
    CHECK (status IN ('active', 'ended', 'terminated'))
);

-- Lookup: the ordered steps of a deal, separately for sales (escrow) and
-- leases (seeded in section J).
CREATE TABLE deal_stage (
    stage_id    smallint,
    deal_type   varchar(5)  NOT NULL,
    stage_name  varchar(40) NOT NULL,
    stage_order smallint    NOT NULL,
    PRIMARY KEY (stage_id),
    UNIQUE (deal_type, stage_name),
    UNIQUE (deal_type, stage_order),
    CHECK (deal_type IN ('sale', 'lease')),
    CHECK (stage_order > 0)
);

-- Progress of a sale through its contract/escrow stages (Req. 11)
CREATE TABLE sale_stage (
    sale_id         int,
    stage_id        smallint,
    started_date    date NOT NULL,
    completed_date  date,
    notes           varchar(500),
    PRIMARY KEY (sale_id, stage_id),
    FOREIGN KEY (sale_id)  REFERENCES sale_transaction (sale_id) ON DELETE CASCADE,
    FOREIGN KEY (stage_id) REFERENCES deal_stage (stage_id),
    CHECK (completed_date IS NULL OR completed_date >= started_date)
);

-- Progress of a lease through its stages (deposit, move-in...)
CREATE TABLE lease_stage (
    lease_id        int,
    stage_id        smallint,
    started_date    date NOT NULL,
    completed_date  date,
    notes           varchar(500),
    PRIMARY KEY (lease_id, stage_id),
    FOREIGN KEY (lease_id) REFERENCES lease (lease_id) ON DELETE CASCADE,
    FOREIGN KEY (stage_id) REFERENCES deal_stage (stage_id),
    CHECK (completed_date IS NULL OR completed_date >= started_date)
);

-- Commission earned per agent per deal; feeds the P&L and agent reports.
-- Several agents can share one deal (listing agent + buyer agent).
-- office_id = office credited with this commission, copied from the agent's
-- office when the row is created, so history stays right if the agent moves.
-- Exactly one of sale_id / lease_id is set.
CREATE TABLE agent_commission (
    commission_id       serial,
    agent_id            int           NOT NULL,
    sale_id             int,
    lease_id            int,
    office_id           int           NOT NULL,   -- set by trigger H11
    agent_role          varchar(13)   NOT NULL,
    gross_commission    numeric(12,2) NOT NULL,   -- this side's total, earned by Dream Homes
    agent_payout        numeric(12,2) NOT NULL,   -- agent's share (set by trigger)
    paid_date           date,
    PRIMARY KEY (commission_id),
    FOREIGN KEY (agent_id)  REFERENCES agent (employee_id),
    FOREIGN KEY (office_id) REFERENCES office (office_id),
    FOREIGN KEY (sale_id)   REFERENCES sale_transaction (sale_id),
    FOREIGN KEY (lease_id) REFERENCES lease (lease_id),
    CHECK (num_nonnulls(sale_id, lease_id) = 1),
    CHECK (agent_role IN ('listing agent', 'buyer agent', 'leasing agent')),
    CHECK (gross_commission >= 0),
    CHECK (agent_payout BETWEEN 0 AND gross_commission),
    UNIQUE (agent_id, sale_id, agent_role),
    UNIQUE (agent_id, lease_id, agent_role)
);

-- Disclosures, inspections, contracts... Each document belongs to exactly
-- one of: a property, a sale, or a lease.
CREATE TABLE document (
    document_id             serial,
    document_type           varchar(17)  NOT NULL,
    file_name               varchar(255) NOT NULL,
    file_url                varchar(500) NOT NULL,
    uploaded_at             timestamp    NOT NULL DEFAULT CURRENT_TIMESTAMP,
    uploaded_by_employee_id int          NOT NULL,
    property_id             int,
    sale_id                 int,
    lease_id                int,
    PRIMARY KEY (document_id),
    FOREIGN KEY (uploaded_by_employee_id) REFERENCES employee (employee_id),
    FOREIGN KEY (property_id) REFERENCES property (property_id),
    FOREIGN KEY (sale_id)     REFERENCES sale_transaction (sale_id),
    FOREIGN KEY (lease_id)    REFERENCES lease (lease_id),
    CHECK (num_nonnulls(property_id, sale_id, lease_id) = 1),
    CHECK (document_type IN ('disclosure', 'inspection report', 'appraisal',
                             'purchase contract', 'lease agreement',
                             'title report', 'floor plan', 'other'))
);

-- Ratings after a showing (must have attended it), a sale, or a lease
CREATE TABLE client_feedback (
    feedback_id     serial,
    client_id       int       NOT NULL,
    appointment_id  int,
    sale_id         int,
    lease_id        int,
    rating          smallint  NOT NULL,
    comments        varchar(1000),
    submitted_at    timestamp NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (feedback_id),
    FOREIGN KEY (client_id) REFERENCES client (client_id),
    FOREIGN KEY (appointment_id, client_id)
        REFERENCES appointment_attendee (appointment_id, client_id),
    FOREIGN KEY (sale_id)   REFERENCES sale_transaction (sale_id),
    FOREIGN KEY (lease_id)  REFERENCES lease (lease_id),
    CHECK (num_nonnulls(appointment_id, sale_id, lease_id) = 1),
    CHECK (rating BETWEEN 1 AND 5)
);

-- Helpful indexes on FK columns used in joins/reports
CREATE INDEX ix_employee_office      ON employee (office_id);
CREATE INDEX ix_listing_agent        ON listing (listing_agent_id);
CREATE INDEX ix_appointment_agent    ON appointment (agent_id, start_time);
CREATE INDEX ix_appointment_listing  ON appointment (listing_id, start_time);
CREATE INDEX ix_offer_listing        ON offer (listing_id);
CREATE INDEX ix_commission_agent     ON agent_commission (agent_id);


/* =====================================================================
   H. TRIGGERS
   ===================================================================== */

-- H1. Employee subtype check: an agent row needs job_category = 'agent',
--     a staff row needs job_category = 'staff'.
CREATE OR REPLACE FUNCTION check_employee_subtype()
RETURNS trigger AS
$$
DECLARE
    v_type varchar(5);
BEGIN
    SELECT job_category INTO v_type
    FROM employee
    WHERE employee_id = NEW.employee_id;

    IF v_type IS DISTINCT FROM TG_ARGV[0] THEN
        RAISE EXCEPTION 'Employee % is type %, cannot be added to table %',
            NEW.employee_id, v_type, TG_TABLE_NAME;
    END IF;
    RETURN NEW;
END
$$
LANGUAGE plpgsql;

CREATE TRIGGER trg_agent_subtype
    BEFORE INSERT OR UPDATE ON agent
    FOR EACH ROW EXECUTE FUNCTION check_employee_subtype('agent');

CREATE TRIGGER trg_staff_subtype
    BEFORE INSERT OR UPDATE ON staff
    FOR EACH ROW EXECUTE FUNCTION check_employee_subtype('staff');


-- H2. Office manager must work at the office they manage.
CREATE OR REPLACE FUNCTION check_office_manager()
RETURNS trigger AS
$$
BEGIN
    IF NEW.manager_employee_id IS NOT NULL AND NOT EXISTS (
        SELECT 1 FROM employee
        WHERE employee_id = NEW.manager_employee_id
          AND office_id   = NEW.office_id) THEN
        RAISE EXCEPTION 'Manager % does not work at office %',
            NEW.manager_employee_id, NEW.office_id;
    END IF;
    RETURN NEW;
END
$$
LANGUAGE plpgsql;

CREATE TRIGGER trg_office_manager
    BEFORE INSERT OR UPDATE OF manager_employee_id ON office
    FOR EACH ROW EXECUTE FUNCTION check_office_manager();


-- H3. Keep a history of listing prices (Req. 22).
--     Logs the first price on INSERT and every change on UPDATE.
CREATE OR REPLACE FUNCTION log_listing_price()
RETURNS trigger AS
$$
BEGIN
    IF TG_OP = 'INSERT' THEN
        INSERT INTO listing_price_history (listing_id, old_price, new_price)
        VALUES (NEW.listing_id, NULL, NEW.list_price);
    ELSIF NEW.list_price IS DISTINCT FROM OLD.list_price THEN
        INSERT INTO listing_price_history (listing_id, old_price, new_price)
        VALUES (NEW.listing_id, OLD.list_price, NEW.list_price);
    END IF;
    RETURN NEW;
END
$$
LANGUAGE plpgsql;

CREATE TRIGGER trg_listing_price_history
    AFTER INSERT OR UPDATE OF list_price ON listing
    FOR EACH ROW EXECUTE FUNCTION log_listing_price();


-- H4. Rental details only for rental listings.
CREATE OR REPLACE FUNCTION check_rental_listing_type()
RETURNS trigger AS
$$
BEGIN
    IF (SELECT listing_type FROM listing WHERE listing_id = NEW.listing_id) <> 'rent' THEN
        RAISE EXCEPTION 'Listing % is not a rental listing', NEW.listing_id;
    END IF;
    RETURN NEW;
END
$$
LANGUAGE plpgsql;

CREATE TRIGGER trg_rental_listing_type
    BEFORE INSERT OR UPDATE ON rental_listing
    FOR EACH ROW EXECUTE FUNCTION check_rental_listing_type();


-- H5. No double-booking (Req. 13): the same agent, or the same listing,
--     cannot have two overlapping appointments that are not cancelled.
CREATE OR REPLACE FUNCTION prevent_double_booking()
RETURNS trigger AS
$$
DECLARE
    v_conflict int;
BEGIN
    IF NEW.status = 'cancelled' THEN
        RETURN NEW;
    END IF;

    SELECT appointment_id INTO v_conflict
    FROM appointment a
    WHERE a.appointment_id <> COALESCE(NEW.appointment_id, -1)
      AND a.status <> 'cancelled'
      AND a.agent_id = NEW.agent_id
      AND a.start_time < NEW.end_time
      AND a.end_time   > NEW.start_time
    LIMIT 1;
    IF v_conflict IS NOT NULL THEN
        RAISE EXCEPTION 'Agent % is already booked (appointment %) at that time',
            NEW.agent_id, v_conflict;
    END IF;

    SELECT appointment_id INTO v_conflict
    FROM appointment a
    WHERE a.appointment_id <> COALESCE(NEW.appointment_id, -1)
      AND a.status <> 'cancelled'
      AND a.listing_id = NEW.listing_id
      AND a.start_time < NEW.end_time
      AND a.end_time   > NEW.start_time
    LIMIT 1;
    IF v_conflict IS NOT NULL THEN
        RAISE EXCEPTION 'Listing % already has appointment % at that time',
            NEW.listing_id, v_conflict;
    END IF;

    RETURN NEW;
END
$$
LANGUAGE plpgsql;

CREATE TRIGGER trg_appointment_no_double_booking
    BEFORE INSERT OR UPDATE OF agent_id, listing_id, start_time, end_time, status
    ON appointment
    FOR EACH ROW EXECUTE FUNCTION prevent_double_booking();


-- H6. A private showing has at most one client party (open houses can have many).
CREATE OR REPLACE FUNCTION check_showing_attendees()
RETURNS trigger AS
$$
BEGIN
    IF (SELECT appointment_type FROM appointment
        WHERE appointment_id = NEW.appointment_id) = 'private showing'
       AND EXISTS (SELECT 1 FROM appointment_attendee
                   WHERE appointment_id = NEW.appointment_id
                     AND client_id <> NEW.client_id) THEN
        RAISE EXCEPTION 'Private showing % already has a client', NEW.appointment_id;
    END IF;
    RETURN NEW;
END
$$
LANGUAGE plpgsql;

CREATE TRIGGER trg_showing_attendees
    BEFORE INSERT ON appointment_attendee
    FOR EACH ROW EXECUTE FUNCTION check_showing_attendees();


-- H7. Offers: only on open sale listings; a counteroffer must be on the
--     same listing as the offer it answers, and marks that offer 'countered'.
CREATE OR REPLACE FUNCTION check_offer()
RETURNS trigger AS
$$
DECLARE
    v_type   varchar(4);
    v_status varchar(9);
BEGIN
    SELECT listing_type, status INTO v_type, v_status
    FROM listing WHERE listing_id = NEW.listing_id;

    IF v_type <> 'sale' THEN
        RAISE EXCEPTION 'Offers can only be made on sale listings (listing % is a rental)',
            NEW.listing_id;
    END IF;
    IF v_status NOT IN ('active', 'pending') THEN
        RAISE EXCEPTION 'Listing % is %, not open for offers', NEW.listing_id, v_status;
    END IF;

    IF NEW.parent_offer_id IS NOT NULL THEN
        IF (SELECT listing_id FROM offer WHERE offer_id = NEW.parent_offer_id)
           <> NEW.listing_id THEN
            RAISE EXCEPTION 'Counteroffer must be on the same listing as offer %',
                NEW.parent_offer_id;
        END IF;
        UPDATE offer SET status = 'countered'
        WHERE offer_id = NEW.parent_offer_id AND status = 'submitted';
    END IF;
    RETURN NEW;
END
$$
LANGUAGE plpgsql;

CREATE TRIGGER trg_offer_check
    BEFORE INSERT ON offer
    FOR EACH ROW EXECUTE FUNCTION check_offer();


-- H8. Sale lifecycle: opening a sale accepts the offer and puts the listing
--     in 'pending'; closing marks it 'sold'; cancelling re-opens it.
CREATE OR REPLACE FUNCTION sync_sale_status()
RETURNS trigger AS
$$
DECLARE
    v_listing int;
BEGIN
    SELECT listing_id INTO v_listing FROM offer WHERE offer_id = NEW.offer_id;

    IF TG_OP = 'INSERT' THEN
        UPDATE offer   SET status = 'accepted' WHERE offer_id   = NEW.offer_id;
        UPDATE listing SET status = 'pending'  WHERE listing_id = v_listing;
    ELSIF NEW.status IS DISTINCT FROM OLD.status THEN
        IF NEW.status = 'closed' THEN
            UPDATE listing SET status = 'sold'   WHERE listing_id = v_listing;
        ELSIF NEW.status = 'cancelled' THEN
            UPDATE listing SET status = 'active' WHERE listing_id = v_listing;
        END IF;
    END IF;
    RETURN NEW;
END
$$
LANGUAGE plpgsql;

CREATE TRIGGER trg_sale_status
    AFTER INSERT OR UPDATE OF status ON sale_transaction
    FOR EACH ROW EXECUTE FUNCTION sync_sale_status();


-- H9. A lease needs an approved application; a new (non-renewal) lease
--     marks the listing 'rented'.
CREATE OR REPLACE FUNCTION check_lease()
RETURNS trigger AS
$$
DECLARE
    v_status  varchar(9);
    v_listing int;
BEGIN
    SELECT status, listing_id INTO v_status, v_listing
    FROM rental_application WHERE application_id = NEW.application_id;

    IF v_status <> 'approved' THEN
        RAISE EXCEPTION 'Application % is %, must be approved before a lease',
            NEW.application_id, v_status;
    END IF;

    IF NEW.previous_lease_id IS NULL THEN
        UPDATE listing SET status = 'rented' WHERE listing_id = v_listing;
    END IF;
    RETURN NEW;
END
$$
LANGUAGE plpgsql;

CREATE TRIGGER trg_lease_check
    BEFORE INSERT ON lease
    FOR EACH ROW EXECUTE FUNCTION check_lease();


-- H10. Commission payout: if not given, compute the agent's share from
--      their current commission split.
CREATE OR REPLACE FUNCTION set_agent_payout()
RETURNS trigger AS
$$
BEGIN
    IF NEW.agent_payout IS NULL THEN
        SELECT ROUND(NEW.gross_commission * commission_split_pct / 100, 2)
        INTO NEW.agent_payout
        FROM agent WHERE employee_id = NEW.agent_id;
    END IF;
    RETURN NEW;
END
$$
LANGUAGE plpgsql;

CREATE TRIGGER trg_agent_payout
    BEFORE INSERT ON agent_commission
    FOR EACH ROW EXECUTE FUNCTION set_agent_payout();


-- H11. Office attribution (history-safe): when a listing or commission is
--      created without office_id, copy the agent's CURRENT office. If the
--      agent later moves, past listings, deals and commissions stay credited
--      to the office they were earned in.
CREATE OR REPLACE FUNCTION set_office_from_agent()
RETURNS trigger AS
$$
BEGIN
    IF NEW.office_id IS NULL THEN
        IF TG_TABLE_NAME = 'listing' THEN
            SELECT office_id INTO NEW.office_id
            FROM employee WHERE employee_id = NEW.listing_agent_id;
        ELSE  -- agent_commission
            SELECT office_id INTO NEW.office_id
            FROM employee WHERE employee_id = NEW.agent_id;
        END IF;
    END IF;
    RETURN NEW;
END
$$
LANGUAGE plpgsql;

CREATE TRIGGER trg_listing_office
    BEFORE INSERT ON listing
    FOR EACH ROW EXECUTE FUNCTION set_office_from_agent();
CREATE TRIGGER trg_commission_office
    BEFORE INSERT ON agent_commission
    FOR EACH ROW EXECUTE FUNCTION set_office_from_agent();


-- H12. Stage type check: sale_stage may only use 'sale' stages and
--      lease_stage only 'lease' stages.
CREATE OR REPLACE FUNCTION check_stage_type()
RETURNS trigger AS
$$
BEGIN
    IF (SELECT deal_type FROM deal_stage WHERE stage_id = NEW.stage_id)
       IS DISTINCT FROM TG_ARGV[0] THEN
        RAISE EXCEPTION 'Stage % is not a % stage', NEW.stage_id, TG_ARGV[0];
    END IF;
    RETURN NEW;
END
$$
LANGUAGE plpgsql;

CREATE TRIGGER trg_sale_stage_type
    BEFORE INSERT OR UPDATE ON sale_stage
    FOR EACH ROW EXECUTE FUNCTION check_stage_type('sale');
CREATE TRIGGER trg_lease_stage_type
    BEFORE INSERT OR UPDATE ON lease_stage
    FOR EACH ROW EXECUTE FUNCTION check_stage_type('lease');


/* =====================================================================
   I. REPORTING VIEWS  (Req. 19, 24, 25, 26)
   ===================================================================== */

-- Req. 24: monthly P&L by office
--   income   = gross commission credited to the office (agent_commission.office_id)
--   expenses (marketing/prep go to the listing office)
--            = agent payouts + office expenses + staff salaries (1/12 per month)
--              + agency-paid marketing and prep costs
CREATE VIEW v_office_profit_loss AS
WITH months AS (
    SELECT DISTINCT date_trunc('month', d)::date AS month
    FROM (SELECT COALESCE(st.closing_date, l.signed_date) AS d
          FROM agent_commission ac
          LEFT JOIN sale_transaction st ON st.sale_id = ac.sale_id
          LEFT JOIN lease l             ON l.lease_id = ac.lease_id
          UNION SELECT expense_date FROM office_expense
          UNION SELECT start_date   FROM marketing_campaign
          UNION SELECT start_date   FROM prep_work WHERE paid_by = 'agency') x
    WHERE d IS NOT NULL
),
income AS (
    SELECT ac.office_id,
           date_trunc('month', COALESCE(st.closing_date, l.signed_date))::date AS month,
           SUM(ac.gross_commission) AS gross_commission,
           SUM(ac.agent_payout)     AS agent_payouts
    FROM agent_commission ac
    LEFT JOIN sale_transaction st ON st.sale_id = ac.sale_id
    LEFT JOIN lease l             ON l.lease_id = ac.lease_id
    WHERE ac.lease_id IS NOT NULL OR st.status = 'closed'
    GROUP BY 1, 2
),
expenses AS (
    SELECT office_id, date_trunc('month', expense_date)::date AS month,
           SUM(amount) AS office_expenses
    FROM office_expense GROUP BY 1, 2
),
salaries AS (
    SELECT e.office_id, m.month, SUM(s.annual_salary / 12) AS staff_salaries
    FROM staff s
    JOIN employee e ON e.employee_id = s.employee_id
    CROSS JOIN months m
    WHERE e.hire_date <= (m.month + INTERVAL '1 month - 1 day')
      AND (e.termination_date IS NULL OR e.termination_date >= m.month)
    GROUP BY 1, 2
),
marketing AS (
    SELECT li.office_id, date_trunc('month', mc.start_date)::date AS month,
           SUM(mc.ad_spend) AS marketing_spend
    FROM marketing_campaign mc
    JOIN listing li ON li.listing_id = mc.listing_id
    GROUP BY 1, 2
),
prep AS (
    SELECT li.office_id, date_trunc('month', p.start_date)::date AS month,
           SUM(p.cost) AS prep_costs
    FROM prep_work p
    JOIN listing li ON li.listing_id = p.listing_id
    WHERE p.paid_by = 'agency'
    GROUP BY 1, 2
)
SELECT o.office_id, o.office_name, m.month,
       COALESCE(i.gross_commission, 0) AS commission_income,
       COALESCE(i.agent_payouts, 0)    AS agent_payouts,
       COALESCE(x.office_expenses, 0)  AS office_expenses,
       ROUND(COALESCE(s.staff_salaries, 0), 2) AS staff_salaries,
       COALESCE(mk.marketing_spend, 0) AS marketing_spend,
       COALESCE(p.prep_costs, 0)       AS prep_costs,
       ROUND(COALESCE(i.gross_commission, 0) - COALESCE(i.agent_payouts, 0)
           - COALESCE(x.office_expenses, 0) - COALESCE(s.staff_salaries, 0)
           - COALESCE(mk.marketing_spend, 0) - COALESCE(p.prep_costs, 0), 2) AS net_profit
FROM office o
CROSS JOIN months m
LEFT JOIN income    i  ON i.office_id  = o.office_id AND i.month  = m.month
LEFT JOIN expenses  x  ON x.office_id  = o.office_id AND x.month  = m.month
LEFT JOIN salaries  s  ON s.office_id  = o.office_id AND s.month  = m.month
LEFT JOIN marketing mk ON mk.office_id = o.office_id AND mk.month = m.month
LEFT JOIN prep      p  ON p.office_id  = o.office_id AND p.month  = m.month;

-- Req. 25: agent performance
CREATE VIEW v_agent_performance AS
SELECT a.employee_id AS agent_id,
       e.first_name || ' ' || e.last_name AS agent_name,
       o.office_name,
       e.employment_type,
       (SELECT COUNT(*) FROM listing li
         WHERE li.listing_agent_id = a.employee_id
           AND li.status IN ('active', 'pending'))            AS active_listings,
       (SELECT COUNT(*) FROM appointment ap
         WHERE ap.agent_id = a.employee_id
           AND ap.status = 'completed')                       AS showings_run,
       (SELECT COUNT(DISTINCT COALESCE('S' || ac.sale_id, 'L' || ac.lease_id))
          FROM agent_commission ac
          LEFT JOIN sale_transaction st ON st.sale_id = ac.sale_id
         WHERE ac.agent_id = a.employee_id
           AND (ac.lease_id IS NOT NULL OR st.status = 'closed')) AS closed_deals,
       (SELECT COALESCE(SUM(ac.gross_commission), 0)
          FROM agent_commission ac
          LEFT JOIN sale_transaction st ON st.sale_id = ac.sale_id
         WHERE ac.agent_id = a.employee_id
           AND (ac.lease_id IS NOT NULL OR st.status = 'closed')) AS gross_commission
FROM agent a
JOIN employee e ON e.employee_id = a.employee_id
JOIN office o   ON o.office_id   = e.office_id;

-- Req. 26: monthly closed sales and leases by listing office (listing.office_id)
CREATE VIEW v_monthly_office_sales AS
SELECT o.office_id, o.office_name, d.month, d.deal_type,
       COUNT(*)              AS closed_deals,
       SUM(d.deal_value)     AS total_deal_value,
       SUM(d.commission)     AS total_commission
FROM (
    SELECT li.office_id,
           date_trunc('month', st.closing_date)::date AS month,
           'sale'::varchar(5) AS deal_type,
           st.sale_price AS deal_value,
           (SELECT COALESCE(SUM(gross_commission), 0) FROM agent_commission
             WHERE sale_id = st.sale_id) AS commission
    FROM sale_transaction st
    JOIN offer ofr  ON ofr.offer_id  = st.offer_id
    JOIN listing li ON li.listing_id = ofr.listing_id
    WHERE st.status = 'closed'
    UNION ALL
    SELECT li.office_id,
           date_trunc('month', l.signed_date)::date,
           'lease',
           l.monthly_rent * ROUND((l.end_date - l.start_date) / 30.0),
           (SELECT COALESCE(SUM(gross_commission), 0) FROM agent_commission
             WHERE lease_id = l.lease_id)
    FROM lease l
    JOIN rental_application ra ON ra.application_id = l.application_id
    JOIN listing li            ON li.listing_id     = ra.listing_id
) d
JOIN office o ON o.office_id = d.office_id
GROUP BY o.office_id, o.office_name, d.month, d.deal_type;

-- Req. 19: listings that match each client's saved preferences
CREATE VIEW v_client_listing_matches AS
SELECT cp.preference_id, cp.client_id, li.listing_id, li.list_price,
       p.property_type, p.bedrooms, p.bathrooms, n.neighborhood_name
FROM client_preference cp
JOIN listing li  ON li.listing_type = cp.listing_type AND li.status = 'active'
JOIN property p  ON p.property_id = li.property_id
LEFT JOIN neighborhood n ON n.neighborhood_id = p.neighborhood_id
WHERE (cp.property_type   IS NULL OR p.property_type = cp.property_type)
  AND (cp.min_price       IS NULL OR li.list_price  >= cp.min_price)
  AND (cp.max_price       IS NULL OR li.list_price  <= cp.max_price)
  AND (cp.min_bedrooms    IS NULL OR p.bedrooms     >= cp.min_bedrooms)
  AND (cp.min_bathrooms   IS NULL OR p.bathrooms    >= cp.min_bathrooms)
  AND (cp.neighborhood_id IS NULL OR p.neighborhood_id = cp.neighborhood_id)
  AND (cp.school_district_id IS NULL OR EXISTS (
          SELECT 1 FROM property_school ps
          JOIN school s ON s.school_id = ps.school_id
          WHERE ps.property_id = p.property_id
            AND ps.is_zoned
            AND s.district_id = cp.school_district_id));


/* =====================================================================
   J. LOOKUP SEED DATA
   ===================================================================== */

INSERT INTO deal_stage (stage_id, deal_type, stage_name, stage_order) VALUES
    ( 1, 'sale',  'Contract signed',           1),
    ( 2, 'sale',  'Earnest money deposited',   2),
    ( 3, 'sale',  'Home inspection',           3),
    ( 4, 'sale',  'Appraisal',                 4),
    ( 5, 'sale',  'Mortgage commitment',       5),
    ( 6, 'sale',  'Title search & insurance',  6),
    ( 7, 'sale',  'Final walkthrough',         7),
    ( 8, 'sale',  'Closing',                   8),
    ( 9, 'lease', 'Lease signed',              1),
    (10, 'lease', 'Security deposit received', 2),
    (11, 'lease', 'First month rent received', 3),
    (12, 'lease', 'Move-in inspection',        4),
    (13, 'lease', 'Keys handed over',          5);
