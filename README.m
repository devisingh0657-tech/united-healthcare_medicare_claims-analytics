# UnitedHealthcare Medicare Claims Analytics

Capstone Project 2 (WsCube Tech): SQL, Power BI, Python and Generative AI on Medicare claims, by **Devi Singh**.

**Question:** where does the money go, which patients need care management, and which providers deserve an audit?

## Headline results

- 135,392 claims, $132.9M reimbursed, 63,968 patients, 1,353 providers (synthetic Medicare claims, Dec 2008 to Dec 2009).
- Inpatient care is 7% of claims but 72.6% of spend ($10,105 per inpatient claim against $289 per outpatient claim).
- The top 10% of patients drive 72.7% of spend. Cost per patient rises from $489 with no chronic condition to $5,695 with all eleven. Age does not drive cost.
- 313 of 9,551 admissions (3.28%) are 30-day readmissions. Stays of 15+ days cost 2.6 times a 1 to 3 day stay.
- 256 providers (19%) make 80% of spend. 158 providers carry two or more audit flags and handle 49.8% of spend.
- 5,120 claims ($1.16M) are flagged. A flag is a reason to review a provider, **never proof of fraud**.

## What is in each folder

All project files are in the [`Github_Upload`](Github_Upload) folder.

| Folder | Contents |
| --- | --- |
| [`1_SQL`](Github_Upload/1_SQL) | `queries_Q1_to_Q10.sql` (MySQL 8: views, CTEs, window functions) and `sql_analysis.pptx` (query, output, findings and action for each question) |
| [`2_Power BI`](Github_Upload/2_Power%20BI) | `dashboard_screenshots_insights.pdf`: six dashboard pages plus drill-through, tooltip and info pages, with insights |
| [`3_Python`](Github_Upload/3_Python) | `eda.ipynb` (pandas, NumPy, Matplotlib, Seaborn), `provider_summary.csv`, `eda_summary.pdf` |
| [`4_Gen AI`](Github_Upload/4_Gen%20AI) | Prompts and outputs for audit briefs (A1), ICD-9 and DRG explanations (A2) and text-to-SQL (A3), plus `ai_error_log.txt`, `prompt_log.txt` and `ai_reflection.txt` |
| [`5_Automation`](Github_Upload/5_Automation) | `audit_watchlist.py`: rebuilds the weekly provider watchlist (flags F1 to F6, risk score) and writes a prompt for an AI-drafted audit brief |
| [`report`](Github_Upload/report) | `Final_Summary_Report.pdf` (3 pages) and `UHC_Medicare_Claims_Analytics.pdf` (overview of all four parts) |

## Metric definitions used in every part

- **High-cost patient:** top 10% of patients by total reimbursed amount.
- **30-day readmission:** an admission that starts 0 to 30 days after the same patient's previous discharge.
- **Flags:** F1 outpatient claim inside an inpatient stay, F2 overlapping inpatient stays, F3 zero-amount claim, F4 average inpatient claim above 2 times the median, F5 readmission rate above 2 times overall (20+ admissions), F6 attending physician bills through 3 or more providers.
- **Risk score:** the number of flags a provider has, 0 to 6.

## Data

The claims data (beneficiary, inpatient, outpatient and provider files) was provided with the course and is **not included** in this repository. Patient-level files such as `claims_clean.csv` are left out on purpose. To rerun the analysis, load the four source CSV files, run `3_Python/eda.ipynb` to create `claims_clean.csv`, then run the audit script:

```
python audit_watchlist.py --claims path/to/claims_clean.csv
```

The script needs Python 3, pandas, NumPy and Matplotlib.

## Use of AI

Gemini was used for audit briefs, code explanations and SQL drafts. Only provider-level summaries and aggregated tables were shared, never patient rows, BeneIDs or dates of birth. Every AI answer was checked against the SQL and Python results, and the mistakes found are logged in `4_GenAI/ai_error_log.txt`.
