-- =============================================================================
-- 04_attribution.sql  —  MULTI-TOUCH ATTRIBUTION MODELS
-- Purpose : Assigns revenue credit to campaigns using 4 attribution methods.
--           This is the highest-complexity SQL in the project — strong
--           portfolio signal for data modeling depth.
--
-- Models implemented:
--   1. First-Touch   — 100% credit to the first campaign touchpoint
--   2. Last-Touch    — 100% credit to the last campaign touchpoint
--   3. Linear        — Equal credit split across all touchpoints
--   4. Time-Decay    — More credit to touchpoints closer to conversion
-- =============================================================================

USE DATABASE MARKETING_DB;
USE SCHEMA   MART;
USE WAREHOUSE COMPUTE_WH;


-- ── BASE: Touchpoints enriched with won-deal revenue ─────────────────────────
-- Only include leads that eventually converted (is_won = TRUE).
-- Non-converting leads don't contribute revenue to attribute.

CREATE OR REPLACE TEMP TABLE tmp_won_touchpoints AS
SELECT
    t.touchpoint_id,
    t.lead_id,
    t.campaign_id,
    t.channel,
    t.channel_type,
    t.touch_date,
    t.touch_position,
    t.is_first_touch,
    t.is_last_touch,
    t.total_touches_for_lead,
    t.deal_value_usd,
    -- Days before conversion (for time-decay weight)
    DATEDIFF('day', t.touch_date,
        (SELECT won_date FROM CORE.FACT_LEADS l
         WHERE l.lead_id = t.lead_id))     AS days_before_conversion
FROM CORE.FACT_TOUCHPOINTS t
WHERE t.is_won = TRUE
  AND t.deal_value_usd > 0;


-- ── MODEL 1: First-Touch Attribution ─────────────────────────────────────────
CREATE OR REPLACE TABLE MART.ATTRIBUTION_FIRST_TOUCH AS
SELECT
    campaign_id,
    channel,
    channel_type,
    COUNT(DISTINCT lead_id)             AS assisted_deals,
    SUM(deal_value_usd)                 AS attributed_revenue_usd,
    ROUND(SUM(deal_value_usd)
        / (SELECT SUM(deal_value_usd) FROM tmp_won_touchpoints
           WHERE is_first_touch) * 100, 2) AS revenue_share_pct,
    'first_touch'                       AS model
FROM tmp_won_touchpoints
WHERE is_first_touch = TRUE
GROUP BY 1, 2, 3
ORDER BY attributed_revenue_usd DESC;


-- ── MODEL 2: Last-Touch Attribution ──────────────────────────────────────────
CREATE OR REPLACE TABLE MART.ATTRIBUTION_LAST_TOUCH AS
SELECT
    campaign_id,
    channel,
    channel_type,
    COUNT(DISTINCT lead_id)             AS assisted_deals,
    SUM(deal_value_usd)                 AS attributed_revenue_usd,
    ROUND(SUM(deal_value_usd)
        / (SELECT SUM(deal_value_usd) FROM tmp_won_touchpoints
           WHERE is_last_touch) * 100, 2) AS revenue_share_pct,
    'last_touch'                        AS model
FROM tmp_won_touchpoints
WHERE is_last_touch = TRUE
GROUP BY 1, 2, 3
ORDER BY attributed_revenue_usd DESC;


-- ── MODEL 3: Linear Attribution ───────────────────────────────────────────────
-- Revenue split equally across all touchpoints for a given lead.
-- Credit per touchpoint = deal_value / total_touches

CREATE OR REPLACE TABLE MART.ATTRIBUTION_LINEAR AS
WITH linear_credits AS (
    SELECT
        touchpoint_id,
        lead_id,
        campaign_id,
        channel,
        channel_type,
        deal_value_usd / total_touches_for_lead AS credit_usd
    FROM tmp_won_touchpoints
)
SELECT
    campaign_id,
    channel,
    channel_type,
    COUNT(DISTINCT lead_id)             AS assisted_deals,
    ROUND(SUM(credit_usd), 2)           AS attributed_revenue_usd,
    ROUND(SUM(credit_usd)
        / (SELECT SUM(deal_value_usd / total_touches_for_lead)
           FROM tmp_won_touchpoints) * 100, 2) AS revenue_share_pct,
    'linear'                            AS model
FROM linear_credits
GROUP BY 1, 2, 3
ORDER BY attributed_revenue_usd DESC;


-- ── MODEL 4: Time-Decay Attribution ───────────────────────────────────────────
-- Touchpoints closer to conversion get more credit.
-- Weight = e^(-λ * days_before_conversion), λ = 0.05 (7-day half-life ≈ ln2/14)
-- Normalized so weights sum to 1 within each lead.

CREATE OR REPLACE TABLE MART.ATTRIBUTION_TIME_DECAY AS
WITH weights AS (
    SELECT
        touchpoint_id,
        lead_id,
        campaign_id,
        channel,
        channel_type,
        deal_value_usd,
        days_before_conversion,
        -- Exponential decay weight (higher = closer to close)
        EXP(-0.05 * days_before_conversion) AS raw_weight,
        SUM(EXP(-0.05 * days_before_conversion)) OVER (
            PARTITION BY lead_id
        )                                    AS total_weight_for_lead
    FROM tmp_won_touchpoints
),
credits AS (
    SELECT
        touchpoint_id,
        lead_id,
        campaign_id,
        channel,
        channel_type,
        deal_value_usd * (raw_weight / total_weight_for_lead) AS credit_usd
    FROM weights
)
SELECT
    campaign_id,
    channel,
    channel_type,
    COUNT(DISTINCT lead_id)             AS assisted_deals,
    ROUND(SUM(credit_usd), 2)           AS attributed_revenue_usd,
    ROUND(SUM(credit_usd)
        / (SELECT SUM(deal_value_usd) FROM tmp_won_touchpoints) * 100, 2
    )                                   AS revenue_share_pct,
    'time_decay'                        AS model
FROM credits
GROUP BY 1, 2, 3
ORDER BY attributed_revenue_usd DESC;


-- ── UNIFIED VIEW: All models side-by-side ────────────────────────────────────
-- Use this for the "attribution model comparison" dashboard card.

CREATE OR REPLACE VIEW MART.ATTRIBUTION_COMPARISON AS
    SELECT * FROM MART.ATTRIBUTION_FIRST_TOUCH UNION ALL
    SELECT * FROM MART.ATTRIBUTION_LAST_TOUCH  UNION ALL
    SELECT * FROM MART.ATTRIBUTION_LINEAR      UNION ALL
    SELECT * FROM MART.ATTRIBUTION_TIME_DECAY;


-- ── PIVOT VIEW: One row per campaign, all models as columns ──────────────────
CREATE OR REPLACE VIEW MART.ATTRIBUTION_PIVOT AS
SELECT
    campaign_id,
    channel,
    channel_type,
    MAX(CASE WHEN model = 'first_touch'  THEN attributed_revenue_usd END) AS first_touch_usd,
    MAX(CASE WHEN model = 'last_touch'   THEN attributed_revenue_usd END) AS last_touch_usd,
    MAX(CASE WHEN model = 'linear'       THEN attributed_revenue_usd END) AS linear_usd,
    MAX(CASE WHEN model = 'time_decay'   THEN attributed_revenue_usd END) AS time_decay_usd,
    -- Delta: last-touch vs linear (shows which campaigns are over/under credited by L1)
    ROUND(
        MAX(CASE WHEN model = 'last_touch' THEN attributed_revenue_usd END) -
        MAX(CASE WHEN model = 'linear'     THEN attributed_revenue_usd END), 2
    )                                       AS last_vs_linear_delta_usd
FROM MART.ATTRIBUTION_COMPARISON
GROUP BY 1, 2, 3
ORDER BY linear_usd DESC NULLS LAST;
