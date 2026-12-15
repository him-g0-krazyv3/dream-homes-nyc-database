# Dream Homes NYC: Checkpoint 3 design notes

## Files
| File | What it is |
|---|---|
| `dream_homes_schema.sql` | Full DDL: 40 tables, PKs, FKs, NOT NULL, UNIQUE, CHECKs, 12 trigger functions, 4 reporting views, and seed rows for the sale and lease stages. It drops and recreates everything, so you can run it again. |
| `dream_homes_test_data.sql` | A small sample data set. Each trigger also gets a bad insert that should fail, and the script prints `OK (blocked)` when it does. |
| `3NF_functional_dependencies.md` | Functional dependencies for every table, showing why each is in 3NF. |
| `lucidchart_import.csv` | Ready to import into Lucidchart (steps below). It flags only single-column UNIQUEs. Composite UNIQUEs such as (street_address, unit_number, zip_code) are left unflagged, because Lucidchart would otherwise show every column in them as unique on its own. |


## How requirements map to tables
| Req | Tables |
|---|---|
| 1 Offices + expenses | office, office_expense, zip_code |
| 2–3 Agents, staff | employee (supertype) → agent / staff (1:1 subtypes). job_category = agent/staff, employment_type = full-time/part-time, and active/terminated comes from termination_date |
| 4 Homes | property, listing |
| 5–6 Clients, lead sources | client, client_role, lead_source |
| 7 Offers / counteroffers | offer (counteroffers point to the offer they answer through parent_offer_id) |
| 8, 11 Sales + deal stages | sale_transaction, deal_stage, sale_stage, lease_stage, agent_commission |
| 9–10 Leases, applications | rental_listing, listing_lease_term, rental_application, lease (renewals use previous_lease_id) |
| 12 Documents | document |
| 13 Showings / open houses | appointment, appointment_attendee (with a trigger that blocks double-booking) |
| 14 HOA / buildings | hoa, building, amenity, building_amenity |
| 15 Policies | rental_listing (pets, smoking, parking) and listing_lease_term |
| 16 Schools | school_district, school, property_school |
| 17 Neighborhood | neighborhood, point_of_interest |
| 18 Risk zones | risk_zone, property_risk_zone |
| 19 Preference matching | client_preference + view v_client_listing_matches |
| 20 Marketing | marketing_campaign |
| 21 Prep costs | prep_work |
| 22 Price history | listing_price_history (filled by a trigger) |
| 23 Feedback | client_feedback |
| 24–26 Reports | views v_office_profit_loss, v_agent_performance, v_monthly_office_sales |

## Key 3NF decisions
- **zip_code** is its own table, because zip → city, state would be a transitive dependency.
- **property and listing are separate tables.** A home can come on the market many times, and price and status belong to each listing, not to the home.
- **Agents and staff are subtypes of employee**, so a staff row never has empty license or commission columns.
- **Multivalued facts get their own tables:** client_role (a person can be both buyer and seller), listing_lease_term, and building_amenity.
- **No derived or duplicated columns.** For example, lease gets its tenant and listing through rental_application, and sale_transaction gets its buyer and listing through the accepted offer.
- **"Exactly one parent" rules use CHECK (num_nonnulls(...) = 1).** This applies to document (property, sale, or lease), client_feedback, and agent_commission.

## Triggers
1. Subtype check: an agent or staff row must match employee_type.
2. An office manager must work at the office they manage.
3. Listing price changes are logged into listing_price_history automatically (Req 22).
4. rental_listing rows are allowed only for rental listings.
5. **No double-booking:** the same agent or the same home cannot have overlapping appointments that aren't cancelled (Req 13).
6. A private showing can have only one client.
7. Offers are allowed only on open sale listings. A counteroffer must be on the same listing, and it marks the earlier offer "countered".
8. Opening a sale marks the offer "accepted" and the listing "pending". Closing marks the listing "sold", and cancelling sets it back to "active".
9. A lease requires an approved application, and it marks the listing "rented".
10. The agent's payout is calculated automatically from their commission split.
11. **Office credit:** listing.office_id and agent_commission.office_id are copied from the agent's office when the row is created, so reports stay correct after an agent changes offices.
12. sale_stage rows may only use sale stages, and lease_stage rows only lease stages.


## Changes after the review (v2)
- **Office credit that keeps its history.** Added listing.office_id (the listing office, which is credited with the sale or lease) and agent_commission.office_id (the office credited with each commission). Both are filled by trigger H11. Reports 24 and 26 now use these columns instead of the agent's current office.
- **Deal stages for leases.** escrow_stage became deal_stage, with a deal_type column for sale or lease. sale_escrow_stage became sale_stage, and the new lease_stage table tracks lease steps. Trigger H12 keeps the two kinds of stages apart.
- **Clearer employee columns.** employee_type was renamed job_category, and employment_status was renamed employment_type (full-time/part-time). Active/terminated stays derived from termination_date.
- **Agent licenses** are now unique per state: (license_state, license_number).
- **Property address uniqueness** now also covers houses with no unit number, using a unique index on COALESCE(unit_number, '').
