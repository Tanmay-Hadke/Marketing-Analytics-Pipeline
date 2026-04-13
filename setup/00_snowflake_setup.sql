-- =============================================================================
-- 00_snowflake_setup.sql
-- Run this first in your Snowflake worksheet.
-- Creates the 3-layer database architecture: RAW → CORE → MART
-- =============================================================================

-- ── DATABASE & SCHEMAS ────────────────────────────────────────────────────────
CREATE DATABASE IF NOT EXISTS MARKETING_DB
    COMMENT = 'B2B marketing analytics — portfolio project';

CREATE SCHEMA IF NOT EXISTS MARKETING_DB.RAW
    COMMENT = 'Raw ingested data. No business logic.';

CREATE SCHEMA IF NOT EXISTS MARKETING_DB.CORE
    COMMENT = 'Cleaned, joined, typed. Single source of truth.';

CREATE SCHEMA IF NOT EXISTS MARKETING_DB.MART
    COMMENT = 'Aggregated, report-ready tables and views.';

USE DATABASE MARKETING_DB;

-- ── WAREHOUSE ─────────────────────────────────────────────────────────────────
CREATE WAREHOUSE IF NOT EXISTS COMPUTE_WH
    WAREHOUSE_SIZE = 'X-SMALL'
    AUTO_SUSPEND   = 60
    AUTO_RESUME    = TRUE
    COMMENT        = 'Free-tier warehouse — auto-suspends after 60s';

USE WAREHOUSE COMPUTE_WH;

-- ── RAW TABLES ────────────────────────────────────────────────────────────────
-- These mirror the CSV structure exactly. All types are permissive (VARCHAR/NUMBER).
-- Transformations happen in CORE, not here.

USE SCHEMA RAW;

CREATE OR REPLACE TABLE RAW.CAMPAIGNS (
    campaign_id       NUMBER,
    campaign_name     VARCHAR,
    channel           VARCHAR,
    target_industry   VARCHAR,
    target_size       VARCHAR,
    daily_budget_usd  NUMBER(12,2),
    start_date        DATE,
    end_date          DATE,
    is_active         BOOLEAN
);

CREATE OR REPLACE TABLE RAW.DAILY_METRICS (
    metric_id    NUMBER,
    campaign_id  NUMBER,
    metric_date  DATE,
    impressions  NUMBER,
    clicks       NUMBER,
    spend_usd    NUMBER(12,2),
    cpc_usd      NUMBER(8,2)
);

CREATE OR REPLACE TABLE RAW.LEADS (
    lead_id         NUMBER,
    campaign_id     NUMBER,
    company_name    VARCHAR,
    industry        VARCHAR,
    company_size    VARCHAR,
    created_at      DATE,
    mql_date        DATE,
    sql_date        DATE,
    won_date        DATE,
    deal_value_usd  NUMBER(14,2)
);

CREATE OR REPLACE TABLE RAW.TOUCHPOINTS (
    touchpoint_id  NUMBER,
    lead_id        NUMBER,
    campaign_id    NUMBER,
    touch_date     DATE,
    touch_position NUMBER,
    touch_type     VARCHAR
);

-- ── FILE FORMAT (for manual CSV upload via UI) ────────────────────────────────
CREATE OR REPLACE FILE FORMAT RAW.CSV_FORMAT
    TYPE             = 'CSV'
    FIELD_DELIMITER  = ','
    SKIP_HEADER      = 1
    NULL_IF          = ('NULL', 'null', '')
    EMPTY_FIELD_AS_NULL = TRUE;

-- ── INTERNAL STAGE (for manual upload) ───────────────────────────────────────
CREATE OR REPLACE STAGE RAW.UPLOAD_STAGE
    FILE_FORMAT = RAW.CSV_FORMAT;

-- To load CSVs manually via SnowSQL or the UI:
--   PUT file://path/to/campaigns.csv @RAW.UPLOAD_STAGE;
--   COPY INTO RAW.CAMPAIGNS FROM @RAW.UPLOAD_STAGE/campaigns.csv;
-- (generate_data.py handles this automatically if you run it with upload=y)
