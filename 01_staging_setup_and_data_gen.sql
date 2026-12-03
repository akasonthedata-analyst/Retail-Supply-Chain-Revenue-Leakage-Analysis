/* ============================================================================
   PROJECT: Multi-Channel Retail & Supply Chain Revenue Leakage Analysis
   SCRIPT 01: Database Creation, Staging Tables & Messy Data Generation
   ENVIRONMENT: SQL Server (SSMS)
============================================================================ */

IF NOT EXISTS (SELECT name FROM sys.databases WHERE name = N'RetailLeakage_DW')
BEGIN
    CREATE DATABASE RetailLeakage_DW;
END
GO

USE RetailLeakage_DW;
GO

IF NOT EXISTS (SELECT * FROM sys.schemas WHERE name = N'stg') EXEC('CREATE SCHEMA stg');
IF NOT EXISTS (SELECT * FROM sys.schemas WHERE name = N'dw')  EXEC('CREATE SCHEMA dw');
IF NOT EXISTS (SELECT * FROM sys.schemas WHERE name = N'rpt') EXEC('CREATE SCHEMA rpt');
GO

DROP TABLE IF EXISTS stg.Raw_Logistics_SLA;
DROP TABLE IF EXISTS stg.Raw_Returns_Log;
DROP TABLE IF EXISTS stg.Raw_Sales_Orders;
DROP TABLE IF EXISTS stg.Raw_Customers;
DROP TABLE IF EXISTS stg.Raw_Products;
GO

CREATE TABLE stg.Raw_Products (
    SKU_Code         NVARCHAR(100),
    Product_Name     NVARCHAR(255),
    Category         NVARCHAR(100),
    Supplier_Name    NVARCHAR(150),
    Unit_Cost_NGN    NVARCHAR(100),
    List_Price_NGN   NVARCHAR(100),
    Max_Allowed_Disc NVARCHAR(50)
);

CREATE TABLE stg.Raw_Customers (
    Customer_ID     NVARCHAR(100),
    Customer_Name   NVARCHAR(255),
    Segment         NVARCHAR(100),
    City            NVARCHAR(100),
    Account_Manager NVARCHAR(100),
    Credit_Limit    NVARCHAR(100)
);

CREATE TABLE stg.Raw_Sales_Orders (
    Order_Line_ID   NVARCHAR(100),
    Order_ID        NVARCHAR(100),
    Order_Date      NVARCHAR(100),
    Customer_ID     NVARCHAR(100),
    SKU_Code        NVARCHAR(100),
    Channel         NVARCHAR(100),
    Sales_Rep       NVARCHAR(100),
    Qty_Ordered     NVARCHAR(100),
    Unit_Sell_Price NVARCHAR(100),
    Discount_Pct    NVARCHAR(100),
    Fulfillment_Hub NVARCHAR(100)
);

CREATE TABLE stg.Raw_Returns_Log (
    Return_ID       NVARCHAR(100),
    Order_Line_ID   NVARCHAR(100),
    Return_Date     NVARCHAR(100),
    Qty_Returned    NVARCHAR(100),
    Return_Reason   NVARCHAR(255),
    Refund_Amount   NVARCHAR(100),
    Restockable_Flg NVARCHAR(50)
);

CREATE TABLE stg.Raw_Logistics_SLA (
    Shipment_ID     NVARCHAR(100),
    Order_ID        NVARCHAR(100),
    Courier_Partner NVARCHAR(100),
    Dispatched_Date NVARCHAR(100),
    Delivered_Date  NVARCHAR(100),
    Promised_Days   NVARCHAR(50),
    Shipping_Fee    NVARCHAR(100)
);
GO

SET NOCOUNT ON;

-- A. Populate 50 Products
WITH Tally50 AS (
    SELECT TOP 50 ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) AS n
    FROM sys.all_objects
)
INSERT INTO stg.Raw_Products
SELECT 
    'SKU-' + RIGHT('0000' + CAST(n AS VARCHAR(10)), 4),
    CASE (n % 5)
        WHEN 0 THEN 'Industrial Inverter Battery 220Ah - V' + CAST(n AS VARCHAR(5))
        WHEN 1 THEN 'Smart POS Terminal Pro X' + CAST(n AS VARCHAR(5))
        WHEN 2 THEN 'Commercial Solar Panel 450W Gen' + CAST(n AS VARCHAR(5))
        WHEN 3 THEN 'Carton Premium Cooking Oil 25L #' + CAST(n AS VARCHAR(5))
        ELSE 'Heavy Duty Generator 5.5KVA Model ' + CAST(n AS VARCHAR(5))
    END,
    CASE 
        WHEN n % 4 = 0 THEN 'electronics'
        WHEN n % 4 = 1 THEN '  Energy & Power '
        WHEN n % 4 = 2 THEN 'FMCG Wholesale'
        ELSE 'Industrial Equipment'
    END,
    CASE (n % 4)
        WHEN 0 THEN 'Apex Global Imports'
        WHEN 1 THEN 'Zenith Manufacturing Ltd'
        WHEN 2 THEN 'Kano Agro & Allied'
        ELSE 'Delta Tech Distributors'
    END,
    CASE WHEN n % 3 = 0 
         THEN 'NGN ' + FORMAT((n * 12500) + 15000, 'N2')
         ELSE CAST((n * 12500) + 15000 AS VARCHAR(50)) 
    END,
    CASE WHEN n % 4 = 0 
         THEN N'₦' + FORMAT(((n * 12500) + 15000) * 1.32, 'N2')
         ELSE CAST(CAST(((n * 12500) + 15000) * 1.32 AS DECIMAL(18,2)) AS VARCHAR(50))
    END,
    CASE WHEN n % 2 = 0 THEN '15%' ELSE '0.10' END
FROM Tally50;

-- B. Populate 400 Customers + 5 Duplicates
WITH Tally400 AS (
    SELECT TOP 400 ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) AS n
    FROM sys.all_objects
)
INSERT INTO stg.Raw_Customers
SELECT 
    'CUST-' + RIGHT('0000' + CAST(n AS VARCHAR(10)), 4),
    CASE WHEN n % 3 = 0 THEN 'MegaMart Stores Ltd - Branch ' + CAST(n AS VARCHAR(10))
         WHEN n % 3 = 1 THEN 'PrimeHub Ventures #' + CAST(n AS VARCHAR(10))
         ELSE 'Retail Customer ' + CAST(n AS VARCHAR(10))
    END,
    CASE WHEN n % 3 IN (0,1) THEN 'B2B Wholesale' ELSE 'B2C Retail' END,
    CASE (n % 7)
        WHEN 0 THEN 'Lagos'
        WHEN 1 THEN 'lagos '
        WHEN 2 THEN 'Abuja (FCT)'
        WHEN 3 THEN 'Abuja'
        WHEN 4 THEN 'Port Harcourt'
        WHEN 5 THEN 'Kano'
        ELSE 'Ibadan'
    END,
    CASE (n % 5)
        WHEN 0 THEN 'Chinedu Okafor'
        WHEN 1 THEN 'Amina Yusuf'
        WHEN 2 THEN 'Tunde Bakare'
        WHEN 3 THEN 'Ngozi Eze'
        ELSE 'Ibrahim Musa'
    END,
    CASE WHEN n % 3 IN (0,1) THEN '5000000' ELSE '250000' END
FROM Tally400;

INSERT INTO stg.Raw_Customers
SELECT TOP 5 * FROM stg.Raw_Customers WHERE Customer_ID IN ('CUST-0003', 'CUST-0012', 'CUST-0045', 'CUST-0100', 'CUST-0205');

-- C. Populate 10,000 Sales Order Lines + 25 Duplicates
WITH Tally10K AS (
    SELECT TOP 10000 ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) AS n
    FROM sys.all_objects a CROSS JOIN sys.all_objects b
)
INSERT INTO stg.Raw_Sales_Orders
SELECT 
    'LINE-' + RIGHT('000000' + CAST(n AS VARCHAR(10)), 6),
    'ORD-' + RIGHT('00000' + CAST((n + 1) / 2 AS VARCHAR(10)), 5),
    CASE WHEN n % 6 = 0 
         THEN FORMAT(DATEADD(DAY, (n % 690), '2025-01-01'), 'dd/MM/yyyy')
         ELSE FORMAT(DATEADD(DAY, (n % 690), '2025-01-01'), 'yyyy-MM-dd')
    END,
    'CUST-' + RIGHT('0000' + CAST(((n * 7) % 400) + 1 AS VARCHAR(10)), 4),
    'SKU-' + RIGHT('0000' + CAST(((n * 13) % 50) + 1 AS VARCHAR(10)), 4),
    CASE WHEN ((n * 7) % 400) + 1 % 3 IN (0,1) THEN 'B2B Direct' ELSE 'E-Commerce Web' END,
    CASE (n % 5)
        WHEN 0 THEN 'Chinedu Okafor'
        WHEN 1 THEN 'Amina Yusuf'
        WHEN 2 THEN 'Tunde Bakare'
        WHEN 3 THEN 'Ngozi Eze'
        ELSE 'Ibrahim Musa'
    END,
    CASE WHEN n % 500 = 0 THEN '-5'
         WHEN n % 777 = 0 THEN 'NULL'
         ELSE CAST(((n % 25) + 1) AS VARCHAR(20))
    END,
    CAST(CAST(((((n * 13) % 50) + 1) * 12500 + 15000) * 1.32 AS DECIMAL(18,2)) AS VARCHAR(50)),
    CASE WHEN (n % 5) = 3 AND DATEADD(DAY, (n % 690), '2025-01-01') >= '2026-04-01'
         THEN CAST(28 + (n % 8) AS VARCHAR(10)) + '%'
         ELSE CAST((n % 12) AS VARCHAR(10))
    END,
    CASE (n % 4)
        WHEN 0 THEN 'Lagos-Ikeja Hub'
        WHEN 1 THEN 'Abuja-Idu Hub'
        WHEN 2 THEN 'PH-TransAmadi Hub'
        ELSE 'Kano-Sharada Hub'
    END
FROM Tally10K;

INSERT INTO stg.Raw_Sales_Orders
SELECT TOP 25 * FROM stg.Raw_Sales_Orders WHERE Order_Line_ID LIKE 'LINE-0010%';

-- D. Populate Returns Log
INSERT INTO stg.Raw_Returns_Log
SELECT 
    'RET-' + RIGHT('00000' + CAST(ROW_NUMBER() OVER (ORDER BY s.Order_Line_ID) AS VARCHAR(10)), 5),
    s.Order_Line_ID,
    FORMAT(DATEADD(DAY, 12, TRY_CONVERT(DATE, s.Order_Date, 23)), 'yyyy-MM-dd'),
    s.Qty_Ordered,
    CASE 
        WHEN p.Supplier_Name = 'Delta Tech Distributors' THEN 'Defective / DOA Hardware'
        WHEN s.Fulfillment_Hub = 'PH-TransAmadi Hub' THEN 'Damaged in Transit'
        ELSE 'Wrong Item Shipped'
    END,
    CASE WHEN ROW_NUMBER() OVER (ORDER BY s.Order_Line_ID) % 15 = 0
         THEN CAST(CAST(TRY_CAST(s.Qty_Ordered AS INT) * TRY_CAST(s.Unit_Sell_Price AS DECIMAL(18,2)) * 1.25 AS DECIMAL(18,2)) AS VARCHAR(50))
         ELSE CAST(CAST(TRY_CAST(s.Qty_Ordered AS INT) * TRY_CAST(s.Unit_Sell_Price AS DECIMAL(18,2)) AS DECIMAL(18,2)) AS VARCHAR(50))
    END,
    CASE WHEN p.Supplier_Name = 'Delta Tech Distributors' THEN 'No' ELSE 'Yes' END
FROM stg.Raw_Sales_Orders s
JOIN stg.Raw_Products p ON s.SKU_Code = p.SKU_Code
WHERE TRY_CAST(s.Qty_Ordered AS INT) > 0
  AND TRY_CONVERT(DATE, s.Order_Date, 23) IS NOT NULL
  AND (
      (p.Supplier_Name = 'Delta Tech Distributors' AND ABS(CHECKSUM(s.Order_Line_ID)) % 100 < 28)
      OR (ABS(CHECKSUM(s.Order_Line_ID)) % 100 < 6)
  );

-- E. Populate Logistics SLA
WITH DistinctOrders AS (
    SELECT DISTINCT Order_ID, MIN(Order_Date) AS Order_Date, MIN(Fulfillment_Hub) AS Hub
    FROM stg.Raw_Sales_Orders
    WHERE TRY_CONVERT(DATE, Order_Date, 23) IS NOT NULL
    GROUP BY Order_ID
)
INSERT INTO stg.Raw_Logistics_SLA
SELECT 
    'SHP-' + RIGHT('00000' + CAST(ROW_NUMBER() OVER (ORDER BY Order_ID) AS VARCHAR(10)), 5),
    Order_ID,
    CASE (ABS(CHECKSUM(Order_ID)) % 3)
        WHEN 0 THEN 'SwiftHaul Logistics'
        WHEN 1 THEN 'GIG Express'
        ELSE 'RedStar Freight'
    END,
    FORMAT(DATEADD(DAY, 1, TRY_CONVERT(DATE, Order_Date, 23)), 'yyyy-MM-dd'),
    CASE WHEN (ABS(CHECKSUM(Order_ID)) % 3) = 2 
         THEN FORMAT(DATEADD(DAY, 8 + (ABS(CHECKSUM(Order_ID)) % 5), TRY_CONVERT(DATE, Order_Date, 23)), 'yyyy-MM-dd')
         ELSE FORMAT(DATEADD(DAY, 2 + (ABS(CHECKSUM(Order_ID)) % 3), TRY_CONVERT(DATE, Order_Date, 23)), 'yyyy-MM-dd')
    END,
    '3',
    CAST(4500 + (ABS(CHECKSUM(Order_ID)) % 3500) AS VARCHAR(20))
FROM DistinctOrders;
GO