-- =============================================================================
-- 02_core.sql  —  LAYER 2: CORE
-- Purpose : Join staging views, apply business rules, produce enriched
--           fact and dimension tables. This is the single source of truth.
--           Downstream marts read only from CORE, never from RAW.
-- =============================================================================

USE DATABASE MARKETING_DB;
USE SCHEMA   CORE;
USE WAREHOUSE COMPUTE_WH;


-- ── DIM_CAMPAIGNS  (dimension) ────────────────────────────────────────────────
-- One row per campaign. All descriptive attributes live here.
CREATE OR REPLACE TABLE CORE.DIM_CAMPAIGNS AS
SELECT
    c.campaign_id,
    c.campaign_name,
    c.channel,
    c.target_industry,
    c.target_size,
    c.daily_budget_usd,
    c.total_budget_usd,
    c.start_date,
    c.end_date,
    c.campaign_duration_days,
    c.is_active,
    -- Channel grouping for roll-up reporting
    CASE c.channel
        WHEN 'paid_search'  THEN 'Paid'
        WHEN 'paid_social'  THEN 'Paid'
        WHEN 'display'      THEN 'Paid'
        WHEN 'email'        THEN 'Owned'
        WHEN 'organic'      THEN 'Earned'
        ELSE 'Other'
    END AS channel_type,
    CURRENT_TIMESTAMP() AS dbt_updated_at
FROM CORE.STG_CAMPAIGNS c;


-- ── FACT_DAILY_PERFORMANCE  (fact) ───────────────────────────────────────────
-- Grain: one row per campaign per day. Includes spend, clicks, impressions.
CREATE OR REPLACE TABLE CORE.FACT_DAILY_PERFORMANCE AS
SELECT
    m.metric_id,
    m.campaign_id,
    c.campaign_name,
    c.channel,
    c.channel_type,
    c.target_industry,
    c.target_size,
    m.metric_date,
    DATE_TRUNC('week',  m.metric_date)  AS metric_week,
    DATE_TRUNC('month', m.metric_date)  AS metric_month,
    m.impressions,
    m.clicks,
    m.spend_usd,
    m.cpc_usd,
    m.ctr,
    c.daily_budget_usd,
    -- Budget utilisation
    CASE
        WHEN c.daily_budget_usd > 0
        THEN ROUND(m.spend_usd / c.daily_budget_usd, 4)
        ELSE NULL
    END AS budget_utilisation_pct,
    CURRENT_TIMESTAMP() AS dbt_updated_at
FROM CORE.STG_DAILY_METRICS m
LEFT JOIN CORE.DIM_CAMPAIGNS c USING (campaign_id);


-- ── FACT_LEADS  (fact) ────────────────────────────────────────────────────────
-- Grain: one row per lead. Includes funnel stage and cycle-time metrics.
CREATE OR REPLACE TABLE CORE.FACT_LEADS AS
SELECT
    l.lead_id,
    l.campaign_id,
    c.campaign_name,
    c.channel,
    c.channel_type,
    l.company_name,
    l.industry,
    l.company_size,
    l.created_at,
    l.mql_date,
    l.sql_date,
    l.won_date,
    l.deal_value_usd,
    l.funnel_stage,
    l.days_to_mql,
    l.days_mql_to_sql,
    l.days_sql_to_won,
    l.total_cycle_days,
    -- Boolean flags for counting at each stage
    (l.mql_date IS NOT NULL)            AS is_mql,
    (l.sql_date IS NOT NULL)            AS is_sql,
    (l.won_date IS NOT NULL)            AS is_won,
    DATE_TRUNC('month', l.created_at)   AS cohort_month,
    CURRENT_TIMESTAMP() AS dbt_updated_at
FROM CORE.STG_LEADS l
LEFT JOIN CORE.DIM_CAMPAIGNS c USING (campaign_id);


-- ── FACT_TOUCHPOINTS  (fact) ──────────────────────────────────────────────────
-- Grain: one row per lead-campaign touchpoint.
CREATE OR REPLACE TABLE CORE.FACT_TOUCHPOINTS AS
SELECT
    t.touchpoint_id,
    t.lead_id,
    t.campaign_id,
    c.campaign_name,
    c.channel,
    c.channel_type,
    l.company_size,
    l.industry,
    l.is_won,
    l.deal_value_usd,
    t.touch_date,
    t.touch_position,
    t.touch_type,
    t.is_first_touch,
    t.is_last_touch,
    -- Count of total touches for this lead (window function)
    COUNT(*) OVER (PARTITION BY t.lead_id) AS total_touches_for_lead,
    CURRENT_TIMESTAMP() AS dbt_updated_at
FROM CORE.STG_TOUCHPOINTS t
LEFT JOIN CORE.DIM_CAMPAIGNS c USING (campaign_id)
LEFT JOIN CORE.FACT_LEADS    l USING (lead_id);


-- ── DATA QUALITY CHECKS ──────────────────────────────────────────────────────
-- Run these after building core tables to catch any issues.
/*
-- 1. No orphan leads (every lead should join to a campaign)
SELECT COUNT(*) AS orphan_leads
FROM CORE.FACT_LEADS
WHERE campaign_id NOT IN (SELECT campaign_id FROM CORE.DIM_CAMPAIGNS);

-- 2. No negative spend
SELECT COUNT(*) AS negative_spend_rows
FROM CORE.FACT_DAILY_PERFORMANCE
WHERE spend_usd < 0;

-- 3. Funnel logic: sql_date must be >= mql_date
SELECT COUNT(*) AS funnel_violations
FROM CORE.FACT_LEADS
WHERE sql_date < mql_date;

-- 4. Row counts match raw
SELECT
    (SELECT COUNT(*) FROM CORE.FACT_LEADS)              AS core_leads,
    (SELECT COUNT(*) FROM RAW.LEADS)                    AS raw_leads,
    (SELECT COUNT(*) FROM CORE.FACT_DAILY_PERFORMANCE)  AS core_metrics,
    (SELECT COUNT(*) FROM RAW.DAILY_METRICS)            AS raw_metrics;
*/
