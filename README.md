# Marketing Analytics Pipeline 🧠📊

[![Snowflake](https://img.shields.io/badge/Snowflake-Enabled-blue.svg)](https://www.snowflake.com)
[![Python](https://img.shields.io/badge/Python-3.9%2B-yellow.svg)](https://www.python.org)
[![SQL](https://img.shields.io/badge/SQL-Advanced-orange.svg)](https://www.snowflake.com)

A production-ready **multi-layer data pipeline** for marketing attribution analytics using Snowflake. Implements **4 attribution models** (First-Touch, Last-Touch, Linear, Time-Decay) with advanced SQL window functions.

## ✨ Features

- **3-Layer Architecture**: Raw → Core → Mart (Medallion Architecture)
- **Multi-Touch Attribution**: 4 models including custom Time-Decay (\(e^{-\lambda \cdot t}\))
- **Synthetic Data Generation**: 10K+ rows of realistic campaign/touchpoint data
- **BI-Ready Views**: Optimized for Snowsight dashboards and BI tools
- **Data Quality**: Built-in validation at CORE layer

## 🏗️ Architecture Overview

| Layer | Schema | Purpose |
|-------|--------|---------|
| **Raw** | `MARKETING_DB.RAW` | Permissive, typed copies of source CSVs. No logic applied. |
| **Core** | `MARKETING_DB.CORE` | Cleaned facts, dimensions, data quality checks. **Single Source of Truth**. |
| **Mart** | `MARKETING_DB.MART` | Aggregated tables, attribution models. BI tools connect here. |

## 📊 Business Logic Highlight: Multi-Touch Attribution

Distributes revenue credit across campaign touchpoints using 4 models:

- **First-Touch**: 100% to top-of-funnel campaign
- **Last-Touch**: 100% to final touchpoint before conversion
- **Linear**: Equal split across all touchpoints
- **Time-Decay**: \(e^{-\lambda \cdot t}\) (\(\lambda=0.05\)), ~14-day half-life

## 🛠️ Quickstart

### Prerequisites
- [Snowflake Free Trial](https://signup.snowflake.com) (AWS/US-East recommended)
- Python 3.9+

### 1. Setup Snowflake Environment
```sql
-- Execute in Snowflake Worksheet
#source setup/00_snowflake_setup.sql
```

### 2. Install & Generate Data
```bash
pip install -r requirements.txt

# Set credentials
export SNOWFLAKE_USER="your_user"
export SNOWFLAKE_PASSWORD="your_password"
export SNOWFLAKE_ACCOUNT="your_account_identifier"

# Generate & upload 10K+ rows
python data/generate_data.py
```

### 3. Build Pipeline (Exact Order)
sql/01_staging.sql # Layer 1: Raw staging
sql/02_core.sql # Layer 2: Cleaned facts/dimensions
sql/03_mart.sql # Layer 3: Aggregations
sql/04_attribution.sql # Layer 3: Attribution models
sql/05_kpi_views.sql # Layer 3: BI views


## 📈 Dashboard
![Snowsight Dashboard](assets/dashboard_mockup.png)
*Built using `MART.V_*` reporting views*

## 📁 Repository Structure

├── assets/                     # Architecture diagrams and dashboard screenshots
├── data/
│   └── generate_data.py        # Python script to synthesize campaigns, leads, and touchpoints
├── setup/
│   └── 00_snowflake_setup.sql  # Base DDL for Snowflake environment creation
└── sql/
    ├── 01_staging.sql          # Layer 1: Staging views
    ├── 02_core.sql             # Layer 2: Fact and Dimension tables
    ├── 03_mart.sql             # Layer 3: Aggregated business metrics
    ├── 04_attribution.sql      # Layer 3: Multi-touch attribution models
    └── 05_kpi_views.sql        # Layer 3: BI-optimized reporting views


## 🚀 Next Steps
1. Connect BI tools (Tableau/Looker) to `MART.V_*` views
2. Schedule data refresh with Snowflake Tasks
3. Scale with additional campaigns/sources

## 🤝 Contributing
Pull requests welcome! See [CONTRIBUTING.md](CONTRIBUTING.md)

## 📄 License
[MIT](LICENSE)

---

**Built with ❤️ for marketing data teams**
