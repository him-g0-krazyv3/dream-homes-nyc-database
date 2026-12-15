# Checkpoint 5: customer interaction plan

- `Checkpoint 5, Group 3.docx` / `.pdf`: the write-up to submit (dashboard image embedded).
- `dream_homes_cp5_reporting_security.sql`: run after `../cp3/dream_homes_schema.sql` and the CP4 load, as postgres. Adds report indexes, 4 materialized views (`mv_office_profit_loss`, `mv_agent_performance`, `mv_monthly_office_sales`, `mv_closed_deals`) + `refresh_report_views()`, roles (`dh_office_staff`, `dh_agent`, `dh_readonly`), logins (`metabase_app`, `analyst_demo`, `staff_demo`, one `agent_<employee_id>` per agent) and row-level security. Safe to run again.
- `test_cp5_access.sql`: 16 checks of the roles and RLS; runs in a transaction and rolls back.
- `dashboard_tiles.sql`: the SQL behind each dashboard tile (one Metabase question each).
- `dream_homes_dashboard_draft.png`: draft dashboard, drawn from the tile results on the CP4 stand-in test load.
- `tools/`: scripts that made the image and the docx, plus the tile results (CSV).

Nightly job (cron): `psql -d dream_homes -c "SELECT refresh_report_views();"` at 2 AM, then `pg_dump`.
If the CP4 load is rerun, run `SELECT refresh_report_views();` afterwards.
