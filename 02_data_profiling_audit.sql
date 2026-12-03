/* ============================================================================
   PROJECT: Multi-Channel Retail & Supply Chain Revenue Leakage Analysis
   SCRIPT 02: Data Profiling & Anomaly Detection Audit
============================================================================ */
USE RetailLeakage_DW;
GO

-- 1. Row Counts & Duplicate Primary Key Audit
SELECT 'stg.Raw_Products'     AS Table_Name, COUNT(*) AS Total_Rows, COUNT(DISTINCT SKU_Code)      AS Unique_Keys FROM stg.Raw_Products
UNION ALL
SELECT 'stg.Raw_Customers',    COUNT(*), COUNT(DISTINCT Customer_ID)   FROM stg.Raw_Customers
UNION ALL
SELECT 'stg.Raw_Sales_Orders', COUNT(*), COUNT(DISTINCT Order_Line_ID) FROM stg.Raw_Sales_Orders
UNION ALL
SELECT 'stg.Raw_Returns_Log',  COUNT(*), COUNT(DISTINCT Return_ID)     FROM stg.Raw_Returns_Log
UNION ALL
SELECT 'stg.Raw_Logistics_SLA',COUNT(*), COUNT(DISTINCT Shipment_ID)   FROM stg.Raw_Logistics_SLA;

SELECT Customer_ID, COUNT(*) AS Duplicate_Count
FROM stg.Raw_Customers
GROUP BY Customer_ID
HAVING COUNT(*) > 1;

SELECT Order_Line_ID, COUNT(*) AS Duplicate_Count
FROM stg.Raw_Sales_Orders
GROUP BY Order_Line_ID
HAVING COUNT(*) > 1;

-- 2. Standardization & Formatting Audit
SELECT Category AS Raw_Category, LEN(Category) AS Raw_Length, LEN(TRIM(Category)) AS Trimmed_Length, COUNT(*) AS SKU_Count
FROM stg.Raw_Products
GROUP BY Category;

SELECT City AS Raw_City, COUNT(*) AS Customer_Count
FROM stg.Raw_Customers
GROUP BY City
ORDER BY Raw_City;

-- 3. Data Type & Date Format Parsing Audit
SELECT Order_Line_ID, Order_ID, Qty_Ordered, Unit_Sell_Price, Discount_Pct
FROM stg.Raw_Sales_Orders
WHERE TRY_CAST(Qty_Ordered AS INT) IS NULL
   OR TRY_CAST(Qty_Ordered AS INT) <= 0
   OR TRY_CAST(Unit_Sell_Price AS DECIMAL(18,2)) IS NULL;

SELECT 
    CASE 
        WHEN TRY_CONVERT(DATE, Order_Date, 23) IS NOT NULL THEN 'ISO Format (yyyy-MM-dd)'
        WHEN TRY_CONVERT(DATE, Order_Date, 103) IS NOT NULL THEN 'UK/NG Format (dd/MM/yyyy)'
        ELSE 'Unparseable / Corrupt Date'
    END AS Detected_Date_Format,
    COUNT(*) AS Row_Count
FROM stg.Raw_Sales_Orders
GROUP BY 
    CASE 
        WHEN TRY_CONVERT(DATE, Order_Date, 23) IS NOT NULL THEN 'ISO Format (yyyy-MM-dd)'
        WHEN TRY_CONVERT(DATE, Order_Date, 103) IS NOT NULL THEN 'UK/NG Format (dd/MM/yyyy)'
        ELSE 'Unparseable / Corrupt Date'
    END;

-- 4. Referential Integrity Audit
SELECT COUNT(DISTINCT s.Order_ID) AS Orders_Missing_Shipment_Record
FROM stg.Raw_Sales_Orders s
LEFT JOIN stg.Raw_Logistics_SLA l ON s.Order_ID = l.Order_ID
WHERE l.Order_ID IS NULL;

-- 5. Business Rule & Revenue Leakage Audit
WITH CleanedSales AS (
    SELECT 
        s.Sales_Rep,
        YEAR(COALESCE(TRY_CONVERT(DATE, s.Order_Date, 23), TRY_CONVERT(DATE, s.Order_Date, 103))) AS Order_Year,
        DATEPART(QUARTER, COALESCE(TRY_CONVERT(DATE, s.Order_Date, 23), TRY_CONVERT(DATE, s.Order_Date, 103))) AS Order_Qtr,
        CAST(REPLACE(s.Discount_Pct, '%', '') AS DECIMAL(5,2)) / 100.0 AS Applied_Disc,
        CASE WHEN p.Max_Allowed_Disc LIKE '%\%%' ESCAPE '\' 
             THEN CAST(REPLACE(p.Max_Allowed_Disc, '%', '') AS DECIMAL(5,2)) / 100.0
             ELSE CAST(p.Max_Allowed_Disc AS DECIMAL(5,2))
        END AS Max_Allowed_Disc
    FROM stg.Raw_Sales_Orders s
    JOIN stg.Raw_Products p ON s.SKU_Code = p.SKU_Code
    WHERE TRY_CAST(s.Qty_Ordered AS INT) > 0
)
SELECT 
    Sales_Rep, Order_Year, Order_Qtr,
    COUNT(*) AS Total_Lines,
    SUM(CASE WHEN Applied_Disc > Max_Allowed_Disc THEN 1 ELSE 0 END) AS Policy_Violations,
    CAST(AVG(Applied_Disc) * 100 AS DECIMAL(5,2)) AS Avg_Discount_Pct
FROM CleanedSales
GROUP BY Sales_Rep, Order_Year, Order_Qtr
ORDER BY Policy_Violations DESC;

SELECT 
    p.Supplier_Name,
    COUNT(DISTINCT s.Order_Line_ID) AS Total_Order_Lines,
    COUNT(DISTINCT r.Return_ID) AS Total_Returns,
    CAST(COUNT(DISTINCT r.Return_ID) * 100.0 / COUNT(DISTINCT s.Order_Line_ID) AS DECIMAL(5,2)) AS Return_Rate_Pct,
    SUM(CASE WHEN r.Restockable_Flg = 'No' THEN 1 ELSE 0 END) AS Non_Restockable_WriteOffs
FROM stg.Raw_Sales_Orders s
JOIN stg.Raw_Products p ON s.SKU_Code = p.SKU_Code
LEFT JOIN stg.Raw_Returns_Log r ON s.Order_Line_ID = r.Order_Line_ID
WHERE TRY_CAST(s.Qty_Ordered AS INT) > 0
GROUP BY p.Supplier_Name
ORDER BY Return_Rate_Pct DESC;

SELECT 
    Courier_Partner,
    COUNT(*) AS Total_Shipments,
    AVG(DATEDIFF(DAY, CAST(Dispatched_Date AS DATE), CAST(Delivered_Date AS DATE))) AS Avg_Transit_Days,
    SUM(CASE WHEN DATEDIFF(DAY, CAST(Dispatched_Date AS DATE), CAST(Delivered_Date AS DATE)) > CAST(Promised_Days AS INT) THEN 1 ELSE 0 END) AS Late_Deliveries
FROM stg.Raw_Logistics_SLA
GROUP BY Courier_Partner;
GO