/* ============================================================================
   PROJECT: Multi-Channel Retail & Supply Chain Revenue Leakage Analysis
   SCRIPT 04: Reporting Layer Views for Excel & Power BI Consumption
============================================================================ */
USE RetailLeakage_DW;
GO

CREATE OR ALTER VIEW rpt.vw_Excel_Sales_Master AS
SELECT 
    fs.Order_Line_ID,
    fs.Order_ID,
    d.FullDate              AS Order_Date,
    d.CalendarYear          AS Order_Year,
    d.QuarterLabel          AS Order_Quarter,
    d.YearMonth             AS Year_Month,
    d.MonthName             AS Month_Name,
    c.Customer_ID,
    c.Customer_Name,
    c.Segment               AS Customer_Segment,
    c.City,
    fs.Channel,
    fs.Sales_Rep,
    fs.Fulfillment_Hub,
    p.SKU_Code,
    p.Product_Name,
    p.Category,
    p.Supplier_Name,
    fs.Qty_Ordered,
    fs.Unit_Sell_Price_NGN,
    fs.Unit_Cost_NGN,
    fs.Applied_Discount_Pct,
    fs.Max_Allowed_Disc_Pct,
    fs.Gross_Revenue_NGN,
    fs.Discount_Amount_NGN,
    fs.Net_Revenue_NGN,
    fs.Total_COGS_NGN,
    fs.Gross_Profit_NGN,
    fs.Is_Discount_Violation,
    fs.Discount_Leakage_NGN,
    ISNULL(fr.Refund_Amount_NGN, 0)          AS Refund_Amount_NGN,
    ISNULL(fr.Over_Refund_Leakage_NGN, 0)    AS Over_Refund_Leakage_NGN,
    ISNULL(fr.Inventory_WriteOff_NGN, 0)     AS Inventory_WriteOff_NGN,
    fr.Return_Reason,
    fl.Courier_Partner,
    fl.Actual_Transit_Days,
    ISNULL(CAST(fl.Is_SLA_Breach AS INT), 0) AS Is_SLA_Breach
FROM dw.Fact_Sales fs
JOIN dw.Dim_Date d             ON fs.OrderDateKey = d.DateKey
JOIN dw.Dim_Customers c        ON fs.CustomerKey  = c.CustomerKey
JOIN dw.Dim_Products p         ON fs.ProductKey   = p.ProductKey
LEFT JOIN dw.Fact_Returns fr   ON fs.SalesKey     = fr.SalesKey
LEFT JOIN dw.Fact_Logistics fl ON fs.Order_ID     = fl.Order_ID;
GO

CREATE OR ALTER VIEW rpt.vw_Excel_Monthly_PnL AS
SELECT 
    d.CalendarYear,
    d.YearMonth,
    d.QuarterLabel,
    SUM(fs.Gross_Revenue_NGN)       AS Gross_Revenue,
    SUM(fs.Discount_Amount_NGN)     AS Total_Discounts,
    SUM(fs.Discount_Leakage_NGN)    AS Unauthorized_Discount_Leakage,
    SUM(fs.Net_Revenue_NGN)         AS Net_Revenue,
    SUM(fs.Total_COGS_NGN)          AS COGS,
    SUM(fs.Gross_Profit_NGN)        AS Gross_Profit_Before_Returns,
    SUM(ISNULL(fr.Refund_Amount_NGN, 0))       AS Total_Refunds,
    SUM(ISNULL(fr.Over_Refund_Leakage_NGN, 0)) AS Over_Refund_Leakage,
    SUM(ISNULL(fr.Inventory_WriteOff_NGN, 0))  AS Non_Restockable_WriteOffs,
    SUM(fs.Gross_Profit_NGN) 
        - SUM(ISNULL(fr.Over_Refund_Leakage_NGN, 0)) 
        - SUM(ISNULL(fr.Inventory_WriteOff_NGN, 0)) AS True_Net_Margin_NGN
FROM dw.Fact_Sales fs
JOIN dw.Dim_Date d           ON fs.OrderDateKey = d.DateKey
LEFT JOIN dw.Fact_Returns fr ON fs.SalesKey     = fr.SalesKey
GROUP BY d.CalendarYear, d.YearMonth, d.QuarterLabel;
GO