# Final report and presentation

| File | What it is |
|---|---|
| `Dream_Homes_NYC_Final_Report.pdf` | The report to submit: 19 pages plus the ERD (Appendix A) = 20 pages. 12pt Times New Roman, 1.2 spacing. |
| `Dream_Homes_NYC_Final_Report.docx` | Editable version. After editing, export to PDF and add the ERD page again with `tools/add_erd_appendix.py`. |
| `Dream_Homes_NYC_Final_Presentation.pptx` / `.pdf` | 10 slides with speaker notes. |
| `demo_script.md` | Who presents what, and the steps for the SQL and Metabase demos. |
| `sql/dream_homes_analytics.sql` | The 12 analytical procedures. |
| `R/run_analytics.R` | Runs all 12 from R with the read-only analyst login and saves `results/q1.csv` to `q12.csv`. |
| `results/` | Query results from our real-data load (Dec 14, 2026). |
| `img/` | Metabase screenshots, ETL diagram and charts. |
| `tools/` | Scripts that made the report, slides, charts and the Metabase dashboards (`build_metabase.py` creates all 3 dashboards through the Metabase API). |

All numbers come from the Checkpoint 4 load of the real NYC files (16,253 rows, INJECT_TEST_ERRORS = FALSE). Home prices, dates and rents are real; offices, agents, clients, deals, marketing and the NJ/CT homes are generated in R, so office and agent results are not real company results.

## To finish before submitting (red [TODO] marks in the files)
1. Add the GitHub repo link and the Lucidchart link (title page, sections 5 and 11, slides 4 and 10, ERD page).
2. Paste or summarize the team contract and the checkpoint dates (section 3).
3. Confirm the work split and who presents which slides.
