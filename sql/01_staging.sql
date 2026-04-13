-- =============================================================================
-- 01_staging.sql  —  LAYER 1: STAGING
-- Purpose : Minimal cleaning only. Cast types. Rename columns to snake_case.
--           No joins, no business logic, no aggregations.
--           Think of these as "typed copies" of the raw tables.
-- =============================================================================

USE DATABASE MARKETING_DB;
USE SCHEMA   CORE;
USE WAREHOUSE COMPUTE_WH;

-- ── STG_CAMPAIGNS ─────────────────────────────────────────────────────────────
CREATE OR REPLACE VIEW CORE.STG_CAMPAIGNS AS
SELECT
    campaign_id                             AS campaign_id,
    TRIM(campaign_name)                     AS campaign_name,
    LOWER(TRIM(channel))                    AS channel,
    INITCAP(TRIM(target_industry))          AS target_industry,
    INITCAP(TRIM(target_size))              AS target_size,
    COALESCE(daily_budget_usd, 0)           AS daily_budget_usd,
    start_date,
    end_date,
    COALESCE(is_active, FALSE)              AS is_active,
    -- Derived: campaign duration in days
    DATEDIFF('day', start_date, end_date)   AS campaign_duration_days,
    -- Derived: total possible budget over the campaign lifetime
    DATEDIFF('day', start_date, end_date)
        * COALESCE(daily_budget_usd, 0)     AS total_budget_usd
FROM RAW.CAMPAIGNS
WHERE campaign_id IS NOT NULL
  AND start_date  IS NOT NULL
  AND end_date    >= start_date;   -- drop malformed date rows


-- ── STG_DAILY_METRICS ─────────────────────────────────────────────────────────
CREATE OR REPLACE VIEW CORE.STG_DAILY_METRICS AS
SELECT
    metric_id,
    campaign_id,
    metric_date,
    GREATEST(impressions, 0)        AS impressions,   -- floor at 0
    GREATEST(clicks, 0)             AS clicks,
    GREATEST(spend_usd, 0)          AS spend_usd,
    GREATEST(cpc_usd, 0)            AS cpc_usd,
    -- Derived: click-through rate (guard against divide-by-zero)
    CASE
        WHEN impressions > 0 THEN ROUND(clicks / impressions::FLOAT, 6)
        ELSE 0
    END                             AS ctr
FROM RAW.DAILY_METRICS
WHERE metric_id IS NOT NULL
  AND campaign_id IS NOT NULL;


-- ── STG_LEADS ─────────────────────────────────────────────────────────────────
CREATE OR REPLACE VIEW CORE.STG_LEADS AS
SELECT
    lead_id,
    campaign_id,
    INITCAP(TRIM(company_name))     AS company_name,
    INITCAP(TRIM(industry))         AS industry,
    INITCAP(TRIM(company_size))     AS company_size,
    created_at,
    mql_date,
    sql_date,
    won_date,
    COALESCE(deal_value_usd, 0)     AS deal_value_usd,
    -- Derived: funnel stage
    CASE
        WHEN won_date IS NOT NULL THEN 'Won'
        WHEN sql_date IS NOT NULL THEN 'SQL'
        WHEN mql_date IS NOT NULL THEN 'MQL'
        ELSE 'Lead'
    END                             AS funnel_stage,
    -- Derived: lead-to-MQL days
    DATEDIFF('day', created_at, mql_date)   AS days_to_mql,
    -- Derived: MQL-to-SQL days
    DATEDIFF('day', mql_date, sql_date)     AS days_mql_to_sql,
    -- Derived: SQL-to-Won days
    DATEDIFF('day', sql_date, won_date)     AS days_sql_to_won,
    -- Derived: total sales cycle length
    DATEDIFF('day', created_at, won_date)   AS total_cycle_days
FROM RAW.LEADS
WHERE lead_id IS NOT NULL;


-- ── STG_TOUCHPOINTS ───────────────────────────────────────────────────────────
CREATE OR REPLACE VIEW CORE.STG_TOUCHPOINTS AS
SELECT
    touchpoint_id,
    lead_id,
    campaign_id,
    touch_date,
    touch_position,
    LOWER(TRIM(touch_type))         AS touch_type,
    -- Derived: is this the first touch for this lead?
    (touch_position = 1)            AS is_first_touch,
    -- Derived: is this the last touch for this lead?
    touch_position = MAX(touch_position) OVER (
        PARTITION BY lead_id
    )                               AS is_last_touch
FROM RAW.TOUCHPOINTS
WHERE touchpoint_id IS NOT NULL;


-- ── VALIDATION QUERY ─────────────────────────────────────────────────────────
-- Run this to sanity-check your staging layer before moving to CORE.
/*
SELECT 'stg_campaigns'    AS tbl, COUNT(*) AS rows FROM CORE.STG_CAMPAIGNS   UNION ALL
SELECT 'stg_daily_metrics',        COUNT(*)         FROM CORE.STG_DAILY_METRICS UNION ALL
SELECT 'stg_leads',                COUNT(*)         FROM CORE.STG_LEADS       UNION ALL
SELECT 'stg_touchpoints',          COUNT(*)         FROM CORE.STG_TOUCHPOINTS;
*/
