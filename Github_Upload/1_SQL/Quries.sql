USE united_healthcare_medicare;

-- Q1: Patient demographics by state
-- For each state: patients, average age, % female, % renal disease, % with 4+ chronic conditions. Ranked by number of patients.
USE united_healthcare_medicare;

WITH patient AS (
    SELECT State, Gender, RenalDiseaseIndicator,
        TIMESTAMPDIFF(YEAR, DOB, COALESCE(DOD, '2009-12-01')) AS age,
        (ChronicCond_Alzheimer = 1) + (ChronicCond_Heartfailure = 1)
      + (ChronicCond_KidneyDisease = 1) + (ChronicCond_Cancer = 1)
      + (ChronicCond_ObstrPulmonary = 1) + (ChronicCond_Depression = 1)
      + (ChronicCond_Diabetes = 1) + (ChronicCond_IschemicHeart = 1)
      + (ChronicCond_Osteoporasis = 1) + (ChronicCond_rheumatoidarthritis = 1)
      + (ChronicCond_stroke = 1) AS chronic_count
    FROM beneficiary
)
SELECT
    RANK() OVER (ORDER BY COUNT(*) DESC) AS state_rank,
    State AS state_code,
    COUNT(*) AS total_patients,
    ROUND(AVG(age), 1) AS avg_age,
    ROUND(100 * AVG(Gender = 2), 2) AS female_pct,
    ROUND(100 * AVG(RenalDiseaseIndicator = 'Y'), 2) AS renal_pct,
    ROUND(100 * AVG(chronic_count >= 4), 2) AS chronic_4plus_pct
FROM patient
GROUP BY State
ORDER BY state_rank, state_code;


-- Q2a: Claims volume and cost - inpatient (IP) vs outpatient (OP)
-- Number of claims, total reimbursed, average per claim and share of total spend.
SELECT ClaimType,
       COUNT(*) AS total_claims,
       SUM(InscClaimAmtReimbursed) AS total_reimbursed,
       ROUND(AVG(InscClaimAmtReimbursed), 2) AS avg_per_claim,
       ROUND(100 * SUM(InscClaimAmtReimbursed) / SUM(SUM(InscClaimAmtReimbursed)) OVER (), 2) AS share_of_spend_pct
FROM all_claims
GROUP BY ClaimType;

-- Q2b: Monthly claim count and reimbursed amount for 2009, with month-over-month change (LAG)
WITH monthly AS (
    SELECT DATE_FORMAT(ClaimStartDt, '%Y-%m') AS claim_month,
           COUNT(*) AS claims,
           SUM(InscClaimAmtReimbursed) AS reimbursed
    FROM all_claims
    WHERE YEAR(ClaimStartDt) = 2009
    GROUP BY DATE_FORMAT(ClaimStartDt, '%Y-%m')
)
SELECT claim_month, claims, reimbursed,
       ROUND(100 * (claims - LAG(claims) OVER (ORDER BY claim_month))
                 / LAG(claims) OVER (ORDER BY claim_month), 2) AS claims_mom_pct,
       ROUND(100 * (reimbursed - LAG(reimbursed) OVER (ORDER BY claim_month))
                 / LAG(reimbursed) OVER (ORDER BY claim_month), 2) AS reimbursed_mom_pct
FROM monthly
ORDER BY claim_month;


-- Q3: Chronic condition burden
-- For each of the 11 conditions: patients with it, % of patients, average reimbursed per patient
-- with and without it, ranked by the cost gap.
WITH patient_cost AS (
    SELECT b.*, COALESCE(c.total_reimbursed, 0) AS total_reimbursed
    FROM beneficiary b
    LEFT JOIN (SELECT BeneID, SUM(InscClaimAmtReimbursed) AS total_reimbursed
               FROM all_claims GROUP BY BeneID) c ON b.BeneID = c.BeneID
),
cond AS (
    SELECT 'Alzheimer' AS chronic_condition, ChronicCond_Alzheimer AS flag, total_reimbursed FROM patient_cost
    UNION ALL SELECT 'Heart failure', ChronicCond_Heartfailure, total_reimbursed FROM patient_cost
    UNION ALL SELECT 'Kidney disease', ChronicCond_KidneyDisease, total_reimbursed FROM patient_cost
    UNION ALL SELECT 'Cancer', ChronicCond_Cancer, total_reimbursed FROM patient_cost
    UNION ALL SELECT 'COPD (obstructive pulmonary)', ChronicCond_ObstrPulmonary, total_reimbursed FROM patient_cost
    UNION ALL SELECT 'Depression', ChronicCond_Depression, total_reimbursed FROM patient_cost
    UNION ALL SELECT 'Diabetes', ChronicCond_Diabetes, total_reimbursed FROM patient_cost
    UNION ALL SELECT 'Ischemic heart disease', ChronicCond_IschemicHeart, total_reimbursed FROM patient_cost
    UNION ALL SELECT 'Osteoporosis', ChronicCond_Osteoporasis, total_reimbursed FROM patient_cost
    UNION ALL SELECT 'Rheumatoid arthritis', ChronicCond_rheumatoidarthritis, total_reimbursed FROM patient_cost
    UNION ALL SELECT 'Stroke', ChronicCond_stroke, total_reimbursed FROM patient_cost
),


summary AS (
    SELECT chronic_condition,
           SUM(flag = 1) AS patients_with,
           ROUND(100 * AVG(flag = 1), 2) AS pct_of_patients,
           ROUND(AVG(CASE WHEN flag = 1 THEN total_reimbursed END), 2) AS avg_cost_with,
           ROUND(AVG(CASE WHEN flag = 2 THEN total_reimbursed END), 2) AS avg_cost_without
    FROM cond
    GROUP BY chronic_condition
)
SELECT RANK() OVER (ORDER BY avg_cost_with - avg_cost_without DESC) AS gap_rank,
       chronic_condition, patients_with, pct_of_patients,
       avg_cost_with, avg_cost_without,
       ROUND(avg_cost_with - avg_cost_without, 2) AS cost_gap
FROM summary
ORDER BY gap_rank;


-- Q4a: Comorbidity and cost - patients grouped by chronic condition count
WITH patient_cost AS (
    SELECT b.BeneID,
           (b.ChronicCond_Alzheimer = 1) + (b.ChronicCond_Heartfailure = 1)
         + (b.ChronicCond_KidneyDisease = 1) + (b.ChronicCond_Cancer = 1)
         + (b.ChronicCond_ObstrPulmonary = 1) + (b.ChronicCond_Depression = 1)
         + (b.ChronicCond_Diabetes = 1) + (b.ChronicCond_IschemicHeart = 1)
         + (b.ChronicCond_Osteoporasis = 1) + (b.ChronicCond_rheumatoidarthritis = 1)
         + (b.ChronicCond_stroke = 1) AS chronic_count,
           COALESCE(c.claims, 0) AS claims,
           COALESCE(c.total_reimbursed, 0) AS total_reimbursed
    FROM beneficiary b
    LEFT JOIN (SELECT BeneID, COUNT(*) AS claims, SUM(InscClaimAmtReimbursed) AS total_reimbursed
               FROM all_claims GROUP BY BeneID) c ON b.BeneID = c.BeneID
)
SELECT CASE WHEN chronic_count = 0 THEN '0'
            WHEN chronic_count <= 2 THEN '1-2'
            WHEN chronic_count <= 4 THEN '3-4'
            WHEN chronic_count <= 6 THEN '5-6'
            ELSE '7+' END AS chronic_band,
       COUNT(*) AS patients,
       ROUND(AVG(claims), 2) AS avg_claims_per_patient,
       ROUND(AVG(total_reimbursed), 2) AS avg_reimbursed_per_patient
FROM patient_cost
GROUP BY CASE WHEN chronic_count = 0 THEN '0'
              WHEN chronic_count <= 2 THEN '1-2'
              WHEN chronic_count <= 4 THEN '3-4'
              WHEN chronic_count <= 6 THEN '5-6'
              ELSE '7+' END
ORDER BY MIN(chronic_count);


-- Q4b: Share of total spend from the top 10% of patients (NTILE)
WITH patient_total AS (
    SELECT BeneID, SUM(InscClaimAmtReimbursed) AS total_reimbursed
    FROM all_claims
    GROUP BY BeneID
),
tiles AS (
    SELECT total_reimbursed,
           NTILE(10) OVER (ORDER BY total_reimbursed DESC, BeneID) AS decile
    FROM patient_total
)
SELECT COUNT(*) AS top_10pct_patients,
       SUM(total_reimbursed) AS top_10pct_spend,
       ROUND(100 * SUM(total_reimbursed) / (SELECT SUM(total_reimbursed) FROM patient_total), 2) AS share_of_total_spend_pct
FROM tiles
WHERE decile = 1;


-- Q5a: Hospital stays - 10 most frequent DRGs: average LOS, average reimbursed, cost per inpatient day
SELECT DiagnosisGroupCode AS drg,
       COUNT(*) AS admissions,
       ROUND(AVG(DATEDIFF(DischargeDt, AdmissionDt)), 2) AS avg_los_days,
       ROUND(AVG(InscClaimAmtReimbursed), 2) AS avg_reimbursed,
       ROUND(SUM(InscClaimAmtReimbursed) / SUM(GREATEST(DATEDIFF(DischargeDt, AdmissionDt), 1)), 2) AS cost_per_inpatient_day
FROM inpatient
GROUP BY DiagnosisGroupCode
ORDER BY admissions DESC, drg
LIMIT 10;

-- Q5b: Average reimbursed amount by length-of-stay band
SELECT CASE WHEN DATEDIFF(DischargeDt, AdmissionDt) = 0 THEN '0 days'
            WHEN DATEDIFF(DischargeDt, AdmissionDt) <= 3 THEN '1-3 days'
            WHEN DATEDIFF(DischargeDt, AdmissionDt) <= 7 THEN '4-7 days'
            WHEN DATEDIFF(DischargeDt, AdmissionDt) <= 14 THEN '8-14 days'
            ELSE '15+ days' END AS los_band,
       COUNT(*) AS admissions,
       ROUND(AVG(InscClaimAmtReimbursed), 2) AS avg_reimbursed
FROM inpatient
GROUP BY CASE WHEN DATEDIFF(DischargeDt, AdmissionDt) = 0 THEN '0 days'
              WHEN DATEDIFF(DischargeDt, AdmissionDt) <= 3 THEN '1-3 days'
              WHEN DATEDIFF(DischargeDt, AdmissionDt) <= 7 THEN '4-7 days'
              WHEN DATEDIFF(DischargeDt, AdmissionDt) <= 14 THEN '8-14 days'
              ELSE '15+ days' END
ORDER BY MIN(DATEDIFF(DischargeDt, AdmissionDt));




-- Q6a: 30-day readmissions - overall readmission rate
-- A readmission = an admission that starts 0-30 days after the same patient's previous discharge (LAG).
WITH admissions AS (
    SELECT BeneID, ClaimID, Provider, AdmissionDt,
           LAG(DischargeDt) OVER (PARTITION BY BeneID ORDER BY AdmissionDt, ClaimID) AS prev_discharge
    FROM inpatient
),
flagged AS (
    SELECT Provider,
           CASE WHEN DATEDIFF(AdmissionDt, prev_discharge) BETWEEN 0 AND 30 THEN 1 ELSE 0 END AS is_readmission
    FROM admissions
)
SELECT COUNT(*) AS total_admissions,
       SUM(is_readmission) AS readmissions_30d,
       ROUND(100 * SUM(is_readmission) / COUNT(*), 2) AS readmission_rate_pct
FROM flagged;



-- Q6b: Providers with at least 20 admissions, ranked by readmission rate
WITH admissions AS (
    SELECT BeneID, ClaimID, Provider, AdmissionDt,
           LAG(DischargeDt) OVER (PARTITION BY BeneID ORDER BY AdmissionDt, ClaimID) AS prev_discharge
    FROM inpatient
),
flagged AS (
    SELECT Provider,
           CASE WHEN DATEDIFF(AdmissionDt, prev_discharge) BETWEEN 0 AND 30 THEN 1 ELSE 0 END AS is_readmission
    FROM admissions
)
SELECT RANK() OVER (ORDER BY SUM(is_readmission) / COUNT(*) DESC) AS rate_rank,
       Provider,
       COUNT(*) AS admissions,
       SUM(is_readmission) AS readmissions_30d,
       ROUND(100 * SUM(is_readmission) / COUNT(*), 2) AS readmission_rate_pct
FROM flagged
GROUP BY Provider
HAVING COUNT(*) >= 20
ORDER BY rate_rank, Provider;





-- Q7a: Provider concentration - how many providers make 80% of total spend (running SUM window)
WITH provider_spend AS (
    SELECT Provider, SUM(InscClaimAmtReimbursed) AS total_reimbursed
    FROM all_claims
    GROUP BY Provider
),
running AS (
    SELECT Provider, total_reimbursed,
           SUM(total_reimbursed) OVER (ORDER BY total_reimbursed DESC, Provider) AS running_total,
           SUM(total_reimbursed) OVER () AS grand_total
    FROM provider_spend
)
SELECT COUNT(*) AS total_providers,
       SUM(running_total - total_reimbursed < 0.8 * grand_total) AS providers_making_80pct,
       ROUND(100 * SUM(running_total - total_reimbursed < 0.8 * grand_total) / COUNT(*), 2) AS pct_of_providers
FROM running;

-- Q7b: Top 10 providers by spend - claims, unique patients, unique attending physicians, average claim
SELECT RANK() OVER (ORDER BY SUM(InscClaimAmtReimbursed) DESC) AS spend_rank,
       Provider,
       SUM(InscClaimAmtReimbursed) AS total_reimbursed,
       COUNT(*) AS claims,
       COUNT(DISTINCT BeneID) AS unique_patients,
       COUNT(DISTINCT AttendingPhysician) AS unique_attending_physicians,
       ROUND(AVG(InscClaimAmtReimbursed), 2) AS avg_claim
FROM all_claims
GROUP BY Provider
ORDER BY total_reimbursed DESC
LIMIT 10;



-- Q8a: Physician network - how many attending physicians bill through more than one provider
WITH physician AS (
    SELECT AttendingPhysician,
           COUNT(DISTINCT Provider) AS providers,
           COUNT(*) AS claims,
           SUM(InscClaimAmtReimbursed) AS total_reimbursed
    FROM all_claims
    WHERE AttendingPhysician IS NOT NULL
    GROUP BY AttendingPhysician
)
SELECT COUNT(*) AS attending_physicians,
       SUM(providers > 1) AS physicians_with_2plus_providers,
       ROUND(100 * AVG(providers > 1), 2) AS pct_with_2plus_providers,
       MAX(providers) AS max_providers_for_one_physician
FROM physician;

-- Q8b: Top 20 attending physicians billing through more than one provider
SELECT AttendingPhysician,
       COUNT(DISTINCT Provider) AS providers,
       COUNT(*) AS claims,
       SUM(InscClaimAmtReimbursed) AS total_reimbursed
FROM all_claims
WHERE AttendingPhysician IS NOT NULL
GROUP BY AttendingPhysician
HAVING COUNT(DISTINCT Provider) > 1
ORDER BY providers DESC, total_reimbursed DESC
LIMIT 20;

-- Q8c: Claims where the attending and operating physician are the same person, by claim type
SELECT ClaimType,
       COUNT(*) AS total_claims,
       SUM(AttendingPhysician = OperatingPhysician) AS same_physician_claims,
       ROUND(100 * AVG(AttendingPhysician = OperatingPhysician), 2) AS same_physician_pct
FROM all_claims
GROUP BY ClaimType;


-- Q9a: Billing anomalies - flagged claims by flag type (F1, F2, F3)
-- F1 = outpatient claim starts during the same patient's hospital stay
-- F2 = inpatient admission starts before the same patient's previous discharge (overlapping stays)
-- F3 = claim with a zero reimbursed amount
WITH f1 AS (
    SELECT DISTINCT o.ClaimID, o.Provider, o.InscClaimAmtReimbursed AS amount
    FROM outpatient o
    JOIN inpatient i ON o.BeneID = i.BeneID
    WHERE o.ClaimStartDt > i.AdmissionDt AND o.ClaimStartDt < i.DischargeDt
),
f2 AS (
    SELECT ClaimID, Provider, InscClaimAmtReimbursed AS amount
    FROM (SELECT ClaimID, Provider, InscClaimAmtReimbursed, AdmissionDt,
                 LAG(DischargeDt) OVER (PARTITION BY BeneID ORDER BY AdmissionDt, ClaimID) AS prev_discharge
          FROM inpatient) x
    WHERE AdmissionDt < prev_discharge
),
f3 AS (
    SELECT ClaimID, Provider, InscClaimAmtReimbursed AS amount
    FROM all_claims
    WHERE InscClaimAmtReimbursed = 0
)
SELECT 'F1: OP claim during hospital stay' AS flag, COUNT(*) AS flagged_claims, COALESCE(SUM(amount), 0) AS amount_involved FROM f1
UNION ALL
SELECT 'F2: Overlapping hospital stays', COUNT(*), COALESCE(SUM(amount), 0) FROM f2
UNION ALL
SELECT 'F3: Zero-amount claim', COUNT(*), COALESCE(SUM(amount), 0) FROM f3;

-- Q9b: Flagged claims totalled by provider (top 20 by amount involved)
WITH f1 AS (
    SELECT DISTINCT o.ClaimID, o.Provider, o.InscClaimAmtReimbursed AS amount
    FROM outpatient o
    JOIN inpatient i ON o.BeneID = i.BeneID
    WHERE o.ClaimStartDt > i.AdmissionDt AND o.ClaimStartDt < i.DischargeDt
),
f2 AS (
    SELECT ClaimID, Provider, InscClaimAmtReimbursed AS amount
    FROM (SELECT ClaimID, Provider, InscClaimAmtReimbursed, AdmissionDt,
                 LAG(DischargeDt) OVER (PARTITION BY BeneID ORDER BY AdmissionDt, ClaimID) AS prev_discharge
          FROM inpatient) x
    WHERE AdmissionDt < prev_discharge
),
f3 AS (
    SELECT ClaimID, Provider, InscClaimAmtReimbursed AS amount
    FROM all_claims
    WHERE InscClaimAmtReimbursed = 0
),
flagged AS (
    SELECT ClaimID, Provider, amount, 1 AS is_f1, 0 AS is_f2, 0 AS is_f3 FROM f1
    UNION ALL SELECT ClaimID, Provider, amount, 0, 1, 0 FROM f2
    UNION ALL SELECT ClaimID, Provider, amount, 0, 0, 1 FROM f3
),
claim_level AS (
    SELECT ClaimID, Provider, amount, MAX(is_f1) AS is_f1, MAX(is_f2) AS is_f2, MAX(is_f3) AS is_f3
    FROM flagged
    GROUP BY ClaimID, Provider, amount
)
SELECT Provider,
       COUNT(*) AS flagged_claims,
       SUM(amount) AS amount_involved,
       SUM(is_f1) AS f1_claims,
       SUM(is_f2) AS f2_claims,
       SUM(is_f3) AS f3_claims
FROM claim_level
GROUP BY Provider
ORDER BY amount_involved DESC, flagged_claims DESC
LIMIT 20;



-- Q10: Provider audit watchlist - flags F1 to F6, one CTE per flag, risk score = number of flags
-- F4 = provider's average IP claim is more than 2x the median of provider averages
-- F5 = at least 20 admissions and readmission rate more than 2x the overall rate
-- F6 = provider uses an attending physician who also bills through 2 or more OTHER providers
-- A provider "has" F1, F2 or F3 if it has at least one such flagged claim.
WITH f1 AS (
    SELECT o.Provider, COUNT(DISTINCT o.ClaimID) AS flagged_claims
    FROM outpatient o
    JOIN inpatient i ON o.BeneID = i.BeneID
    WHERE o.ClaimStartDt > i.AdmissionDt AND o.ClaimStartDt < i.DischargeDt
    GROUP BY o.Provider
),
f2 AS (
    SELECT Provider, COUNT(*) AS flagged_claims
    FROM (SELECT Provider, AdmissionDt,
                 LAG(DischargeDt) OVER (PARTITION BY BeneID ORDER BY AdmissionDt, ClaimID) AS prev_discharge
          FROM inpatient) x
    WHERE AdmissionDt < prev_discharge
    GROUP BY Provider
),
f3 AS (
    SELECT Provider, COUNT(*) AS flagged_claims
    FROM all_claims
    WHERE InscClaimAmtReimbursed = 0
    GROUP BY Provider
),
ip_avg AS (
    SELECT Provider, AVG(InscClaimAmtReimbursed) AS avg_ip_claim
    FROM inpatient
    GROUP BY Provider
),
ip_ranked AS (
    SELECT Provider, avg_ip_claim,
           ROW_NUMBER() OVER (ORDER BY avg_ip_claim) AS rn,
           COUNT(*) OVER () AS cnt
    FROM ip_avg
),
median_ip AS (
    SELECT AVG(avg_ip_claim) AS median_avg_ip_claim
    FROM ip_ranked
    WHERE rn IN (FLOOR((cnt + 1) / 2), CEIL((cnt + 1) / 2))
),
f4 AS (
    SELECT a.Provider
    FROM ip_avg a CROSS JOIN median_ip m
    WHERE a.avg_ip_claim > 2 * m.median_avg_ip_claim
),
admissions AS (
    SELECT Provider,
           CASE WHEN DATEDIFF(AdmissionDt, prev_discharge) BETWEEN 0 AND 30 THEN 1 ELSE 0 END AS is_readmission
    FROM (SELECT Provider, AdmissionDt,
                 LAG(DischargeDt) OVER (PARTITION BY BeneID ORDER BY AdmissionDt, ClaimID) AS prev_discharge
          FROM inpatient) x
),
f5 AS (
    SELECT Provider
    FROM admissions
    GROUP BY Provider
    HAVING COUNT(*) >= 20
       AND SUM(is_readmission) / COUNT(*) > 2 * (SELECT SUM(is_readmission) / COUNT(*) FROM admissions)
),
shared_physicians AS (
    SELECT AttendingPhysician
    FROM all_claims
    WHERE AttendingPhysician IS NOT NULL
    GROUP BY AttendingPhysician
    HAVING COUNT(DISTINCT Provider) >= 3
),
f6 AS (
    SELECT DISTINCT a.Provider
    FROM all_claims a
    JOIN shared_physicians s ON a.AttendingPhysician = s.AttendingPhysician
),
spend AS (
    SELECT Provider, COUNT(*) AS claims, SUM(InscClaimAmtReimbursed) AS total_reimbursed
    FROM all_claims
    GROUP BY Provider
),
watchlist AS (
    SELECT s.Provider, s.claims, s.total_reimbursed,
           (f1.Provider IS NOT NULL) AS F1,
           (f2.Provider IS NOT NULL) AS F2,
           (f3.Provider IS NOT NULL) AS F3,
           (f4.Provider IS NOT NULL) AS F4,
           (f5.Provider IS NOT NULL) AS F5,
           (f6.Provider IS NOT NULL) AS F6
    FROM spend s
    LEFT JOIN f1 ON s.Provider = f1.Provider
    LEFT JOIN f2 ON s.Provider = f2.Provider
    LEFT JOIN f3 ON s.Provider = f3.Provider
    LEFT JOIN f4 ON s.Provider = f4.Provider
    LEFT JOIN f5 ON s.Provider = f5.Provider
    LEFT JOIN f6 ON s.Provider = f6.Provider
)
SELECT Provider, total_reimbursed, claims, F1, F2, F3, F4, F5, F6,
       (F1 + F2 + F3 + F4 + F5 + F6) AS risk_score
FROM watchlist
ORDER BY risk_score DESC, total_reimbursed DESC
LIMIT 20;





















