# RFM Customer Segmentation with SQL

## About this project
I used SQL (DuckDB) to analyse two years of transactions from a UK online
gift retailer and group 5,878 customers by how recently, how often and how
much they buy (RFM). The aim: decide which customers CRM should prioritise,
and how.

## Data
Online Retail II (UCI Machine Learning Repository, via Kaggle), 2009-2011.

## Method
1. Removed rows with no customer ID, cancellations, and zero or negative
   quantity or price.
2. Built one row per customer: orders, spend and last purchase date.
3. Scored each customer 1-5 on recency, frequency and monetary value.
4. Grouped customers into six segments.
5. Checked retention and the time between orders.

## Key findings
- Champions are 24% of customers and bring 69% of revenue.
- Champions and Loyal together: 44% of customers, 83% of revenue.
- 708 At risk customers spent about £1.56M in the past but have been
  inactive for 361 days on average.
- On average, about 1 in 5 new customers buy again in the month after joining.
- The median gap between repeat orders is 25 days.
- One customer accounts for 95% of Netherlands revenue.

## Charts

![Revenue by segment](segments_chart.png)

![Share of customers vs share of revenue](segment_share.png)

![Monthly revenue](monthly_revenue.png)

## Recommended actions
- **Champions:** early access to new ranges by email, with personal contact
  for the biggest accounts. Measure: repeat purchase rate.
- **At risk:** a "what's new" email sequence, with a modest offer only if
  there is no response. Measure: orders within 30 days.
- **Hibernating:** one low-cost seasonal reactivation email. Measure:
  reactivation and unsubscribe rates.
- **Timing:** test a reorder reminder at day 25 and win-back at day 50.

Each campaign would be tested against a holdout group.

## Limitations
- Cancelled orders are not fully netted out of spend.
- Many buyers are wholesalers, so results may not apply to ordinary shoppers.
- The campaigns are proposals and have not been tested.

## Files
- `rfm_analysis.sql`: all queries
- `segment_summary.csv`: results by segment
