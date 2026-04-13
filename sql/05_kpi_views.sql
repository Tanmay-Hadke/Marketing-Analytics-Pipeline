-- =============================================================================
-- 05_kpi_views.sql  —  REPORTING VIEWS
-- Purpose : Thin, named views on top of MART tables.
--           These are what you'd connect Domo / BI tools to directly.
-- =============================================================================

USE DATABASE MARKETING_DB;
USE SCHEMA   MART;
USE WAREHOUSE COMPUTE_WH;


-- ── VIEW 1: Channel Efficiency Dashboard ─────────────────────────────────────
-- For the main performance line chart. One row per channel per month.

CREATE OR REPLACE VIEW MART.V_CHANNEL_EFFICIENCY AS
SELECT
    TO_CHAR(metric_month, 'Mon YYYY')   AS month_label,
    metric_month,
    channel,
    channel_type,
    active_campaigns,
    total_impressions,
    total_clicks,
    total_spend_usd,
    avg_ctr_pct,
    blended_cpc_usd,
    spend_mom_delta_pct,
    -- Running total spend per channel
    SUM(total_spend_usd) OVER (
        PARTITION BY channel
        ORDER BY metric_month
        ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
    )                                   AS cumulative_spend_usd
FROM MART.CHANNEL_PERFORMANCE_MONTHLY;


-- ── VIEW 2: Funnel Health by Segment ─────────────────────────────────────────
-- For the funnel conversion card. Latest 3-month rolling window.

CREATE OR REPLACE VIEW MART.V_FUNNEL_HEALTH AS
SELECT
    channel,
    company_size,
    industry,
    SUM(total_leads)                    AS leads_90d,
    SUM(mqls)                           AS mqls_90d,
    SUM(sqls)                           AS sqls_90d,
    SUM(won_deals)                      AS won_90d,
    SUM(total_revenue_usd)              AS revenue_90d_usd,
    ROUND(AVG(lead_to_mql_pct), 2)      AS avg_lead_to_mql_pct,
    ROUND(AVG(mql_to_sql_pct), 2)       AS avg_mql_to_sql_pct,
    ROUND(AVG(sql_to_won_pct), 2)       AS avg_sql_to_won_pct,
    ROUND(AVG(overall_conversion_pct), 2) AS avg_overall_conv_pct,
    ROUND(AVG(avg_total_cycle_days), 1) AS avg_cycle_days
FROM MART.CONVERSION_FUNNEL
WHERE cohort_month >= DATEADD('month', -3, DATE_TRUNC('month', CURRENT_DATE))
GROUP BY 1, 2, 3;


-- ── VIEW 3: Campaign Leaderboard ──────────────────────────────────────────────
-- Top 20 campaigns by ROAS. Powers the ranked bar / table card.

CREATE OR REPLACE VIEW MART.V_CAMPAIGN_LEADERBOARD AS
SELECT
    campaign_id,
    campaign_name,
    channel,
    target_industry,
    target_size,
    total_spend_usd,
    total_revenue_usd,
    total_leads,
    won_deals,
    roas,
    roi_pct,
    cost_per_lead_usd,
    cost_per_acquisition_usd,
    roi_rank_in_channel
FROM MART.CAMPAIGN_ROI
WHERE total_spend_usd > 0
ORDER BY roas DESC NULLS LAST
LIMIT 20;


-- ── VIEW 4: Attribution Model Comparison ─────────────────────────────────────
-- For the "which model gives which channel credit" stacked bar.

CREATE OR REPLACE VIEW MART.V_ATTRIBUTION_BY_CHANNEL AS
SELECT
    channel,
    channel_type,
    SUM(first_touch_usd)            AS first_touch_revenue_usd,
    SUM(last_touch_usd)             AS last_touch_revenue_usd,
    SUM(linear_usd)                 AS linear_revenue_usd,
    SUM(time_decay_usd)             AS time_decay_revenue_usd,
    -- Variance: how much does first-touch disagree with linear?
    ROUND(
        (SUM(first_touch_usd) - SUM(linear_usd))
        / NULLIF(SUM(linear_usd), 0) * 100, 2
    )                               AS first_vs_linear_variance_pct
FROM MART.ATTRIBUTION_PIVOT
GROUP BY 1, 2
ORDER BY linear_revenue_usd DESC;


-- ── QUICK SANITY CHECK ───────────────────────────────────────────────────────
/*
-- Confirm all views are populated:
SELECT 'V_CHANNEL_EFFICIENCY',  COUNT(*) FROM MART.V_CHANNEL_EFFICIENCY  UNION ALL
SELECT 'V_FUNNEL_HEALTH',       COUNT(*) FROM MART.V_FUNNEL_HEALTH        UNION ALL
SELECT 'V_CAMPAIGN_LEADERBOARD',COUNT(*) FROM MART.V_CAMPAIGN_LEADERBOARD UNION ALL
SELECT 'V_ATTRIBUTION_BY_CHANNEL', COUNT(*) FROM MART.V_ATTRIBUTION_BY_CHANNEL;
*/
