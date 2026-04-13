"""
generate_data.py
Generates synthetic B2B marketing data and uploads it to Snowflake.
Run this ONCE to seed your Snowflake tables.

Requirements:
    pip install snowflake-connector-python pandas faker
"""

import pandas as pd
import numpy as np
from faker import Faker
from datetime import datetime, timedelta
import random
import os
import snowflake.connector

fake = Faker()
random.seed(42)
np.random.seed(42)

# ── CONFIG ─────────────────────────────────────────────────────────────────────
SNOWFLAKE_CONFIG = {
    "user":       os.getenv("SNOWFLAKE_USER", "your_user"),
    "password":   os.getenv("SNOWFLAKE_PASSWORD", "your_password"),
    "account":    os.getenv("SNOWFLAKE_ACCOUNT", "your_account_identifier"),  # e.g. abc12345.us-east-1
    "warehouse":  "COMPUTE_WH",
    "database":   "MARKETING_DB",
    "schema":     "RAW",
}

CHANNELS      = ["paid_search", "paid_social", "display", "email", "organic"]
INDUSTRIES    = ["Technology", "Finance", "Healthcare", "Manufacturing", "Retail"]
COMPANY_SIZES = ["SMB", "Mid-Market", "Enterprise"]
START_DATE    = datetime(2024, 1, 1)
END_DATE      = datetime(2024, 12, 31)
N_CAMPAIGNS   = 30
N_LEADS       = 2000


# ── GENERATORS ─────────────────────────────────────────────────────────────────

def generate_campaigns(n=N_CAMPAIGNS):
    rows = []
    for i in range(1, n + 1):
        channel    = random.choice(CHANNELS)
        start      = START_DATE + timedelta(days=random.randint(0, 180))
        end        = start + timedelta(days=random.randint(14, 90))
        daily_bud  = round(random.uniform(50, 2000), 2)
        rows.append({
            "campaign_id":     i,
            "campaign_name":   f"{channel.replace('_', ' ').title()} — {fake.bs().title()[:40]}",
            "channel":         channel,
            "target_industry": random.choice(INDUSTRIES),
            "target_size":     random.choice(COMPANY_SIZES),
            "daily_budget_usd": daily_bud,
            "start_date":      start.date(),
            "end_date":        end.date(),
            "is_active":       end.date() >= datetime(2024, 6, 1).date(),
        })
    return pd.DataFrame(rows)


def generate_daily_metrics(campaigns_df):
    rows = []
    for _, c in campaigns_df.iterrows():
        date_range = pd.date_range(c["start_date"], c["end_date"])
        for day in date_range:
            impressions = int(np.random.lognormal(mean=7, sigma=1))
            ctr         = random.uniform(0.01, 0.08)
            clicks      = max(1, int(impressions * ctr))
            cpc         = round(random.uniform(0.5, 8.0), 2)
            spend       = round(min(clicks * cpc, c["daily_budget_usd"]), 2)
            rows.append({
                "metric_id":     len(rows) + 1,
                "campaign_id":   c["campaign_id"],
                "metric_date":   day.date(),
                "impressions":   impressions,
                "clicks":        clicks,
                "spend_usd":     spend,
                "cpc_usd":       cpc,
            })
    return pd.DataFrame(rows)


def generate_leads(campaigns_df, n=N_LEADS):
    rows = []
    campaign_ids = campaigns_df["campaign_id"].tolist()
    for i in range(1, n + 1):
        campaign_id  = random.choice(campaign_ids)
        campaign     = campaigns_df[campaigns_df["campaign_id"] == campaign_id].iloc[0]
        created_at   = START_DATE + timedelta(
            days=random.randint(0, (END_DATE - START_DATE).days)
        )
        mql_days     = random.randint(1, 30) if random.random() > 0.3 else None
        sql_days     = (mql_days + random.randint(5, 30)) if mql_days and random.random() > 0.4 else None
        won_days     = (sql_days + random.randint(10, 60)) if sql_days and random.random() > 0.5 else None
        rows.append({
            "lead_id":          i,
            "campaign_id":      campaign_id,
            "company_name":     fake.company(),
            "industry":         campaign["target_industry"],
            "company_size":     campaign["target_size"],
            "created_at":       created_at.date(),
            "mql_date":         (created_at + timedelta(days=mql_days)).date() if mql_days else None,
            "sql_date":         (created_at + timedelta(days=sql_days)).date() if sql_days else None,
            "won_date":         (created_at + timedelta(days=won_days)).date() if won_days else None,
            "deal_value_usd":   round(random.uniform(5000, 150000), 2) if won_days else None,
        })
    return pd.DataFrame(rows)


def generate_touchpoints(leads_df, campaigns_df):
    """Each lead may have 1–5 campaign touchpoints before converting."""
    rows = []
    tp_id = 1
    campaign_ids = campaigns_df["campaign_id"].tolist()
    for _, lead in leads_df.iterrows():
        n_touches    = random.randint(1, 5)
        touch_dates  = sorted([
            lead["created_at"] - timedelta(days=random.randint(0, 60))
            for _ in range(n_touches)
        ])
        # First touch is always the source campaign
        touch_campaigns = [lead["campaign_id"]] + random.choices(campaign_ids, k=n_touches - 1)
        for j, (td, tc) in enumerate(zip(touch_dates, touch_campaigns)):
            rows.append({
                "touchpoint_id":  tp_id,
                "lead_id":        lead["lead_id"],
                "campaign_id":    tc,
                "touch_date":     td,
                "touch_position": j + 1,
                "touch_type":     random.choice(["impression", "click", "form_fill"]),
            })
            tp_id += 1
    return pd.DataFrame(rows)


# ── SNOWFLAKE LOADER ────────────────────────────────────────────────────────────

def upload_to_snowflake(df: pd.DataFrame, table_name: str, conn):
    print(f"  Uploading {len(df):,} rows → RAW.{table_name} ...", end=" ")
    from snowflake.connector.pandas_tools import write_pandas
    success, nchunks, nrows, _ = write_pandas(
        conn, df, table_name.upper(), auto_create_table=True, overwrite=True
    )
    print(f"{'OK' if success else 'FAILED'} ({nrows} rows, {nchunks} chunks)")


def run_setup_sql(conn):
    setup = """
        CREATE DATABASE IF NOT EXISTS MARKETING_DB;
        CREATE SCHEMA  IF NOT EXISTS MARKETING_DB.RAW;
        CREATE SCHEMA  IF NOT EXISTS MARKETING_DB.CORE;
        CREATE SCHEMA  IF NOT EXISTS MARKETING_DB.MART;
        USE DATABASE MARKETING_DB;
        USE SCHEMA RAW;
    """
    cur = conn.cursor()
    for stmt in [s.strip() for s in setup.split(";") if s.strip()]:
        cur.execute(stmt)
    cur.close()


# ── MAIN ────────────────────────────────────────────────────────────────────────

def main():
    print("Generating synthetic data...")
    campaigns   = generate_campaigns()
    metrics     = generate_daily_metrics(campaigns)
    leads       = generate_leads(campaigns)
    touchpoints = generate_touchpoints(leads, campaigns)

    print(f"  campaigns:   {len(campaigns):>6,} rows")
    print(f"  daily_metrics: {len(metrics):>6,} rows")
    print(f"  leads:       {len(leads):>6,} rows")
    print(f"  touchpoints: {len(touchpoints):>6,} rows")

    # Optionally save locally for inspection
    campaigns.to_csv("data/campaigns.csv", index=False)
    metrics.to_csv("data/daily_metrics.csv", index=False)
    leads.to_csv("data/leads.csv", index=False)
    touchpoints.to_csv("data/touchpoints.csv", index=False)
    print("\nCSVs saved to data/ — inspect them before uploading.")

    upload = input("\nUpload to Snowflake? (y/n): ").strip().lower()
    if upload != "y":
        print("Skipped upload. CSVs are ready for manual stage import.")
        return

    print("\nConnecting to Snowflake...")
    conn = snowflake.connector.connect(**SNOWFLAKE_CONFIG)
    run_setup_sql(conn)
    print("Schema setup done. Uploading tables...")
    upload_to_snowflake(campaigns,   "campaigns",    conn)
    upload_to_snowflake(metrics,     "daily_metrics", conn)
    upload_to_snowflake(leads,       "leads",        conn)
    upload_to_snowflake(touchpoints, "touchpoints",  conn)
    conn.close()
    print("\nDone. Run the SQL scripts next.")


if __name__ == "__main__":
    main()
