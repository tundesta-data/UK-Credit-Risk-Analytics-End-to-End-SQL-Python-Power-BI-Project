# UK Credit Risk Analytics | End-to-End SQL, Python & Power BI Project
PostgreSQL + Python + Scikit-learn + Power BI Project | Synthetic UK Lending Data | From Raw Loan Applications to a Probability-of-Default Model and a Risk Dashboard

> **Note:** the dataset is fully synthetic (seed 20261107). Headline numbers such as the 35% default rate and the month-6 default pattern are artefacts of how the data was generated, so this project focuses on method, validation and communication, not real-world conclusions.

## Table Of Contents
* [Project Overview](#project-overview)
* [Tools & Technologies](#tools--technologies)
* [Dataset Overview](#dataset-overview)
* [Data Quality & Cleaning](#data-quality--cleaning)
* [Exploratory Analysis](#exploratory-analysis)
* [Machine Learning Model](#machine-learning-model)
* [Predictions & Forecast](#predictions--forecast)
* [Power BI Dashboard](#power-bi-dashboard)
* [Key Metrics](#key-metrics)
* [Key Insights](#key-insights)
* [Executive Summary](#executive-summary)
* [Recommendations](#recommendations)
* [Limitations](#limitations)
* [How To Run](#how-to-run)
* [Repository Structure](#repository-structure)
* [Skills Demonstrated](#skills-demonstrated)

---

### Project Overview
A UK lender wants to know which applicants will default within 12 months, what drives that risk, and how the loan book is performing. This project answers that question in three layers. **PostgreSQL** holds a layered data warehouse (raw, staging, analytics) and answers 30+ business questions. **Python** builds an out-of-time validated probability-of-default (PD) model, forecasts defaults for recent loans and re-scores declined applicants. **Power BI** presents the results in a 5-page interactive dashboard with an adjustable loss-given-default (LGD) assumption.

The pipeline covers 100,000 loan applications, 62,567 booked loans and about 2.2 million rows across 7 tables. A key design principle throughout is **point-in-time feature construction**: only information available at the application date is used, to prevent target leakage.

---

### Tools & Technologies
* **PostgreSQL** → Layered warehouse (raw, staging, analytics), validation checks, analytical views and business queries
* **Python (Jupyter Notebook)** → Data preparation, feature engineering, modelling, evaluation and predictions
* **Scikit-learn** → Logistic regression, histogram gradient boosting, pipelines and metrics
* **Pandas / NumPy / SciPy / Matplotlib / Seaborn / Joblib** → Data processing, statistical tests, charts and model saving
* **Power BI Desktop** → 5-page interactive dashboard, star schema and 50+ DAX measures
* **Power Query (M)** → Merging PostgreSQL tables with the model scores
* **SQL** → Window functions, CTEs, conditional aggregation, point-in-time joins
* **GitHub** → Version control and documentation

---

### Dataset Overview

**The seven tables (as at 7 Nov 2026)**

| Table | Rows | One row is... |
|-------|------|---------------|
| customers | 80,000 | one borrower |
| loan_applications | 100,000 | one application (Jan 2022 to Nov 2026) |
| loan_accounts | 62,567 | one drawn (booked) loan |
| monthly_account_performance | 750,804 | one account in one month (months 1 to 12) |
| external_bureau_accounts | 150,000 | one external credit tradeline |
| bureau_monthly_history | 900,000 | one tradeline in one month (months 1 to 6) |
| previous_applications | 120,000 | one past credit application |

**Application funnel**

100,000 applications → 65,145 approved (65.1%) → 62,567 booked (2,578 approved but not drawn) → 21,986 defaulted within 12 months.

**The target**

`default_within_12_months` (1 = default, 0 = performing, NULL = not booked). It matches `loan_accounts.default_flag_12m` exactly. Only booked loans have a target, and only **mature** loans (booked on or before 7 Nov 2025, so a full 12-month window exists) are used for modelling: **49,829 loans with a 35.2% default rate**.

---

### Data Quality & Cleaning
Keys are clean (zero orphan foreign keys, zero duplicate IDs), but seven issues had to be handled and documented:

| # | Issue | Size | How it was handled |
|---|-------|------|--------------------|
| 1 | Performance snapshots dated after the as-of date | 79,663 rows | Filtered out of the current-book view |
| 2 | Loans booked after 7 Nov 2025 have no full 12-month window | 12,738 loans | Excluded from training, forecast instead |
| 3 | Every default happens in month 6 (synthetic artefact) | 21,986 defaults | Flagged, vintage curves not over-interpreted |
| 4 | Previous applications dated after the current application | 16.9% of rows | Counted only if dated before the application |
| 5 | Customer-since date later than the application date | 16,437 applications | Tenure floored at 0 and flagged |
| 6 | Employment years greater than age minus 16 | 8,970 customers | Capped at age minus 16 and flagged |
| 7 | DTI capped at 1.50, negative affordability, approved with negative surplus | 7,211 / 6,840 / 2,459 | Kept as signals. The 2,459 became a policy-breach finding |

**Warehouse design**
* `raw` → untouched copy of the 7 CSVs
* `staging` → typed, cleaned and flagged tables with primary keys, foreign keys and indexes
* `analytics` → views read by Python and Power BI: `dim_customer`, `dim_account`, `fact_application`, `fact_account_month`, `bureau_customer_summary`, `vw_model_base`

17 validation checks (12 integrity checks that must return 0, plus 5 known data-quality counts) run on load.

**Point-in-time join (leakage prevention)**
```sql
LEFT JOIN staging.previous_applications p
       ON p.customer_id = a.customer_id
      AND p.application_date < a.application_date
```

**Leakage rule:** nothing from `monthly_account_performance`, `account_status`, `default_flag_12m`, `approved_amount_gbp` or `application_outcome` is used as a model feature. Age and region are excluded from the model and used only in the fairness review. Bureau tables have no snapshot date, so they are treated as known at application (a stated assumption).

---

### Exploratory Analysis

- Default rate and share of all defaults by credit score band
```sql
SELECT score_band,
       COUNT(*) AS loans,
       SUM(default_within_12_months) AS defaults,
       ROUND(100.0 * AVG(default_within_12_months), 1) AS default_rate_pct,
       ROUND(100.0 * SUM(default_within_12_months)
             / SUM(SUM(default_within_12_months)) OVER (), 1) AS share_of_all_defaults_pct
FROM analytics.fact_application
WHERE is_mature = 1
GROUP BY score_band
ORDER BY score_band;
```

- Is pricing risk-based? Average APR vs default rate by score band
```sql
SELECT score_band,
       ROUND(AVG(offered_apr_pct), 2) AS avg_apr_pct,
       ROUND(100.0 * AVG(default_within_12_months), 1) AS default_rate_pct
FROM analytics.fact_application
WHERE is_mature = 1
GROUP BY score_band
ORDER BY score_band;
```

- Affordability policy breach: approved with a negative monthly surplus
```sql
SELECT flag_policy_breach_affordability AS negative_surplus_approved,
       COUNT(*) AS booked_loans,
       ROUND(SUM(approved_amount_gbp) / 1e6, 2) AS volume_gbp_m,
       ROUND(100.0 * AVG(default_within_12_months), 1) AS default_rate_pct
FROM analytics.fact_application
WHERE is_booked = 1
GROUP BY flag_policy_breach_affordability;
```

- Early warning: does a missed payment in months 1 to 3 predict default?
```sql
WITH early AS (
    SELECT account_id,
           MAX(CASE WHEN months_on_book <= 3 THEN missed_payment_flag ELSE 0 END) AS missed_in_first_3m,
           MAX(CASE WHEN months_on_book <= 3 AND days_past_due >= 30 THEN 1 ELSE 0 END) AS dpd30_in_first_3m
    FROM analytics.fact_account_month
    GROUP BY account_id
)
SELECT e.missed_in_first_3m, e.dpd30_in_first_3m,
       COUNT(*) AS accounts,
       ROUND(100.0 * AVG(a.default_flag_12m), 1) AS default_rate_pct
FROM early e
JOIN analytics.dim_account a USING (account_id)
WHERE a.is_mature = 1
GROUP BY e.missed_in_first_3m, e.dpd30_in_first_3m
ORDER BY 1, 2;
```

The full set of business queries covers portfolio overview, underwriting, default drivers, risk segmentation, exposure and loss, repayment behaviour (roll rates and vintages), bureau history and a customer view. Skills used include window functions (`NTILE`, `LAG`, `LEAD`, running totals), CTEs, `DISTINCT ON`, `FILTER` and conditional aggregation.

---

### Machine Learning Model

**Probability of Default (PD) Model**
* **Objective:** Predict the probability that a booked loan defaults within 12 months, using only application-time information
* **Training data:** 49,829 mature booked loans
* **Features:** 31 application-time features (27 numeric and 4 categorical) including credit score, DTI, utilisation, missed payments, affordability, loan-to-income, payment-to-income, previous-application counts and bureau summaries
* **Models compared:** Logistic Regression and Histogram Gradient Boosting, both in scikit-learn Pipelines (imputation, scaling, one-hot encoding)
* **Validation:** out-of-time split. Train Jan 2022 to Jun 2024 (32,400 loans), test Jul 2024 to Nov 2025 (17,429 loans)

**Results on the out-of-time test set**

| Model | ROC-AUC | Gini | KS | PR-AUC | Brier |
|-------|---------|------|----|--------|-------|
| Logistic Regression | 0.939 | 0.879 | 0.721 | 0.905 | 0.093 |
| Gradient Boosting | 0.939 | 0.877 | 0.718 | 0.904 | 0.093 |

The simple logistic regression matches gradient boosting, so the interpretable model was chosen: in regulated lending, an explainable model that performs equally well wins.

**Feature strength (Information Value):** credit score 3.2 (suspiciously strong, flagged as a synthetic artefact), missed payments 0.52, DTI 0.51, affordability 0.37. Age, region, bureau and previous-application features score close to 0.

**Cost-based cut-off**

A missed defaulter is assumed to cost 75% of the loan and a wrongly declined good customer 10%. The PD cut-off that minimises total cost on the test set is **0.09**:
```python
cuts = np.arange(0.05, 0.95, 0.01); cost = []
for c in cuts:
    reject = p >= c
    cost.append(((~reject) & (y_test.values==1)).dot(amt*0.75)
              + (reject & (y_test.values==0)).dot(amt*0.10))
best_cut = cuts[int(np.argmin(cost))]
```
At this cut-off, approval on the test set is 39.6% and the default rate among approved loans falls from 35.2% to 2.2%.

**Scorecard:** PD is converted to points using the industry convention: base score 600 at 50:1 good:bad odds, with 20 points to double the odds.

**Explainability:** standardised logistic regression coefficients, odds ratios and permutation importance.

**Fairness review (UK Equality Act 2010 and FCA Consumer Duty context):** age and region were excluded from the features. Predicted PD tracks actual default in every age band, and approval ratios versus the best group stay above the 0.8 four-fifths threshold for every group. The lowest are Unemployed (0.875) and age 65+ (0.897), noted as monitoring points.

**Critical note on leakage:** the model uses only application-time fields, point-in-time previous-application counts and a time-based test set. No monthly performance, outcome or post-origination field is used.

---

### Predictions & Forecast

* **Forecast for recent loans:** 12,738 loans booked after 7 Nov 2025 have not completed their 12-month window. The model forecasts **4,465 defaults** and **£27.7M expected loss** on £88.7M exposure (PD × exposure × LGD at 75%).
* **Backtest:** because the data is synthetic, the recent loans carry recorded outcomes. Recorded defaults are **4,429**, so the forecast is within +0.8%, with AUC 0.938 on the recent cohort. A real lender would wait 12 months.
* **Re-scoring declined applicants:** 2,081 applicants declined by the current decision engine have a predicted PD below 9% (average 2.8%), representing £15.5M requested.
* **Single and batch predictions:** a `predict_applicant` function returns PD, score points, risk grade, decision and the top risk reasons. A batch mode scores a CSV of new applicants.
* **What-if analysis:** PD by credit score at DTI levels of 30%, 60%, 90% and 120% against the approval cut-off.
* **Learning point (multicollinearity):** in the single-applicant demo, negative affordability appears to lower risk because it overlaps with DTI and income. The PD is still accurate, but the individual reason codes are not. A WoE-binned scorecard with sign checks is the standard fix.

---

### Power BI Dashboard
The Power BI report has 5 pages, a star schema and 50+ DAX measures, with synced slicers (Year, UK Region, Loan Product, Score Band) and a loss-given-default (LGD) slicer that drives the expected loss measures.

* **Executive Overview** → KPI cards, application funnel (applications, approved, booked), booked volume and expected loss by product, approval and default trend, key findings and recommended actions
* **Portfolio Risk Drivers** → Default rate by missed payments and affordability, loans vs defaults by score band, score band by DTI heatmap
* **Borrower Segmentation** → Default rate by income and employment, pricing vs risk, fairness check by age band, region gap cards
* **Repayment and Delinquency** → Status by months on book, DPD buckets, arrears and DPD30+ by quarter, early-warning chart
* **Model Monitoring and Forecast** → AUC, Gini and KS cards, predicted vs actual by grade, current engine vs model decision matrix, forecast vs recorded defaults, expected loss under higher PDs

**Data model:** `fact_application` and `fact_account_month` connected to `dim_customer`, `dim_account` and `DimDate` with single-direction, one-to-many relationships. Model scores from Python (`predictions_all.csv`) are merged into `fact_application` in Power Query.

**Connection:** Import mode from local PostgreSQL plus two CSV files from the notebooks.

---

#### Dashboard Screenshots

<!-- Upload your screenshots to the /images folder and keep these file names, or edit the paths -->

**Executive Overview**

<img width="713" height="402" alt="Screenshot 2026-12-14 160249" src="https://github.com/user-attachments/assets/2a0f03ce-e7a6-47b6-9df9-a89d95c5249d" />


**Portfolio Risk Drivers**

<img width="716" height="400" alt="Screenshot 2026-12-14 160425" src="https://github.com/user-attachments/assets/224413f8-e3e4-47eb-9bc9-0d24c532c778" />


**Borrower Segmentation**

<img width="712" height="401" alt="Screenshot 2026-12-14 160533" src="https://github.com/user-attachments/assets/5741c9eb-8d93-4a04-872f-5850c138eed8" />


**Repayment and Delinquency**

<img width="714" height="402" alt="Screenshot 2026-12-14 160640" src="https://github.com/user-attachments/assets/7cb163cb-c5fe-465b-b037-357e09b1631d" />


**Model Monitoring and Forecast**

<img width="713" height="401" alt="Screenshot 2026-12-14 160738" src="https://github.com/user-attachments/assets/2128fef7-acbd-4b8b-b633-14d48310313d" />


---

### Key Metrics
- **Applications:** 100,000
- **Approval Rate:** 65.1% (65,145 approved)
- **Booked Loans:** 62,567 (£435.46M booked volume)
- **Mature Loans:** 49,829
- **Default Rate (mature loans):** 35.2%
- **Expected Loss (all booked loans, 75% LGD):** £135.88M (31.2% of booked volume)
- **Affordability Policy Breach:** 2,367 loans, £32.4M, 72.6% default rate
- **Model ROC-AUC / Gini / KS / Brier:** 0.939 / 0.879 / 0.721 / 0.093
- **PD Cut-off:** 0.09 (cost-optimal)
- **Forecast vs Recorded Defaults (recent loans):** 4,465 vs 4,429 (+0.8%)
- **Missed Good Customers:** 2,081 declined applicants with PD below 9% (£15.5M requested)
- **DPD30+ / DPD90+ Rate:** 7.61% / 2.60%
- **Payment Ratio:** 90.75%

---

### Key Insights
1. Credit score is the strongest driver of default: the default rate falls from 99.7% for scores of 500 or below to 0.3% for scores above 740.
2. Score bands 501 to 620 hold about 35% of mature loans but account for 67% of all defaults.
3. Pricing ignores risk: average APR is about 13.6% in every score band, while default rates range from 0.3% to 99.7%.
4. Missed payments are a steep, consistent signal: default is 21.0% with none, 52.5% with two and 100% from six upwards.
5. Affordability matters: loans booked with a negative monthly surplus default at 72.6% against 33.8% for the rest (£32.4M of volume).
6. A missed payment in months 1 to 3 more than triples default risk, from 23.4% to 78.3%.
7. Income is a real driver (47.3% default below £20k against 26.6% above £70k), while region, housing and age barely move risk. The gap between the highest and lowest region is only 2.0 points.
8. Bureau and previous-application features add almost no signal in this synthetic data, which is reported honestly as a finding.
9. A simple logistic regression matches gradient boosting (AUC 0.939), and the model's forecast for recent loans is within 1% of recorded defaults.

---

### Executive Summary
This project analysed 100,000 loan applications across 7 tables to find what drives default and how the loan book performs. A point-in-time probability-of-default model reaches an AUC of 0.94 on an out-of-time test set. At a cost-optimal cut-off it would reduce the default rate among approved loans from 35.2% to 2.2%, and it would approve 2,081 applicants that the current engine declined. The most important commercial finding is that pricing does not follow risk: every score band pays roughly the same APR while default risk ranges from under 1% to nearly 100%. A further £32.4M was booked below the affordability line and defaulted at 72.6%.

---

### Recommendations
* Introduce risk-based pricing so that APR reflects the score band rather than a flat rate.
* Add a hard affordability check at approval to stop loans being booked with a negative monthly surplus.
* Trigger early collections activity after a missed payment in months 1 to 3, since it more than triples default risk.
* Focus underwriting attention on score bands 501 to 620, which hold a third of loans and two thirds of defaults.
* Review the decision cut-off against several loss and margin assumptions instead of relying on a single one.
* Monitor the model through population stability, calibration by grade and approval rates across age bands, using the dashboard as the monitoring view.
* Extend the model with a WoE-binned scorecard and sign checks to give stable, regulator-friendly reason codes.

---

### Limitations
* The data is **synthetic**. The 35% default rate is far above a real UK unsecured book.
* Every default occurs in month 6, so vintage and status-by-month curves show a step, not a realistic shape.
* Bureau data carries no signal and has no snapshot date, so it is treated as known at application.
* Recorded outcomes on the 12,738 recent loans exist only because the data is synthetic.
* The cost-based cut-off and the 75% LGD are assumptions, and the model approves only about 28% of all applications at that cut-off.
* Credit score has an Information Value of 3.2, which would warrant a leakage investigation on real data.

---

### How To Run

**1. Database (PostgreSQL)**
1. Create a database: `CREATE DATABASE credit_risk;`
2. Place the 7 CSVs in a folder and edit the 7 `\copy` paths in `01_setup_load_clean.sql`.
3. Run `01_setup_load_clean.sql` in psql or the pgAdmin PSQL Tool (`\copy` does not work in the normal query window).
4. Check the final query returns 49,829 rows and a default rate of about 35%.
5. Run `02_business_analysis.sql` one query at a time.

**2. Python**
```bash
pip install pandas numpy matplotlib seaborn scipy scikit-learn joblib
```
1. Put the CSVs in a `data/` folder next to the notebooks.
2. Run `03_credit_risk_model.ipynb` top to bottom (creates `model_scores.csv` and `model_metrics.csv`).
3. Run `04_predictions.ipynb` (creates `pd_model.joblib`, `predictions_all.csv` and the new-applicant files).

**3. Power BI**
1. Open `credit_risk_dashboard.pbix`.
2. Update the PostgreSQL server and database, and the file paths for `predictions_all.csv` and `model_metrics.csv`.
3. Refresh the data.

---

### Repository Structure
```
uk-credit-risk-analytics/
├── README.md
├── sql/
│   ├── 01_setup_load_clean.sql
│   └── 02_business_analysis.sql
├── notebooks/
│   ├── 03_credit_risk_model.ipynb
│   └── 04_predictions.ipynb
├── powerbi/
│   └── credit_risk_dashboard.pbix
├── images/            (one screenshot per dashboard page)
└── data/
    └── README.md      (dataset description, not the CSV files)
```

---

### Skills Demonstrated
* **SQL:** layered warehouse design, validation checks, point-in-time joins, window functions, CTEs
* **Python:** feature engineering, scikit-learn pipelines, out-of-time validation, calibration, fairness analysis, scorecards, model persistence
* **Credit risk:** PD, LGD, expected loss, KS, Gini, Information Value, roll rates, vintages, cut-off optimisation
* **Power BI:** star schema, Power Query merges, DAX (CALCULATE, SUMX, ALLSELECTED, variables), what-if parameters, dynamic KPI subtitles
* **Communication:** insight-led dashboard titles, documented data-quality decisions, honest limitations

---

### Links

| Resource | Link |
|----------|------|
| 💻 GitHub Repository | [View Code][(https://github.com/tundesta-data/UK-Credit-Risk-Analytics)](https://github.com/tundesta-data/UK-Credit-Risk-Analytics-End-to-End-SQL-Python-Power-BI-Project/blob/main/03_credit_risk_model.ipynb), https://github.com/tundesta-data/UK-Credit-Risk-Analytics-End-to-End-SQL-Python-Power-BI-Project/blob/main/04_predictions.ipynb|
| 📊 Dashboard Screenshots | See the [images]([images/](https://github.com/tundesta-data/UK-Credit-Risk-Analytics-End-to-End-SQL-Python-Power-BI-Project/blob/main/Credit%20Risk%20Report%20PDF.pdf)) folder |
| 🔗 LinkedIn | (https://www.linkedin.com/in/tunde-adebayo-1651aa21b/) |

*By Tunde Adebayo | Data Analyst*
