-- =============================================================================
-- 03_mart.sql  —  LAYER 3: MART
-- Purpose : Aggregated, report-ready tables. These power dashboards directly.
--           No raw joins here — read only from CORE tables.
--           Each mart answers a specific business question.
-- =============================================================================

USE DATABASE MARKETING_DB;
USE SCHEMA   MART;
USE WAREHOUSE COMPUTE_WH;


-- ── MART 1: Channel Performance Over Time ─────────────────────────────────────
-- Business question: Which channels are driving the most efficient spend
--                    month-over-month?
-- Powers: Line chart of CTR / CPC / spend by channel and month.

CREATE OR REPLACE TABLE MART.CHANNEL_PERFORMANCE_MONTHLY AS
SELECT
    metric_month,
    channel,
    channel_type,
    COUNT(DISTINCT campaign_id)         AS active_campaigns,
    SUM(impressions)                    AS total_impressions,
    SUM(clicks)                         AS total_clicks,
    SUM(spend_usd)                      AS total_spend_usd,
    ROUND(AVG(ctr) * 100, 4)            AS avg_ctr_pct,
    ROUND(SUM(spend_usd)
        / NULLIF(SUM(clicks), 0), 2)    AS blended_cpc_usd,
    -- Month-over-month spend delta (window function)
    ROUND(
        (SUM(spend_usd) - LAG(SUM(spend_usd)) OVER (
            PARTITION BY channel
            ORDER BY metric_month
        )) / NULLIF(LAG(SUM(spend_usd)) OVER (
            PARTITION BY channel
            ORDER BY metric_month
        ), 0) * 100, 2
    )                                   AS spend_mom_delta_pct
FROM CORE.FACT_DAILY_PERFORMANCE
GROUP BY 1, 2, 3
ORDER BY metric_month, channel;


-- ── MART 2: Conversion Funnel ─────────────────────────────────────────────────
-- Business question: Where does the funnel leak by channel and company size?
-- Powers: Funnel chart, conversion rate table.

CREATE OR REPLACE TABLE MART.CONVERSION_FUNNEL AS
SELECT
    cohort_month,
    channel,
    channel_type,
    company_size,
    industry,
    COUNT(lead_id)                              AS total_leads,
    SUM(is_mql::INT)                            AS mqls,
    SUM(is_sql::INT)                            AS sqls,
    SUM(is_won::INT)                            AS won_deals,
    SUM(deal_value_usd)                         AS total_revenue_usd,
    ROUND(AVG(deal_value_usd)
        FILTER (WHERE is_won), 2)               AS avg_deal_size_usd,
    -- Conversion rates
    ROUND(SUM(is_mql::INT)
        / NULLIF(COUNT(lead_id), 0) * 100, 2)  AS lead_to_mql_pct,
    ROUND(SUM(is_sql::INT)
        / NULLIF(SUM(is_mql::INT), 0) * 100, 2) AS mql_to_sql_pct,
    ROUND(SUM(is_won::INT)
        / NULLIF(SUM(is_sql::INT), 0) * 100, 2) AS sql_to_won_pct,
    ROUND(SUM(is_won::INT)
        / NULLIF(COUNT(lead_id), 0) * 100, 2)  AS overall_conversion_pct,
    -- Velocity metrics
    ROUND(AVG(days_to_mql), 1)                 AS avg_days_to_mql,
    ROUND(AVG(days_mql_to_sql), 1)             AS avg_days_mql_to_sql,
    ROUND(AVG(days_sql_to_won), 1)             AS avg_days_sql_to_won,
    ROUND(AVG(total_cycle_days), 1)            AS avg_total_cycle_days
FROM CORE.FACT_LEADS
GROUP BY 1, 2, 3, 4, 5
ORDER BY cohort_month, channel, company_size;


-- ── MART 3: Campaign ROI Summary ─────────────────────────────────────────────
-- Business question: What is the ROI and cost-per-acquisition per campaign?
-- Powers: Campaign leaderboard / ranked bar chart.

CREATE OR REPLACE TABLE MART.CAMPAIGN_ROI AS
WITH spend AS (
    SELECT
        campaign_id,
        SUM(spend_usd)   AS total_spend_usd,
        SUM(clicks)      AS total_clicks,
        SUM(impressions) AS total_impressions,
        AVG(ctr)         AS avg_ctr
    FROM CORE.FACT_DAILY_PERFORMANCE
    GROUP BY campaign_id
),
outcomes AS (
    SELECT
        campaign_id,
        COUNT(lead_id)           AS total_leads,
        SUM(is_mql::INT)         AS mqls,
        SUM(is_sql::INT)         AS sqls,
        SUM(is_won::INT)         AS won_deals,
        SUM(deal_value_usd)      AS total_revenue_usd
    FROM CORE.FACT_LEADS
    GROUP BY campaign_id
)
SELECT
    d.campaign_id,
    d.campaign_name,
    d.channel,
    d.channel_type,
    d.target_industry,
    d.target_size,
    d.total_budget_usd,
    s.total_spend_usd,
    s.total_impressions,
    s.total_clicks,
    ROUND(s.avg_ctr * 100, 3)       AS avg_ctr_pct,
    o.total_leads,
    o.mqls,
    o.sqls,
    o.won_deals,
    COALESCE(o.total_revenue_usd, 0) AS total_revenue_usd,
    -- Cost metrics
    ROUND(s.total_spend_usd
        / NULLIF(o.total_leads, 0), 2)      AS cost_per_lead_usd,
    ROUND(s.total_spend_usd
        / NULLIF(o.won_deals, 0), 2)        AS cost_per_acquisition_usd,
    -- ROI: (revenue - spend) / spend
    ROUND((COALESCE(o.total_revenue_usd, 0) - s.total_spend_usd)
        / NULLIF(s.total_spend_usd, 0) * 100, 2) AS roi_pct,
    -- ROAS: revenue / spend
    ROUND(COALESCE(o.total_revenue_usd, 0)
        / NULLIF(s.total_spend_usd, 0), 2)  AS roas,
    -- Rank by ROI within channel
    RANK() OVER (
        PARTITION BY d.channel
        ORDER BY COALESCE(o.total_revenue_usd, 0)
            / NULLIF(s.total_spend_usd, 0) DESC
    )                                       AS roi_rank_in_channel
FROM CORE.DIM_CAMPAIGNS d
LEFT JOIN spend    s USING (campaign_id)
LEFT JOIN outcomes o USING (campaign_id)
ORDER BY roi_pct DESC NULLS LAST;


-- ── MART 4: Executive KPI Summary (single-row scorecard) ─────────────────────
-- Business question: What are the top-line numbers for the full year?
-- Powers: KPI cards at the top of any dashboard.

CREATE OR REPLACE VIEW MART.EXEC_KPI_SCORECARD AS
SELECT
    MIN(metric_month)                               AS period_start,
    MAX(metric_month)                               AS period_end,
    SUM(total_spend_usd)                            AS ytd_spend_usd,
    SUM(total_impressions)                          AS ytd_impressions,
    SUM(total_clicks)                               AS ytd_clicks,
    ROUND(AVG(avg_ctr_pct), 3)                      AS avg_ctr_pct,
    ROUND(SUM(total_spend_usd)
        / NULLIF(SUM(total_clicks), 0), 2)          AS blended_cpc_usd,
    (SELECT COUNT(*) FROM CORE.FACT_LEADS)          AS total_leads,
    (SELECT SUM(is_won::INT) FROM CORE.FACT_LEADS)  AS total_won_deals,
    (SELECT SUM(deal_value_usd) FROM CORE.FACT_LEADS
        WHERE is_won)                               AS total_revenue_usd,
    ROUND(
        (SELECT SUM(deal_value_usd) FROM CORE.FACT_LEADS WHERE is_won)
        / NULLIF(SUM(total_spend_usd), 0), 2
    )                                               AS blended_roas
FROM MART.CHANNEL_PERFORMANCE_MONTHLY;
