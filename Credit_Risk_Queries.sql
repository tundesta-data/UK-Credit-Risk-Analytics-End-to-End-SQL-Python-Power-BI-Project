-- ---------------------------------------------------------------------
-- 0. SCHEMAS
-- ---------------------------------------------------------------------
DROP SCHEMA IF EXISTS analytics CASCADE;
DROP SCHEMA IF EXISTS staging   CASCADE;
DROP SCHEMA IF EXISTS raw       CASCADE;
CREATE SCHEMA raw;
CREATE SCHEMA staging;
CREATE SCHEMA analytics;

-- ---------------------------------------------------------------------
-- 1.1 RAW TABLES  (types match the CSVs; no constraints yet)
-- ---------------------------------------------------------------------
CREATE TABLE raw.customers (
    customer_id                         BIGINT,
    age                                 INT,
    uk_region                           TEXT,
    employment_status                   TEXT,
    employment_years                    NUMERIC(5,1),
    annual_income_gbp                   NUMERIC(12,2),
    housing_status                      TEXT,
    dependants                          INT,
    customer_since_date                 DATE,
    consent_for_credit_reference_check  BOOLEAN
);

CREATE TABLE raw.loan_applications (
    application_id                      BIGINT,
    customer_id                         BIGINT,
    application_date                    DATE,
    loan_product                        TEXT,
    loan_purpose                        TEXT,
    requested_amount_gbp                NUMERIC(12,2),
    approved_amount_gbp                 NUMERIC(12,2),
    loan_term_months                    INT,
    offered_apr_pct                     NUMERIC(6,2),
    annual_income_at_application_gbp    NUMERIC(12,2),
    debt_to_income_ratio                NUMERIC(8,4),
    credit_utilisation_ratio            NUMERIC(8,4),
    credit_reference_score              INT,
    missed_payments_previous_12m        INT,
    delinquencies_previous_24m          INT,
    affordability_surplus_monthly_gbp   NUMERIC(12,2),
    application_decision                TEXT,
    account_id                          NUMERIC(12,1),   -- arrives as "5000001.0"
    default_within_12_months            NUMERIC(3,1),    -- arrives as "1.0"/"0.0"/blank
    application_outcome                 TEXT,
    data_as_of_date                     DATE
);

CREATE TABLE raw.loan_accounts (
    account_id                          BIGINT,
    application_id                      BIGINT,
    customer_id                         BIGINT,
    origination_date                    DATE,
    maturity_date                       DATE,
    original_principal_gbp              NUMERIC(12,2),
    annual_percentage_rate              NUMERIC(6,2),
    contract_term_months                INT,
    scheduled_monthly_payment_gbp       NUMERIC(12,2),
    account_status_at_2026_11_07        TEXT,
    default_flag_12m                    INT
);

CREATE TABLE raw.monthly_account_performance (
    performance_id                      BIGINT,
    account_id                          BIGINT,
    application_id                      BIGINT,
    customer_id                         BIGINT,
    performance_month_number            INT,
    snapshot_date                       DATE,
    scheduled_payment_gbp               NUMERIC(12,2),
    actual_payment_gbp                  NUMERIC(12,2),
    days_past_due                       INT,
    missed_payment_flag                 INT,
    arrears_balance_gbp                 NUMERIC(12,2),
    outstanding_principal_gbp           NUMERIC(12,2),
    credit_utilisation_ratio            NUMERIC(8,4),
    account_status                      TEXT
);

CREATE TABLE raw.external_bureau_accounts (
    bureau_account_id                   BIGINT,
    customer_id                         BIGINT,
    lender_type                         TEXT,
    credit_product                      TEXT,
    account_open_date                   DATE,
    credit_limit_gbp                    NUMERIC(12,2),
    current_balance_gbp                 NUMERIC(12,2),
    current_days_past_due_band          INT,
    account_closed_flag                 INT,
    credit_status                       TEXT
);

CREATE TABLE raw.bureau_monthly_history (
    bureau_month_id                     BIGINT,
    bureau_account_id                   BIGINT,
    customer_id                         BIGINT,
    observation_month                   INT,
    days_past_due_band                  INT,
    reported_balance_gbp                NUMERIC(12,2),
    payment_status                      TEXT
);

CREATE TABLE raw.previous_applications (
    previous_application_id             BIGINT,
    customer_id                         BIGINT,
    application_date                    DATE,
    product_type                        TEXT,
    requested_amount_gbp                NUMERIC(12,2),
    decision                            TEXT,
    offered_apr_pct                     NUMERIC(6,2),
    reason_code                         TEXT
);

-- ---------------------------------------------------------------------
-- 1.2 LOAD CSVs
--   Option A (psql / pgAdmin "PSQL Tool"): change the folder path and run.
--   Option B (pgAdmin GUI): right-click each raw table > Import/Export Data,
--            Format = csv, Header = ON.
-- ---------------------------------------------------------------------
\copy raw.customers                   FROM 'C:/credit_risk/data/customers.csv'                   CSV HEADER
\copy raw.loan_applications           FROM 'C:/credit_risk/data/loan_applications.csv'           CSV HEADER
\copy raw.loan_accounts               FROM 'C:/credit_risk/data/loan_accounts.csv'               CSV HEADER
\copy raw.monthly_account_performance FROM 'C:/credit_risk/data/monthly_account_performance.csv' CSV HEADER
\copy raw.external_bureau_accounts    FROM 'C:/credit_risk/data/external_bureau_accounts.csv'    CSV HEADER
\copy raw.bureau_monthly_history      FROM 'C:/credit_risk/data/bureau_monthly_history.csv'      CSV HEADER
\copy raw.previous_applications       FROM 'C:/credit_risk/data/previous_applications.csv'       CSV HEADER



-- ---------------------------------------------------------------------
-- 1.3 VALIDATION: ROW COUNTS (expected values in comments)
-- ---------------------------------------------------------------------
SELECT 'customers' AS table_name, COUNT(*) AS row_count FROM raw.customers                  -- 80,000
UNION ALL SELECT 'loan_applications',           COUNT(*) FROM raw.loan_applications         -- 100,000
UNION ALL SELECT 'loan_accounts',               COUNT(*) FROM raw.loan_accounts             -- 62,567
UNION ALL SELECT 'monthly_account_performance', COUNT(*) FROM raw.monthly_account_performance -- 750,804
UNION ALL SELECT 'external_bureau_accounts',    COUNT(*) FROM raw.external_bureau_accounts  -- 150,000
UNION ALL SELECT 'bureau_monthly_history',      COUNT(*) FROM raw.bureau_monthly_history    -- 900,000
UNION ALL SELECT 'previous_applications',       COUNT(*) FROM raw.previous_applications;    -- 120,000

-- --------------------------------------------------------------------
-- USING SELECT TO VIEW ALL THE TABLES
-- --------------------------------------------------------------------

SELECT *
FROM raw.bureau_monthly_history;

SELECT *
FROM raw.customers;

SELECT *
FROM raw.external_bureau_accounts;

SELECT *
FROM raw.loan_accounts;

SELECT *
FROM raw.loan_applications;

SELECT *
FROM raw.monthly_account_performance;

SELECT *
FROM raw.previous_applications;

-- ---------------------------------------------------------------------
-- 1.4 VALIDATION: KEYS, ORPHANS, NULLS, BUSINESS RULES
--     Expected: every "should be 0" check returns 0.
-- ---------------------------------------------------------------------
SELECT 'dup customer_id'            AS check_name, COUNT(*) - COUNT(DISTINCT customer_id)    AS issues FROM raw.customers
UNION ALL SELECT 'dup application_id',  COUNT(*) - COUNT(DISTINCT application_id) FROM raw.loan_applications
UNION ALL SELECT 'dup account_id',      COUNT(*) - COUNT(DISTINCT account_id)     FROM raw.loan_accounts
UNION ALL SELECT 'orphan app->customer',
       COUNT(*) FROM raw.loan_applications a LEFT JOIN raw.customers c USING (customer_id) WHERE c.customer_id IS NULL
UNION ALL SELECT 'orphan account->app',
       COUNT(*) FROM raw.loan_accounts l LEFT JOIN raw.loan_applications a USING (application_id) WHERE a.application_id IS NULL
UNION ALL SELECT 'orphan perf->account',
       COUNT(*) FROM raw.monthly_account_performance p LEFT JOIN raw.loan_accounts l USING (account_id) WHERE l.account_id IS NULL
UNION ALL SELECT 'orphan bureau->customer',
       COUNT(*) FROM raw.external_bureau_accounts b LEFT JOIN raw.customers c USING (customer_id) WHERE c.customer_id IS NULL
UNION ALL SELECT 'orphan bureau_hist->bureau',
       COUNT(*) FROM raw.bureau_monthly_history h LEFT JOIN raw.external_bureau_accounts b USING (bureau_account_id) WHERE b.bureau_account_id IS NULL
UNION ALL SELECT 'orphan prev_app->customer',
       COUNT(*) FROM raw.previous_applications p LEFT JOIN raw.customers c USING (customer_id) WHERE c.customer_id IS NULL
UNION ALL SELECT 'approved > requested',
       COUNT(*) FROM raw.loan_applications WHERE approved_amount_gbp > requested_amount_gbp
UNION ALL SELECT 'booked but no target',
       COUNT(*) FROM raw.loan_applications WHERE account_id IS NOT NULL AND default_within_12_months IS NULL
UNION ALL SELECT 'target mismatch app vs account',
       COUNT(*) FROM raw.loan_applications a JOIN raw.loan_accounts l ON l.application_id = a.application_id
       WHERE a.default_within_12_months::INT <> l.default_flag_12m
-- Known data-quality issues (expected NON-zero; we handle them in staging):
UNION ALL SELECT 'DQ: snapshot after as-of date (79,663)',
       COUNT(*) FROM raw.monthly_account_performance WHERE snapshot_date > DATE '2026-11-07'
UNION ALL SELECT 'DQ: booked < 12m before as-of (12,738)',
       COUNT(*) FROM raw.loan_applications WHERE account_id IS NOT NULL AND application_date > DATE '2025-11-07'
UNION ALL SELECT 'DQ: customer_since after application (16,437)',
       COUNT(*) FROM raw.loan_applications a JOIN raw.customers c USING (customer_id) WHERE c.customer_since_date > a.application_date
UNION ALL SELECT 'DQ: employment_years > age-16 (8,970)',
       COUNT(*) FROM raw.customers WHERE employment_years > age - 16
UNION ALL SELECT 'DQ: approved with negative surplus (2,459)',
       COUNT(*) FROM raw.loan_applications WHERE application_decision = 'Approved' AND affordability_surplus_monthly_gbp < 0;


-- ---------------------------------------------------------------------
-- 2. STAGING: typed, cleaned, flagged, constrained
-- ---------------------------------------------------------------------
CREATE TABLE staging.customers AS
SELECT
    customer_id,
    age,
    uk_region,
    employment_status,
    employment_years                                       AS employment_years_raw,
    LEAST(employment_years, GREATEST(age - 16, 0))         AS employment_years,
    (employment_years > age - 16)::INT                     AS flag_employment_years_capped,
    annual_income_gbp,
    housing_status,
    dependants,
    customer_since_date,
    consent_for_credit_reference_check
FROM raw.customers;

CREATE TABLE staging.loan_applications AS
SELECT
    a.application_id,
    a.customer_id,
    a.application_date,
    DATE_TRUNC('month', a.application_date)::DATE          AS application_month,
    a.loan_product,
    a.loan_purpose,
    a.requested_amount_gbp,
    a.approved_amount_gbp,
    a.loan_term_months,
    a.offered_apr_pct,
    a.annual_income_at_application_gbp,
    a.debt_to_income_ratio,
    a.credit_utilisation_ratio,
    a.credit_reference_score,
    a.missed_payments_previous_12m,
    a.delinquencies_previous_24m,
    a.affordability_surplus_monthly_gbp,
    a.application_decision,
    a.account_id::BIGINT                                   AS account_id,
    a.default_within_12_months::INT                        AS default_within_12_months,
    a.application_outcome,
    (a.application_decision = 'Approved')::INT             AS is_approved,
    (a.account_id IS NOT NULL)::INT                        AS is_booked,
    -- Mature = a full 12-month outcome window exists before the as-of date
    (a.account_id IS NOT NULL AND a.application_date <= DATE '2025-11-07')::INT AS is_mature,
    (c.customer_since_date > a.application_date)::INT      AS flag_customer_since_after_app,
    GREATEST(a.application_date - c.customer_since_date, 0) AS customer_tenure_days,
    (a.application_decision = 'Approved' AND a.affordability_surplus_monthly_gbp < 0)::INT AS flag_policy_breach_affordability
FROM raw.loan_applications a
JOIN raw.customers c USING (customer_id);

CREATE TABLE staging.loan_accounts               AS SELECT * FROM raw.loan_accounts;
CREATE TABLE staging.external_bureau_accounts    AS SELECT * FROM raw.external_bureau_accounts;
CREATE TABLE staging.bureau_monthly_history      AS SELECT * FROM raw.bureau_monthly_history;
CREATE TABLE staging.previous_applications       AS SELECT * FROM raw.previous_applications;

CREATE TABLE staging.monthly_account_performance AS
SELECT p.*,
       (p.snapshot_date > DATE '2026-11-07')::INT AS is_future_snapshot
FROM raw.monthly_account_performance p;

-- Primary keys
ALTER TABLE staging.customers                   ADD PRIMARY KEY (customer_id);
ALTER TABLE staging.loan_applications           ADD PRIMARY KEY (application_id);
ALTER TABLE staging.loan_accounts               ADD PRIMARY KEY (account_id);
ALTER TABLE staging.monthly_account_performance ADD PRIMARY KEY (performance_id);
ALTER TABLE staging.external_bureau_accounts    ADD PRIMARY KEY (bureau_account_id);
ALTER TABLE staging.bureau_monthly_history      ADD PRIMARY KEY (bureau_month_id);
ALTER TABLE staging.previous_applications       ADD PRIMARY KEY (previous_application_id);

-- Foreign keys
ALTER TABLE staging.loan_applications           ADD FOREIGN KEY (customer_id)       REFERENCES staging.customers(customer_id);
ALTER TABLE staging.loan_accounts               ADD FOREIGN KEY (application_id)    REFERENCES staging.loan_applications(application_id);
ALTER TABLE staging.monthly_account_performance ADD FOREIGN KEY (account_id)        REFERENCES staging.loan_accounts(account_id);
ALTER TABLE staging.external_bureau_accounts    ADD FOREIGN KEY (customer_id)       REFERENCES staging.customers(customer_id);
ALTER TABLE staging.bureau_monthly_history      ADD FOREIGN KEY (bureau_account_id) REFERENCES staging.external_bureau_accounts(bureau_account_id);
ALTER TABLE staging.previous_applications       ADD FOREIGN KEY (customer_id)       REFERENCES staging.customers(customer_id);

-- Indexes for the joins we use most
CREATE INDEX ix_app_customer   ON staging.loan_applications (customer_id);
CREATE INDEX ix_perf_account   ON staging.monthly_account_performance (account_id, performance_month_number);
CREATE INDEX ix_bureau_cust    ON staging.external_bureau_accounts (customer_id);
CREATE INDEX ix_bhist_acct     ON staging.bureau_monthly_history (bureau_account_id);
CREATE INDEX ix_prev_cust_date ON staging.previous_applications (customer_id, application_date);

-- ---------------------------------------------------------------------
-- 3. ANALYTICS LAYER (what Power BI and Python read)
-- ---------------------------------------------------------------------

-- 3.1 Customer dimension with bands
CREATE VIEW analytics.dim_customer AS
SELECT
    customer_id, age,
    CASE WHEN age < 25 THEN '18-24' WHEN age < 35 THEN '25-34' WHEN age < 45 THEN '35-44'
         WHEN age < 55 THEN '45-54' WHEN age < 65 THEN '55-64' ELSE '65+' END          AS age_band,
    uk_region, employment_status, employment_years, flag_employment_years_capped,
    annual_income_gbp,
    CASE WHEN annual_income_gbp < 20000 THEN '1. <20k' WHEN annual_income_gbp < 30000 THEN '2. 20-30k'
         WHEN annual_income_gbp < 45000 THEN '3. 30-45k' WHEN annual_income_gbp < 70000 THEN '4. 45-70k'
         ELSE '5. 70k+' END                                                             AS income_band,
    housing_status, dependants, customer_since_date
FROM staging.customers;

-- 3.2 Customer-level bureau summary (treated as known at application time)
CREATE VIEW analytics.bureau_customer_summary AS
WITH hist AS (
    SELECT bureau_account_id,
           MAX(days_past_due_band)                                         AS worst_dpd_band_6m,
           SUM(CASE WHEN payment_status <> 'Up_to_date' THEN 1 ELSE 0 END) AS months_in_arrears_6m,
           MAX(CASE WHEN payment_status = 'Default' THEN 1 ELSE 0 END)     AS ever_default_6m
    FROM staging.bureau_monthly_history
    GROUP BY bureau_account_id
)
SELECT b.customer_id,
       COUNT(*)                                                    AS bureau_tradelines,
       SUM(CASE WHEN b.account_closed_flag = 0 THEN 1 ELSE 0 END)  AS bureau_open_tradelines,
       SUM(b.credit_limit_gbp)                                     AS bureau_total_limit_gbp,
       SUM(b.current_balance_gbp)                                  AS bureau_total_balance_gbp,
       ROUND(SUM(b.current_balance_gbp) / NULLIF(SUM(b.credit_limit_gbp), 0), 4) AS bureau_utilisation,
       MAX(b.current_days_past_due_band)                           AS bureau_current_worst_dpd_band,
       SUM(CASE WHEN b.credit_status = 'Adverse' THEN 1 ELSE 0 END) AS bureau_adverse_accounts,
       MAX(h.worst_dpd_band_6m)                                    AS bureau_worst_dpd_band_6m,
       SUM(h.months_in_arrears_6m)                                 AS bureau_months_in_arrears_6m,
       MAX(h.ever_default_6m)                                      AS bureau_any_default_6m
FROM staging.external_bureau_accounts b
JOIN hist h USING (bureau_account_id)
GROUP BY b.customer_id;

-- 3.3 Application fact: bands + POINT-IN-TIME previous-application features + bureau
CREATE VIEW analytics.fact_application AS
WITH prev AS (   -- only previous applications dated BEFORE this application (no leakage)
    SELECT a.application_id,
           COUNT(p.previous_application_id)                              AS prev_apps,
           SUM(CASE WHEN p.decision = 'Declined'  THEN 1 ELSE 0 END)     AS prev_declined,
           SUM(CASE WHEN p.decision = 'Approved'  THEN 1 ELSE 0 END)     AS prev_approved,
           SUM(CASE WHEN p.application_date >= a.application_date - INTERVAL '12 months' THEN 1 ELSE 0 END) AS prev_apps_12m,
           MIN(a.application_date - p.application_date)                  AS days_since_last_prev_app
    FROM staging.loan_applications a
    LEFT JOIN staging.previous_applications p
           ON p.customer_id = a.customer_id
          AND p.application_date < a.application_date
    GROUP BY a.application_id
)
SELECT
    a.*,
    EXTRACT(YEAR FROM a.application_date)::INT                          AS application_year,
    CONCAT(EXTRACT(YEAR FROM a.application_date)::INT, '-Q', EXTRACT(QUARTER FROM a.application_date)::INT) AS application_quarter,
    CASE WHEN a.credit_reference_score <= 500 THEN '1. <=500 Very Poor'
         WHEN a.credit_reference_score <= 560 THEN '2. 501-560 Poor'
         WHEN a.credit_reference_score <= 620 THEN '3. 561-620 Fair'
         WHEN a.credit_reference_score <= 680 THEN '4. 621-680 Good'
         WHEN a.credit_reference_score <= 740 THEN '5. 681-740 Very Good'
         ELSE '6. 741+ Excellent' END                                   AS score_band,
    CASE WHEN a.debt_to_income_ratio < 0.35 THEN '1. <35%'  WHEN a.debt_to_income_ratio < 0.50 THEN '2. 35-50%'
         WHEN a.debt_to_income_ratio < 0.75 THEN '3. 50-75%' WHEN a.debt_to_income_ratio < 1.00 THEN '4. 75-100%'
         ELSE '5. 100%+' END                                            AS dti_band,
    CASE WHEN a.credit_utilisation_ratio < 0.30 THEN '1. <30%' WHEN a.credit_utilisation_ratio < 0.50 THEN '2. 30-50%'
         WHEN a.credit_utilisation_ratio < 0.70 THEN '3. 50-70%' ELSE '4. 70%+' END AS utilisation_band,
    CASE WHEN a.offered_apr_pct < 10 THEN '1. <10%' WHEN a.offered_apr_pct < 15 THEN '2. 10-15%'
         WHEN a.offered_apr_pct < 20 THEN '3. 15-20%' ELSE '4. 20%+' END AS apr_band,
    CASE WHEN a.affordability_surplus_monthly_gbp < 0 THEN '1. Negative'
         WHEN a.affordability_surplus_monthly_gbp < 500 THEN '2. 0-500'
         WHEN a.affordability_surplus_monthly_gbp < 1000 THEN '3. 500-1,000'
         ELSE '4. 1,000+' END                                           AS affordability_band,
    COALESCE(p.prev_apps, 0)      AS prev_apps,
    COALESCE(p.prev_declined, 0)  AS prev_declined,
    COALESCE(p.prev_approved, 0)  AS prev_approved,
    COALESCE(p.prev_apps_12m, 0)  AS prev_apps_12m,
    p.days_since_last_prev_app,
    COALESCE(b.bureau_tradelines, 0)            AS bureau_tradelines,
    COALESCE(b.bureau_open_tradelines, 0)       AS bureau_open_tradelines,
    COALESCE(b.bureau_total_limit_gbp, 0)       AS bureau_total_limit_gbp,
    COALESCE(b.bureau_total_balance_gbp, 0)     AS bureau_total_balance_gbp,
    b.bureau_utilisation,
    COALESCE(b.bureau_current_worst_dpd_band, 0) AS bureau_current_worst_dpd_band,
    COALESCE(b.bureau_adverse_accounts, 0)      AS bureau_adverse_accounts,
    COALESCE(b.bureau_worst_dpd_band_6m, 0)     AS bureau_worst_dpd_band_6m,
    COALESCE(b.bureau_months_in_arrears_6m, 0)  AS bureau_months_in_arrears_6m,
    COALESCE(b.bureau_any_default_6m, 0)        AS bureau_any_default_6m,
    (b.customer_id IS NULL)::INT                AS flag_no_bureau_file
FROM staging.loan_applications a
LEFT JOIN prev p USING (application_id)
LEFT JOIN analytics.bureau_customer_summary b ON b.customer_id = a.customer_id;

-- 3.4 Account dimension
CREATE VIEW analytics.dim_account AS
SELECT l.account_id, l.application_id, l.customer_id, l.origination_date,
       DATE_TRUNC('month', l.origination_date)::DATE                       AS origination_month,
       CONCAT(EXTRACT(YEAR FROM l.origination_date)::INT, '-Q', EXTRACT(QUARTER FROM l.origination_date)::INT) AS vintage_quarter,
       l.maturity_date, l.original_principal_gbp, l.annual_percentage_rate,
       l.contract_term_months, l.scheduled_monthly_payment_gbp,
       l.account_status_at_2026_11_07 AS account_status_final,
       l.default_flag_12m,
       (l.origination_date <= DATE '2025-11-07')::INT                        AS is_mature
FROM staging.loan_accounts l;

-- 3.5 Monthly performance fact, ONLY snapshots on/before the as-of date
CREATE VIEW analytics.fact_account_month AS
SELECT p.performance_id, p.account_id, p.customer_id,
       p.performance_month_number   AS months_on_book,
       p.snapshot_date,
       DATE_TRUNC('month', p.snapshot_date)::DATE AS snapshot_month,
       p.scheduled_payment_gbp, p.actual_payment_gbp,
       p.days_past_due,
       CASE WHEN p.days_past_due = 0  THEN '0. Current'
            WHEN p.days_past_due < 30 THEN '1. 1-29 DPD'
            WHEN p.days_past_due < 60 THEN '2. 30-59 DPD'
            WHEN p.days_past_due < 90 THEN '3. 60-89 DPD'
            ELSE '4. 90+ DPD' END   AS dpd_bucket,
       p.missed_payment_flag, p.arrears_balance_gbp, p.outstanding_principal_gbp,
       p.credit_utilisation_ratio, p.account_status
FROM staging.monthly_account_performance p
WHERE p.is_future_snapshot = 0;

-- 3.6 Model base: mature booked loans, APPLICATION-TIME FEATURES ONLY + target
CREATE VIEW analytics.vw_model_base AS
SELECT
    f.application_id, f.customer_id, f.application_date,
    -- application-time features
    f.loan_product, f.loan_purpose, f.requested_amount_gbp, f.loan_term_months, f.offered_apr_pct,
    f.annual_income_at_application_gbp, f.debt_to_income_ratio, f.credit_utilisation_ratio,
    f.credit_reference_score, f.missed_payments_previous_12m, f.delinquencies_previous_24m,
    f.affordability_surplus_monthly_gbp, f.customer_tenure_days,
    f.prev_apps, f.prev_declined, f.prev_approved, f.prev_apps_12m, f.days_since_last_prev_app,
    f.bureau_tradelines, f.bureau_open_tradelines, f.bureau_total_limit_gbp, f.bureau_total_balance_gbp,
    f.bureau_utilisation, f.bureau_current_worst_dpd_band, f.bureau_adverse_accounts,
    f.bureau_worst_dpd_band_6m, f.bureau_months_in_arrears_6m, f.bureau_any_default_6m, f.flag_no_bureau_file,
    c.age, c.uk_region, c.employment_status, c.employment_years, c.housing_status, c.dependants,
    -- target
    f.default_within_12_months AS target_default_12m
FROM analytics.fact_application f
JOIN staging.customers c USING (customer_id)
WHERE f.is_booked = 1
  AND f.is_mature = 1;

-- Quick sanity check on the model base (expected: 49,829 rows, ~35% default rate)
SELECT COUNT(*) AS rows, ROUND(AVG(target_default_12m), 4) AS default_rate
FROM analytics.vw_model_base;


/* =====================================================================
   UK CREDIT RISK ANALYTICS  |  02_business_analysis.sql  (PostgreSQL 14+)
   Run AFTER 01_setup_load_clean.sql. Run one query at a time and write
   one sentence of insight under each result.
   Sections:
     A. Portfolio overview         E. Exposure & loss
     B. Approval / underwriting    F. Repayment behaviour & delinquency
     C. Default drivers            G. Bureau & credit history
     D. Risk segmentation          H. Customer view
   ===================================================================== */


/* =========================== A. PORTFOLIO OVERVIEW =========================== */

-- A1. Headline KPIs (the executive page cards)
SELECT
    COUNT(*)                                                         AS applications,
    SUM(is_approved)                                                 AS approved,
    ROUND(100.0 * SUM(is_approved) / COUNT(*), 1)                    AS approval_rate_pct,
    SUM(is_booked)                                                   AS booked_loans,
    ROUND(SUM(approved_amount_gbp) FILTER (WHERE is_booked = 1), 0)  AS booked_volume_gbp,
    ROUND(AVG(approved_amount_gbp) FILTER (WHERE is_booked = 1), 0)  AS avg_loan_gbp,
    SUM(default_within_12_months)                                    AS defaults_12m,
    ROUND(100.0 * AVG(default_within_12_months), 1)                  AS default_rate_pct_all_booked,
    ROUND(100.0 * AVG(default_within_12_months) FILTER (WHERE is_mature = 1), 1) AS default_rate_pct_mature
FROM analytics.fact_application;

-- A2. Application funnel by outcome
SELECT application_outcome,
       COUNT(*)                                        AS applications,
       ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 1) AS pct_of_total
FROM analytics.fact_application
GROUP BY application_outcome
ORDER BY applications DESC;

-- A3. Yearly trend: volume, approval rate, default rate (mature only for default)
SELECT application_year,
       COUNT(*)                                                       AS applications,
       ROUND(100.0 * AVG(is_approved), 1)                             AS approval_rate_pct,
       ROUND(SUM(approved_amount_gbp) FILTER (WHERE is_booked = 1) / 1e6, 2) AS booked_volume_gbp_m,
       ROUND(100.0 * AVG(default_within_12_months) FILTER (WHERE is_mature = 1), 1) AS mature_default_rate_pct
FROM analytics.fact_application
GROUP BY application_year
ORDER BY application_year;

-- A4. Product mix: volume, pricing and risk
SELECT loan_product,
       COUNT(*)                                                       AS applications,
       ROUND(100.0 * AVG(is_approved), 1)                             AS approval_rate_pct,
       SUM(is_booked)                                                 AS booked,
       ROUND(AVG(offered_apr_pct), 2)                                 AS avg_apr_pct,
       ROUND(AVG(approved_amount_gbp) FILTER (WHERE is_booked = 1), 0) AS avg_loan_gbp,
       ROUND(100.0 * AVG(default_within_12_months), 1)                AS default_rate_pct
FROM analytics.fact_application
GROUP BY loan_product
ORDER BY default_rate_pct DESC;


/* ========================= B. APPROVAL / UNDERWRITING ========================= */

-- B1. Approval rate by credit score band (is the decision engine risk-based?)
SELECT score_band,
       COUNT(*)                                AS applications,
       ROUND(100.0 * AVG(is_approved), 1)      AS approval_rate_pct,
       ROUND(100.0 * AVG(default_within_12_months), 1) AS default_rate_pct_if_booked
FROM analytics.fact_application
GROUP BY score_band
ORDER BY score_band;

-- B2. "Bad approvals": approved but high-risk profile (policy review list)
SELECT score_band,
       COUNT(*)                                             AS approved_loans,
       SUM(flag_policy_breach_affordability)                AS negative_affordability,
       SUM(CASE WHEN missed_payments_previous_12m >= 3 THEN 1 ELSE 0 END) AS three_plus_missed,
       ROUND(100.0 * AVG(default_within_12_months), 1)      AS default_rate_pct
FROM analytics.fact_application
WHERE is_approved = 1
GROUP BY score_band
ORDER BY score_band;

-- B3. Affordability policy breach: approved with negative monthly surplus
SELECT flag_policy_breach_affordability                     AS negative_surplus_approved,
       COUNT(*)                                             AS booked_loans,
       ROUND(SUM(approved_amount_gbp) / 1e6, 2)             AS volume_gbp_m,
       ROUND(100.0 * AVG(default_within_12_months), 1)      AS default_rate_pct
FROM analytics.fact_application
WHERE is_booked = 1
GROUP BY flag_policy_breach_affordability;

-- B4. Approved-but-not-drawn: who walks away? (pricing competitiveness)
SELECT loan_product,
       SUM(is_approved)                                                          AS approved,
       SUM(CASE WHEN application_outcome = 'Approved_Not_Drawn' THEN 1 ELSE 0 END) AS not_drawn,
       ROUND(100.0 * SUM(CASE WHEN application_outcome = 'Approved_Not_Drawn' THEN 1 ELSE 0 END)
             / NULLIF(SUM(is_approved), 0), 2)                                   AS not_drawn_pct,
       ROUND(AVG(offered_apr_pct) FILTER (WHERE application_outcome = 'Approved_Not_Drawn'), 2) AS apr_not_drawn,
       ROUND(AVG(offered_apr_pct) FILTER (WHERE is_booked = 1), 2)               AS apr_drawn
FROM analytics.fact_application
GROUP BY loan_product
ORDER BY not_drawn_pct DESC;

-- B5. Requested vs approved amount (how much do we cut back?)
SELECT loan_product,
       ROUND(AVG(requested_amount_gbp), 0)                         AS avg_requested_gbp,
       ROUND(AVG(approved_amount_gbp), 0)                          AS avg_approved_gbp,
       ROUND(100.0 * AVG(approved_amount_gbp / requested_amount_gbp), 1) AS avg_pct_of_request_granted
FROM analytics.fact_application
WHERE is_booked = 1
GROUP BY loan_product
ORDER BY avg_pct_of_request_granted;


/* ============================== C. DEFAULT DRIVERS ============================== */
-- All default-rate queries use MATURE booked loans (full 12-month window).

-- C1. Default rate by credit score band, with share of defaults
SELECT score_band,
       COUNT(*)                                                         AS loans,
       SUM(default_within_12_months)                                    AS defaults,
       ROUND(100.0 * AVG(default_within_12_months), 1)                  AS default_rate_pct,
       ROUND(100.0 * SUM(default_within_12_months) / SUM(SUM(default_within_12_months)) OVER (), 1) AS share_of_all_defaults_pct
FROM analytics.fact_application
WHERE is_mature = 1
GROUP BY score_band
ORDER BY score_band;

-- C2. Default rate by DTI band
SELECT dti_band, COUNT(*) AS loans,
       ROUND(100.0 * AVG(default_within_12_months), 1) AS default_rate_pct
FROM analytics.fact_application 
WHERE is_mature = 1
GROUP BY dti_band 
ORDER BY dti_band;

-- C3. Default rate by prior missed payments (behavioural signal)
SELECT LEAST(missed_payments_previous_12m, 5)         AS missed_payments_12m_capped_5,
       COUNT(*)                                       AS loans,
       ROUND(100.0 * AVG(default_within_12_months), 1) AS default_rate_pct
FROM analytics.fact_application 
WHERE is_mature = 1
GROUP BY 1 
ORDER BY 1;

-- C4. Default rate by utilisation, affordability and APR bands (one result, long format)
SELECT 'utilisation' AS driver, utilisation_band AS band, COUNT(*) AS loans,
       ROUND(100.0 * AVG(default_within_12_months), 1) AS default_rate_pct
FROM analytics.fact_application 
WHERE is_mature = 1 
GROUP BY utilisation_band
UNION ALL
SELECT 'affordability', affordability_band, COUNT(*), ROUND(100.0 * AVG(default_within_12_months), 1)
FROM analytics.fact_application 
WHERE is_mature = 1 
GROUP BY affordability_band
UNION ALL
SELECT 'apr', apr_band, COUNT(*), ROUND(100.0 * AVG(default_within_12_months), 1)
FROM analytics.fact_application 
WHERE is_mature = 1 
GROUP BY apr_band
ORDER BY driver, band;

-- C5. Default rate by loan purpose and term
SELECT loan_purpose, loan_term_months, COUNT(*) AS loans,
       ROUND(100.0 * AVG(default_within_12_months), 1) AS default_rate_pct
FROM analytics.fact_application 
WHERE is_mature = 1
GROUP BY loan_purpose, loan_term_months
HAVING COUNT(*) >= 200
ORDER BY default_rate_pct DESC
LIMIT 15;

-- C6. Demographics: region, employment, housing, age band (expect small differences)
SELECT 'region' AS dimension, d.uk_region AS segment, COUNT(*) AS loans,
       ROUND(100.0 * AVG(f.default_within_12_months), 1) AS default_rate_pct
FROM analytics.fact_application f JOIN analytics.dim_customer d USING (customer_id)
WHERE f.is_mature = 1 
GROUP BY d.uk_region
UNION ALL
SELECT 'employment', d.employment_status, COUNT(*), ROUND(100.0 * AVG(f.default_within_12_months), 1)
FROM analytics.fact_application f JOIN analytics.dim_customer d USING (customer_id)
WHERE f.is_mature = 1 
GROUP BY d.employment_status
UNION ALL
SELECT 'housing', d.housing_status, COUNT(*), ROUND(100.0 * AVG(f.default_within_12_months), 1)
FROM analytics.fact_application f JOIN analytics.dim_customer d USING (customer_id)
WHERE f.is_mature = 1 
GROUP BY d.housing_status
UNION ALL
SELECT 'age', d.age_band, COUNT(*), ROUND(100.0 * AVG(f.default_within_12_months), 1)
FROM analytics.fact_application f JOIN analytics.dim_customer d USING (customer_id)
WHERE f.is_mature = 1 
GROUP BY d.age_band
ORDER BY dimension, default_rate_pct DESC;

-- C7. Defaulters vs non-defaulters: average profile (compare means)
SELECT default_within_12_months                  AS defaulted,
       COUNT(*)                                  AS loans,
       ROUND(AVG(credit_reference_score), 0)     AS avg_score,
       ROUND(AVG(debt_to_income_ratio), 3)       AS avg_dti,
       ROUND(AVG(credit_utilisation_ratio), 3)   AS avg_utilisation,
       ROUND(AVG(missed_payments_previous_12m), 2) AS avg_missed_12m,
       ROUND(AVG(affordability_surplus_monthly_gbp), 0) AS avg_surplus_gbp,
       ROUND(AVG(offered_apr_pct), 2)            AS avg_apr,
       ROUND(AVG(prev_declined), 2)              AS avg_prev_declines,
       ROUND(AVG(bureau_adverse_accounts), 2)    AS avg_bureau_adverse
FROM analytics.fact_application
WHERE is_mature = 1
GROUP BY default_within_12_months;


/* ============================ D. RISK SEGMENTATION ============================ */

-- D1. Score decile analysis: the "rank-ordering" table every credit team uses
WITH scored AS (
    SELECT default_within_12_months AS bad,
           credit_reference_score,
           NTILE(10) OVER (ORDER BY credit_reference_score) AS score_decile  -- 1 = riskiest
    FROM analytics.fact_application
    WHERE is_mature = 1
), dec AS (
    SELECT score_decile,
           MIN(credit_reference_score) AS min_score,
           MAX(credit_reference_score) AS max_score,
           COUNT(*)                    AS loans,
           SUM(bad)                    AS bads,
           COUNT(*) - SUM(bad)         AS goods
    FROM scored GROUP BY score_decile
)
SELECT score_decile, min_score, max_score, loans, bads,
       ROUND(100.0 * bads / loans, 1)                                           AS bad_rate_pct,
       ROUND(100.0 * SUM(bads)  OVER (ORDER BY score_decile) / SUM(bads)  OVER (), 1) AS cum_bads_captured_pct,
       ROUND(100.0 * SUM(goods) OVER (ORDER BY score_decile) / SUM(goods) OVER (), 1) AS cum_goods_pct,
       -- KS statistic = max gap between the two cumulative curves
       ROUND(100.0 * (SUM(bads)  OVER (ORDER BY score_decile) / SUM(bads)  OVER ()
                    - SUM(goods) OVER (ORDER BY score_decile) / SUM(goods) OVER ()), 1) AS ks_gap_pct
FROM dec
ORDER BY score_decile;

-- D2. Risk heatmap: score band x DTI band (great Power BI matrix)
SELECT score_band, dti_band, COUNT(*) AS loans,
       ROUND(100.0 * AVG(default_within_12_months), 1) AS default_rate_pct
FROM analytics.fact_application
WHERE is_mature = 1
GROUP BY score_band, dti_band
ORDER BY score_band, dti_band;

-- D3. Rule-based risk grade (A-E) and how the book splits
WITH graded AS (
    SELECT *,
           CASE WHEN credit_reference_score > 680 AND missed_payments_previous_12m = 0 AND debt_to_income_ratio < 0.75 THEN 'A - Low'
                WHEN credit_reference_score > 620 AND missed_payments_previous_12m <= 1 THEN 'B - Moderate'
                WHEN credit_reference_score > 560 AND missed_payments_previous_12m <= 2 THEN 'C - Elevated'
                WHEN credit_reference_score > 500 THEN 'D - High'
                ELSE 'E - Very High' END AS risk_grade
    FROM analytics.fact_application
    WHERE is_mature = 1
)
SELECT risk_grade, COUNT(*) AS loans,
       ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 1) AS pct_of_book,
       ROUND(100.0 * AVG(default_within_12_months), 1)    AS default_rate_pct,
       ROUND(AVG(offered_apr_pct), 2)                     AS avg_apr_pct
FROM graded
GROUP BY risk_grade
ORDER BY risk_grade;

-- D4. Is pricing risk-based? Average APR by score band vs default rate
SELECT score_band,
       ROUND(AVG(offered_apr_pct), 2)                  AS avg_apr_pct,
       ROUND(100.0 * AVG(default_within_12_months), 1) AS default_rate_pct
FROM analytics.fact_application
WHERE is_mature = 1
GROUP BY score_band ORDER BY score_band;


/* ============================== E. EXPOSURE & LOSS ============================== */

-- E1. Exposure at default (outstanding principal in the month the loan defaulted)
WITH first_default AS (
    SELECT account_id, MIN(months_on_book) AS default_month
    FROM analytics.fact_account_month
    WHERE account_status = 'Default'
    GROUP BY account_id
)
SELECT f.loan_product,
       COUNT(*)                                              AS defaulted_loans,
       ROUND(SUM(m.outstanding_principal_gbp) / 1e6, 2)      AS exposure_at_default_gbp_m,
       ROUND(AVG(m.outstanding_principal_gbp), 0)            AS avg_ead_gbp,
       ROUND(100.0 * SUM(m.outstanding_principal_gbp) / SUM(a.original_principal_gbp), 1) AS ead_pct_of_original
FROM first_default fd
JOIN analytics.fact_account_month m ON m.account_id = fd.account_id AND m.months_on_book = fd.default_month
JOIN analytics.dim_account a        ON a.account_id = fd.account_id
JOIN analytics.fact_application f   ON f.application_id = a.application_id
GROUP BY f.loan_product
ORDER BY exposure_at_default_gbp_m DESC;

-- E2. Simple expected-loss view by score band: EL = PD x EAD x LGD (assume LGD 75% unsecured)
SELECT f.score_band,
       COUNT(*)                                                AS loans,
       ROUND(AVG(f.default_within_12_months), 4)               AS pd_observed,
       ROUND(SUM(f.approved_amount_gbp) / 1e6, 2)              AS exposure_gbp_m,
       ROUND(AVG(f.default_within_12_months) * SUM(f.approved_amount_gbp) * 0.75 / 1e6, 2) AS expected_loss_gbp_m
FROM analytics.fact_application f
WHERE f.is_mature = 1
GROUP BY f.score_band
ORDER BY f.score_band;

-- E3. Current book (latest snapshot per account on/before as-of date)
WITH latest AS (
    SELECT DISTINCT ON (account_id) *
    FROM analytics.fact_account_month
    ORDER BY account_id, snapshot_date DESC
)
SELECT account_status,
       COUNT(*)                                       AS accounts,
       ROUND(SUM(outstanding_principal_gbp) / 1e6, 2) AS outstanding_gbp_m,
       ROUND(SUM(arrears_balance_gbp) / 1e3, 1)       AS arrears_gbp_k
FROM latest
GROUP BY account_status
ORDER BY outstanding_gbp_m DESC;


/* =================== F. REPAYMENT BEHAVIOUR & DELINQUENCY =================== */

-- F1. Monthly portfolio trend (snapshot month): arrears, DPD 30+, payment ratio
SELECT snapshot_month,
       COUNT(*)                                                         AS active_accounts,
       ROUND(100.0 * AVG(CASE WHEN days_past_due >= 30 THEN 1 ELSE 0 END), 2) AS dpd30_plus_pct,
       ROUND(SUM(arrears_balance_gbp) / 1e3, 1)                         AS arrears_gbp_k,
       ROUND(100.0 * SUM(actual_payment_gbp) / NULLIF(SUM(scheduled_payment_gbp), 0), 1) AS payment_ratio_pct
FROM analytics.fact_account_month
GROUP BY snapshot_month
ORDER BY snapshot_month;

-- F2. Months-on-book curve: status mix by month (shows the month-6 default step)
SELECT months_on_book,
       ROUND(100.0 * AVG(CASE WHEN account_status = 'Current'             THEN 1 ELSE 0 END), 1) AS current_pct,
       ROUND(100.0 * AVG(CASE WHEN account_status = 'Delinquent'          THEN 1 ELSE 0 END), 1) AS delinquent_pct,
       ROUND(100.0 * AVG(CASE WHEN account_status = 'Severely Delinquent' THEN 1 ELSE 0 END), 1) AS severe_pct,
       ROUND(100.0 * AVG(CASE WHEN account_status = 'Default'             THEN 1 ELSE 0 END), 1) AS default_pct
FROM analytics.fact_account_month
GROUP BY months_on_book
ORDER BY months_on_book;

-- F3. Roll-rate (transition) matrix: status this month -> status next month
WITH t AS (
    SELECT account_status AS status_from,
           LEAD(account_status) OVER (PARTITION BY account_id ORDER BY months_on_book) AS status_to
    FROM analytics.fact_account_month
)
SELECT status_from, status_to, COUNT(*) AS transitions,
       ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (PARTITION BY status_from), 1) AS pct_of_from
FROM t
WHERE status_to IS NOT NULL
GROUP BY status_from, status_to
ORDER BY status_from, transitions DESC;

-- F4. Vintage analysis: cumulative default rate by origination quarter and months on book
WITH acc AS (
    SELECT a.account_id, a.vintage_quarter,
           MIN(m.months_on_book) FILTER (WHERE m.account_status = 'Default') AS default_mob
    FROM analytics.dim_account a
    JOIN analytics.fact_account_month m USING (account_id)
    WHERE a.is_mature = 1
    GROUP BY a.account_id, a.vintage_quarter
)
SELECT vintage_quarter,
       COUNT(*) AS loans,
       ROUND(100.0 * AVG(CASE WHEN default_mob <= 3  THEN 1 ELSE 0 END), 1) AS cum_default_mob3_pct,
       ROUND(100.0 * AVG(CASE WHEN default_mob <= 6  THEN 1 ELSE 0 END), 1) AS cum_default_mob6_pct,
       ROUND(100.0 * AVG(CASE WHEN default_mob <= 12 THEN 1 ELSE 0 END), 1) AS cum_default_mob12_pct
FROM acc
GROUP BY vintage_quarter
ORDER BY vintage_quarter;

-- F5. Early-warning: does a missed payment in months 1-3 predict default?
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


/* ========================= G. BUREAU & CREDIT HISTORY ========================= */

-- G1. Default rate by worst external DPD band in the last 6 months
SELECT bureau_worst_dpd_band_6m, COUNT(*) AS loans,
       ROUND(100.0 * AVG(default_within_12_months), 1) AS default_rate_pct
FROM analytics.fact_application WHERE is_mature = 1
GROUP BY bureau_worst_dpd_band_6m ORDER BY 1;

-- G2. Default rate by number of previous declines (point-in-time)
SELECT LEAST(prev_declined, 3) AS prev_declines_capped_3, COUNT(*) AS loans,
       ROUND(100.0 * AVG(default_within_12_months), 1) AS default_rate_pct
FROM analytics.fact_application WHERE is_mature = 1
GROUP BY 1 ORDER BY 1;

-- G3. Thin file vs thick file
SELECT CASE WHEN bureau_tradelines = 0 THEN '0 (no file)'
            WHEN bureau_tradelines <= 2 THEN '1-2 (thin)'
            ELSE '3+ (thick)' END AS bureau_file_depth,
       COUNT(*) AS loans,
       ROUND(100.0 * AVG(default_within_12_months), 1) AS default_rate_pct
FROM analytics.fact_application WHERE is_mature = 1
GROUP BY 1 ORDER BY 1;

-- G4. External tradeline quality by lender type
SELECT lender_type,
       COUNT(*)                                                     AS tradelines,
       ROUND(100.0 * AVG(CASE WHEN credit_status = 'Adverse' THEN 1 ELSE 0 END), 1) AS adverse_pct,
       ROUND(100.0 * SUM(current_balance_gbp) / SUM(credit_limit_gbp), 1)           AS utilisation_pct
FROM staging.external_bureau_accounts
GROUP BY lender_type
ORDER BY adverse_pct DESC;


/* ================================ H. CUSTOMER VIEW ================================ */

-- H1. Repeat borrowers: does a customer's earlier default predict the next one?
WITH ordered AS (
    SELECT customer_id, application_date, default_within_12_months,
           LAG(default_within_12_months) OVER (PARTITION BY customer_id ORDER BY application_date) AS prior_loan_default
    FROM analytics.fact_application
    WHERE is_mature = 1
)
SELECT COALESCE(prior_loan_default::TEXT, 'first loan') AS prior_loan_default,
       COUNT(*) AS loans,
       ROUND(100.0 * AVG(default_within_12_months), 1) AS default_rate_pct
FROM ordered
GROUP BY 1 ORDER BY 1;

-- H2. Top 20 highest-exposure customers currently in default (collections priority list)
WITH latest AS (
    SELECT DISTINCT ON (account_id) account_id, customer_id, outstanding_principal_gbp, arrears_balance_gbp, account_status
    FROM analytics.fact_account_month
    ORDER BY account_id, snapshot_date DESC
)
SELECT l.customer_id, d.uk_region, d.employment_status,
       COUNT(*)                                    AS defaulted_accounts,
       ROUND(SUM(l.outstanding_principal_gbp), 0)  AS outstanding_gbp,
       ROUND(SUM(l.arrears_balance_gbp), 0)        AS arrears_gbp,
       RANK() OVER (ORDER BY SUM(l.outstanding_principal_gbp) DESC) AS exposure_rank
FROM latest l
JOIN analytics.dim_customer d USING (customer_id)
WHERE l.account_status = 'Default'
GROUP BY l.customer_id, d.uk_region, d.employment_status
ORDER BY exposure_rank
LIMIT 20;
