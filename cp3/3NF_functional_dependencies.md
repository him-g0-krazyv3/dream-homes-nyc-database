# Dream Homes NYC: proving 3NF with functional dependencies

**The rule we check:** A table is in 3NF when every non-trivial functional dependency X → A has either X as a superkey, or A as part of a candidate key. In other words, every non-key column depends on *the key, the whole key, and nothing but the key*.

How we check each table:
- **1NF:** every column holds one atomic value, with no lists or repeating groups. Multivalued facts go in their own tables: `client_role`, `listing_lease_term`, `building_amenity`, `property_school`, and `property_risk_zone`.
- **2NF:** in tables with a composite key, no column depends on only part of that key.
- **3NF:** no non-key column depends on another non-key column (no transitive dependencies).

## Dependencies by table
Key columns are written in [brackets]. "→ rest" means the key determines every other column in the table. Composite candidate keys enforced by UNIQUE are listed too.

### A. Offices & staff
| Table | Functional dependencies | Notes |
|---|---|---|
| zip_code | [zip_code] → city, state | This table exists **because** zip → city, state. If city and state were stored on office, building, and property, they would depend on zip_code, which is not a key: a transitive dependency. |
| office | [office_id] → rest; office_name → office_id; manager_employee_id → office_id | office_name and manager_employee_id are candidate keys (UNIQUE), so these FDs are allowed. city and state are not stored here. |
| office_expense | [expense_id] → rest | |
| employee | [employee_id] → rest; email → employee_id | job_category (agent/staff) and employment_type (full-time/part-time) are independent facts. Active vs. terminated is **not stored**, because it is derived from termination_date. |
| agent | [employee_id] → rest; (license_state, license_number) → employee_id | This is a 1:1 subtype, so agent-only columns are never NULL for staff. |
| staff | [employee_id] → rest | |

### B. Clients
| Table | Functional dependencies | Notes |
|---|---|---|
| lead_source | [lead_source_id] → rest; source_name → lead_source_id | Source details are stored once, not repeated on each client. |
| client | [client_id] → rest; email → client_id | |
| client_role | [client_id, role_type] | All-key table: no non-key columns, so it is trivially in 3NF. |
| client_preference | [preference_id] → rest | Each saved search is its own row. |

### C. Location data
| Table | Functional dependencies | Notes |
|---|---|---|
| neighborhood | [neighborhood_id] → rest; (name, city, state) → neighborhood_id | Scores describe the neighborhood itself, not the property. |
| point_of_interest | [poi_id] → rest | |
| school_district | [district_id] → rest; (district_name, state) → district_id | |
| school | [school_id] → rest | The district rating lives in school_district, not here, which would be transitive through district_id. |
| property_school | [property_id, school_id] → distance_miles, is_zoned | Both columns need the full key: distance and zoning describe this property–school pair. |
| risk_zone | [zone_id] → rest; (zone_type, zone_code, source) → zone_id | |
| property_risk_zone | [property_id, zone_id] | All-key table. |

### D. Homes & buildings
| Table | Functional dependencies | Notes |
|---|---|---|
| hoa | [hoa_id] → rest; hoa_name → hoa_id | |
| building | [building_id] → rest; (street_address, zip_code) → building_id | Building-wide facts (floors, units, building HOA) are stored once, not on every unit. |
| amenity | [amenity_id] → amenity_name | |
| building_amenity | [building_id, amenity_id] | All-key table. |
| property | [property_id] → rest; (street_address, unit_number, zip_code) → property_id | Only physical facts about the home are stored here. Price and status live in listing, because they change each time the home is listed. hoa_monthly_fee belongs to the unit, since fees differ per unit. |

### E. Listings
| Table | Functional dependencies | Notes |
|---|---|---|
| listing | [listing_id] → rest | office_id is the **listing office at the time of listing**. It is not determined by listing_agent_id, because an agent's office can change later, so it is a separate historical fact rather than a transitive dependency. |
| rental_listing | [listing_id] → rest | A 1:1 subtype holding rental-only terms and policies. |
| listing_lease_term | [listing_id, term_months] | All-key table, for the multivalued lease options. |
| listing_price_history | [history_id] → rest | |
| marketing_campaign | [campaign_id] → rest | |
| prep_work | [prep_id] → rest | |

### F. Showings
| Table | Functional dependencies | Notes |
|---|---|---|
| appointment | [appointment_id] → rest | |
| appointment_attendee | [appointment_id, client_id] → signed_in_at | The sign-in time needs the full key. |

### G. Deals
| Table | Functional dependencies | Notes |
|---|---|---|
| offer | [offer_id] → rest | Counteroffers are rows that point to parent_offer_id, not extra columns. |
| sale_transaction | [sale_id] → rest; offer_id → sale_id | The buyer, listing, and agent are **not repeated**, because they are reached through the accepted offer. |
| rental_application | [application_id] → rest; (listing_id, applicant_client_id) → application_id | |
| lease | [lease_id] → rest; previous_lease_id → lease_id | The tenant and listing come through application_id, so they are not stored again. |
| deal_stage | [stage_id] → rest; (deal_type, stage_name) and (deal_type, stage_order) → stage_id | Stage names are stored once. |
| sale_stage | [sale_id, stage_id] → started_date, completed_date, notes | Dates describe this sale at this stage, so they need the full key. stage_name is *not* stored here, because it would depend only on stage_id (a 2NF violation). |
| lease_stage | [lease_id, stage_id] → started_date, completed_date, notes | Same reasoning as sale_stage. |
| agent_commission | [commission_id] → rest; (agent_id, sale_id, agent_role) → commission_id | office_id is the office credited when the commission was earned. Like listing.office_id, it is a historical fact, not a function of agent_id. agent_payout is stored for the same reason, because the agent's split can change later. |
| document | [document_id] → rest | Exactly one parent is enforced by CHECK. |
| client_feedback | [feedback_id] → rest | Exactly one context is enforced by CHECK. Showing feedback must come from an attendee, enforced by a composite FK. |

## Values we do NOT store, because they would break 3NF
- The office city and state, which are found through zip_code.
- Whether an employee is active, which is derived from termination_date.
- The tenant on lease and the buyer on sale_transaction, which are found through the application and the offer.
- Stage names on sale_stage and lease_stage, which are found through deal_stage.
- Report totals such as profit, deal counts, and agent stats, which are computed in views.

## Two values that look redundant but are not
`listing.office_id` and `agent_commission.office_id` look as though they could be derived from the agent's employee.office_id. They are actually **snapshots** taken when the listing or commission was created. When an agent transfers, employee.office_id changes, but past deals must stay credited to the office that earned them. So neither column is a function of the current agent row. Both are filled automatically by trigger H11.
