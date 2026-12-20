"""
audit_watchlist.py
Weekly provider audit watchlist for the UnitedHealthcare Medicare claims project.

What it does
  1. Reads a cleaned claims file (default: claims_clean.csv next to this script).
  2. Rebuilds the provider summary and recalculates flags F1 to F6 from the claim rows.
  3. Writes audit_watchlist.csv   (providers sorted by risk score, then spend).
  4. Writes audit_summary.txt     (totals by flag and by state + a ready-to-paste LLM prompt for the top 10).
  5. Saves flags_by_type.png      (providers per flag).

Run again on a new claims file, no code changes needed:
    python audit_watchlist.py
    python audit_watchlist.py --claims "C:/path/new_claims.csv" --out "C:/path/output_folder"

Only provider-level and aggregated numbers are written. No BeneID, no dates of birth, no patient rows.
Uses only pandas, numpy, matplotlib and built-in Python modules.
"""
import argparse
from datetime import date
from pathlib import Path

import numpy as np
import pandas as pd
import matplotlib
matplotlib.use("Agg")                       # draw without opening a window
import matplotlib.pyplot as plt

HERE = Path(__file__).resolve().parent
NEEDED = ["ClaimID", "BeneID", "ClaimType", "ClaimStartDt", "AdmissionDt", "DischargeDt",
          "Provider", "InscClaimAmtReimbursed", "AttendingPhysician"]
FLAGS = ["F1", "F2", "F3", "F4", "F5", "F6"]
FLAG_TEXT = {
    "F1": "Outpatient claim billed during the same patient's inpatient stay",
    "F2": "Overlapping inpatient stays for the same patient",
    "F3": "Claim with a zero reimbursed amount",
    "F4": "Provider's average inpatient claim is more than 2x the median of all provider averages",
    "F5": "At least 20 admissions and a 30-day readmission rate above 2x the overall rate",
    "F6": "Attending physician bills through 3 or more providers",
}


def load_claims(path):
    header = pd.read_csv(path, nrows=0).columns
    missing = [c for c in NEEDED if c not in header]
    if missing:
        raise SystemExit(f"Claims file is missing required columns: {missing}")
    state_col = "StateName" if "StateName" in header else ("State" if "State" in header else None)
    cols = NEEDED + ([state_col] if state_col else [])
    df = pd.read_csv(path, usecols=cols, low_memory=False)
    for c in ["ClaimStartDt", "AdmissionDt", "DischargeDt"]:
        df[c] = pd.to_datetime(df[c], errors="coerce")
    df["State"] = df[state_col].astype(str) if state_col else "Unknown"
    return df


def add_claim_flags(df):
    """30-day readmission, F1, F2, F3 at claim level."""
    ip = df[df["ClaimType"] == "IP"]
    stays = ip[["ClaimID", "BeneID", "AdmissionDt", "DischargeDt"]].sort_values(["BeneID", "AdmissionDt", "ClaimID"])
    stays["Gap"] = (stays["AdmissionDt"] - stays.groupby("BeneID")["DischargeDt"].shift()).dt.days
    stays["Readmit30"] = stays["Gap"].between(0, 30)
    stays["F2_flag"] = stays["Gap"] < 0
    df = df.merge(stays[["ClaimID", "Readmit30", "F2_flag"]], on="ClaimID", how="left")
    df["Readmit30"] = df["Readmit30"].fillna(False).astype(bool)
    df["F2_flag"] = df["F2_flag"].fillna(False).astype(bool)

    op = df[df["ClaimType"] == "OP"][["ClaimID", "BeneID", "ClaimStartDt"]]
    m = op.merge(stays[["BeneID", "AdmissionDt", "DischargeDt"]], on="BeneID")
    inside = m[(m["ClaimStartDt"] > m["AdmissionDt"]) & (m["ClaimStartDt"] < m["DischargeDt"])]
    df["F1_flag"] = df["ClaimID"].isin(inside["ClaimID"])
    df["F3_flag"] = df["InscClaimAmtReimbursed"] == 0
    df["AnyFlag"] = df[["F1_flag", "F2_flag", "F3_flag"]].any(axis=1)
    return df


def build_provider_table(df):
    g = df.groupby("Provider")
    ps = pd.DataFrame({
        "TotalClaims": g.size(),
        "Patients": g["BeneID"].nunique(),
        "Physicians": g["AttendingPhysician"].nunique(),
        "TotalReimbursed": g["InscClaimAmtReimbursed"].sum(),
        "AvgClaimAmt": g["InscClaimAmtReimbursed"].mean().round(2),
        "IPAdmissions": g["ClaimType"].apply(lambda s: int((s == "IP").sum())),
        "Readmissions": g["Readmit30"].sum().astype(int),
        "F1_Claims": g["F1_flag"].sum().astype(int),
        "F2_Claims": g["F2_flag"].sum().astype(int),
        "F3_Claims": g["F3_flag"].sum().astype(int),
    })
    ip_avg = df[df["ClaimType"] == "IP"].groupby("Provider")["InscClaimAmtReimbursed"].mean()
    ps["AvgIPClaim"] = ip_avg.round(2)
    ps["ReadmitRatePct"] = (ps["Readmissions"] / ps["IPAdmissions"].where(ps["IPAdmissions"] > 0) * 100).round(2)
    flagged_amt = df[df["AnyFlag"]].groupby("Provider")["InscClaimAmtReimbursed"].sum()
    ps["FlaggedAmount"] = flagged_amt.reindex(ps.index).fillna(0)

    n_ip = int((df["ClaimType"] == "IP").sum())
    overall_readmit = df["Readmit30"].sum() / n_ip if n_ip else 0.0
    median_ip_avg = float(ip_avg.median()) if len(ip_avg) else 0.0

    ps["F1"] = (ps["F1_Claims"] > 0).astype(int)
    ps["F2"] = (ps["F2_Claims"] > 0).astype(int)
    ps["F3"] = (ps["F3_Claims"] > 0).astype(int)
    ps["F4"] = (ps["AvgIPClaim"] > 2 * median_ip_avg).astype(int)
    ps["F5"] = ((ps["IPAdmissions"] >= 20) &
                (ps["Readmissions"] / ps["IPAdmissions"].where(ps["IPAdmissions"] > 0) > 2 * overall_readmit)).astype(int)
    phys_n = df.dropna(subset=["AttendingPhysician"]).groupby("AttendingPhysician")["Provider"].nunique()
    busy = phys_n[phys_n >= 3].index
    ps["F6"] = ps.index.isin(df[df["AttendingPhysician"].isin(busy)]["Provider"].unique()).astype(int)

    ps["RiskScore"] = ps[FLAGS].sum(axis=1)
    ps["FlagsFound"] = ps[FLAGS].apply(lambda r: " ".join(f for f in FLAGS if r[f] == 1) or "None", axis=1)
    ps = ps.sort_values(["RiskScore", "TotalReimbursed"], ascending=[False, False]).reset_index()
    bench = {"median_ip_avg": median_ip_avg, "f4_threshold": 2 * median_ip_avg,
             "overall_readmit_pct": overall_readmit * 100, "f5_threshold_pct": 2 * overall_readmit * 100}
    return ps, bench


def make_prompt(top, bench):
    rows = []
    for _, r in top.iterrows():
        ip_avg = "n/a" if pd.isna(r["AvgIPClaim"]) else f"${r['AvgIPClaim']:,.0f}"
        rr = "n/a" if pd.isna(r["ReadmitRatePct"]) else f"{r['ReadmitRatePct']:.1f}%"
        rows.append(f"- {r['Provider']}: risk score {r['RiskScore']} ({r['FlagsFound']}); total ${r['TotalReimbursed']:,.0f}; "
                    f"{r['TotalClaims']:,} claims; {r['Patients']:,} patients; {r['Physicians']:,} attending physicians; "
                    f"{r['IPAdmissions']:,} admissions; readmission rate {rr}; average inpatient claim {ip_avg}; "
                    f"F1 claims {r['F1_Claims']}, F2 claims {r['F2_Claims']}, F3 claims {r['F3_Claims']}; "
                    f"amount on flagged claims ${r['FlaggedAmount']:,.0f}")
    rules = "\n".join(f"- {k}: {v}" for k, v in FLAG_TEXT.items())
    return f"""You are a Medicare claims auditor writing short briefs for an audit team.

Flag rules:
{rules}
Risk score = number of flags a provider has (F1 to F3 count if the provider has at least one such claim).

Portfolio benchmarks:
- Median of provider average inpatient claims: ${bench['median_ip_avg']:,.0f} (F4 triggers above ${bench['f4_threshold']:,.0f})
- Overall 30-day readmission rate: {bench['overall_readmit_pct']:.2f}% (F5 triggers above {bench['f5_threshold_pct']:.2f}%)

Providers to review (provider-level summary only, no patient data):
{chr(10).join(rows)}

For EACH provider write a brief in exactly this format:
Provider:
Priority: Low, Medium or High (one word, then one line why)
Flags found: each flag with its number from the data above
Possible innocent explanations: 2 to 3 points
Records an auditor should request: 2 to 4 items

Rules: use only the numbers given above. Do not invent numbers. If something is not in the data, write "not sure".
A flag is a reason to review, not proof of wrongdoing. Never call a provider fraudulent."""


def write_summary(path, df, ps, bench, top_n_prompt):
    flagged = df[df["AnyFlag"]]
    lines = []
    add = lines.append
    add("AUDIT SUMMARY")
    add(f"Created on: {date.today().isoformat()}")
    add("=" * 70)
    add(f"Claims read: {len(df):,} | Providers: {ps.shape[0]:,} | Total reimbursed: ${df['InscClaimAmtReimbursed'].sum():,.0f}")
    add(f"Flagged claims (F1, F2 or F3): {len(flagged):,} | Amount on flagged claims: ${flagged['InscClaimAmtReimbursed'].sum():,.0f}")
    add("")
    add("TOTALS BY FLAG")
    add(f"{'Flag':<5}{'Providers':>10}{'Claims':>10}{'Amount ($)':>14}  Meaning")
    claim_cols = {"F1": "F1_flag", "F2": "F2_flag", "F3": "F3_flag"}
    for f in FLAGS:
        n_prov = int(ps[f].sum())
        if f in claim_cols:
            sub = df[df[claim_cols[f]]]
            n_claims, amt = f"{len(sub):,}", f"{sub['InscClaimAmtReimbursed'].sum():,.0f}"
        else:
            n_claims, amt = "-", "-"
        add(f"{f:<5}{n_prov:>10,}{n_claims:>10}{amt:>14}  {FLAG_TEXT[f]}")
    add("")
    add("PROVIDERS BY RISK SCORE")
    for score, n in ps["RiskScore"].value_counts().sort_index(ascending=False).items():
        add(f"  Score {score}: {n:,} providers")
    add("")
    add("FLAGGED CLAIMS BY STATE (top 15 by amount)")
    by_state = (flagged.groupby("State").agg(FlaggedClaims=("ClaimID", "count"), Amount=("InscClaimAmtReimbursed", "sum"))
                .sort_values("Amount", ascending=False).head(15))
    add(f"{'State':<28}{'Flagged claims':>15}{'Amount ($)':>14}")
    for s, r in by_state.iterrows():
        add(f"{s:<28}{int(r['FlaggedClaims']):>15,}{r['Amount']:>14,.0f}")
    add("")
    add("=" * 70)
    add(f"READY-TO-PASTE LLM PROMPT (top {top_n_prompt} providers)")
    add("=" * 70)
    add(make_prompt(ps.head(top_n_prompt), bench))
    add("")
    add("Check every number the AI returns against audit_watchlist.csv before using it.")
    Path(path).write_text("\n".join(lines), encoding="utf-8")


def save_chart(path, ps):
    counts = [int(ps[f].sum()) for f in FLAGS]
    fig, ax = plt.subplots(figsize=(8, 4.5))
    bars = ax.bar(FLAGS, counts, color="#2E75B6")
    for b, c in zip(bars, counts):
        ax.annotate(f"{c:,}", (b.get_x() + b.get_width() / 2, b.get_height()), ha="center", va="bottom")
    ax.set_title("Providers Triggering Each Audit Flag")
    ax.set_xlabel("Flag (F1 to F6)")
    ax.set_ylabel("Number of providers")
    fig.tight_layout()
    fig.savefig(path, dpi=150)
    plt.close(fig)


def main():
    ap = argparse.ArgumentParser(description="Build the weekly provider audit watchlist.")
    ap.add_argument("--claims", default=str(HERE / "claims_clean.csv"), help="path to the cleaned claims CSV")
    ap.add_argument("--out", default=str(HERE), help="folder for the output files")
    ap.add_argument("--top", type=int, default=10, help="providers in the LLM prompt (default 10)")
    a = ap.parse_args()

    claims_path, out = Path(a.claims), Path(a.out)
    if not claims_path.exists():
        raise SystemExit(f"Claims file not found: {claims_path}")
    out.mkdir(parents=True, exist_ok=True)

    df = add_claim_flags(load_claims(claims_path))
    ps, bench = build_provider_table(df)

    ps.to_csv(out / "audit_watchlist.csv", index=False)
    write_summary(out / "audit_summary.txt", df, ps, bench, a.top)
    save_chart(out / "flags_by_type.png", ps)

    print(f"Claims read       : {len(df):,}")
    print(f"Providers         : {len(ps):,}")
    print("Providers per flag:", {f: int(ps[f].sum()) for f in FLAGS})
    print("Risk score counts :", {int(k): int(v) for k, v in ps["RiskScore"].value_counts().sort_index(ascending=False).items()})
    print(f"Top provider      : {ps.iloc[0]['Provider']} (score {ps.iloc[0]['RiskScore']}, {ps.iloc[0]['FlagsFound']})")
    print(f"Files written to  : {out}")


if __name__ == "__main__":
    main()
