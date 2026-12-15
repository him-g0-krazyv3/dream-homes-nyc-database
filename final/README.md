# Final report and presentation

| File | What it is |
|---|---|
| `demo_script.md` | Who presents what, and the steps for the SQL and Metabase demos. |
| `sql/dream_homes_analytics.sql` | The 12 analytical procedures. |
| `R/run_analytics.R` | Runs all 12 from R with the read-only analyst login and saves `results/q1.csv` to `q12.csv`. |
| `results/` | Query results from our real-data load (Dec 14, 2026). |

All numbers come from the Checkpoint 4 load of the real NYC files (16,253 rows, INJECT_TEST_ERRORS = FALSE). Home prices, dates and rents are real; offices, agents, clients, deals, marketing and the NJ/CT homes are generated in R, so office and agent results are not real company results.
