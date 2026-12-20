SELECT
    ClaimType,
    COUNT(*) AS claim_count,
    SUM(InscClaimAmtReimbursed) AS total_reimbursed_amt,
    ROUND(AVG(InscClaimAmtReimbursed), 2) AS avg_amt_per_claim
FROM united_healthcare_medicare.all_claims
GROUP BY ClaimType
ORDER BY ClaimType;


WITH patient_costs AS (
    SELECT
        b.BeneID,
        (
            (b.ChronicCond_Alzheimer = 1) +
            (b.ChronicCond_Heartfailure = 1) +
            (b.ChronicCond_KidneyDisease = 1) +
            (b.ChronicCond_Cancer = 1) +
            (b.ChronicCond_ObstrPulmonary = 1) +
            (b.ChronicCond_Depression = 1) +
            (b.ChronicCond_Diabetes = 1) +
            (b.ChronicCond_IschemicHeart = 1) +
            (b.ChronicCond_Osteoporasis = 1) +
            (b.ChronicCond_rheumatoidarthritis = 1) +
            (b.ChronicCond_stroke = 1)
        ) AS chronic_cond_count,
        COALESCE(SUM(c.InscClaimAmtReimbursed), 0) AS total_patient_cost
    FROM united_healthcare_medicare.beneficiary AS b
    LEFT JOIN united_healthcare_medicare.all_claims AS c
        ON b.BeneID = c.BeneID
    GROUP BY
        b.BeneID,
        b.ChronicCond_Alzheimer,
        b.ChronicCond_Heartfailure,
        b.ChronicCond_KidneyDisease,
        b.ChronicCond_Cancer,
        b.ChronicCond_ObstrPulmonary,
        b.ChronicCond_Depression,
        b.ChronicCond_Diabetes,
        b.ChronicCond_IschemicHeart,
        b.ChronicCond_Osteoporasis,
        b.ChronicCond_rheumatoidarthritis,
        b.ChronicCond_stroke
)
SELECT
    chronic_cond_count,
    COUNT(*) AS patient_count,
    ROUND(AVG(total_patient_cost), 2) AS avg_total_cost_per_patient
FROM patient_costs
GROUP BY chronic_cond_count
ORDER BY chronic_cond_count;


WITH inpatient_ordered AS (
    SELECT
        BeneID,
        ClaimID,
        AdmissionDt,
        LAG(DischargeDt) OVER (
            PARTITION BY BeneID
            ORDER BY AdmissionDt, ClaimID
        ) AS prev_discharge_dt
    FROM united_healthcare_medicare.inpatient
)
SELECT
    COUNT(*) AS total_admissions,
    SUM(
        CASE
            WHEN prev_discharge_dt IS NOT NULL
             AND DATEDIFF(AdmissionDt, prev_discharge_dt) BETWEEN 0 AND 30
            THEN 1
            ELSE 0
        END
    ) AS readmissions_30d,
    ROUND(
        SUM(
            CASE
                WHEN prev_discharge_dt IS NOT NULL
                 AND DATEDIFF(AdmissionDt, prev_discharge_dt) BETWEEN 0 AND 30
                THEN 1
                ELSE 0
            END
        ) * 100.0 / COUNT(*),
        2
    ) AS readmission_rate_pct
FROM inpatient_ordered;