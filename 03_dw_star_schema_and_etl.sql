USE RetailLeakage_DW;
GO

CREATE OR ALTER PROCEDURE dw.usp_Run_Full_ETL
AS
BEGIN
    SET NOCOUNT ON;
    BEGIN TRY
        BEGIN TRANSACTION;

        DELETE FROM dw.Fact_Returns;
        DELETE FROM dw.Fact_Logistics;
        DELETE FROM dw.Fact_Sales;
        DELETE FROM dw.Dim_Products;
        DELETE FROM dw.Dim_Customers;
        TRUNCATE TABLE dw.ETL_Quarantine_Log;

        -- 1. Load Dim_Products Safely
        WITH DedupProducts AS (
            SELECT *, ROW_NUMBER() OVER (PARTITION BY TRIM(SKU_Code) ORDER BY SKU_Code) AS rn
            FROM stg.Raw_Products
        )
        INSERT INTO dw.Dim_Products (SKU_Code, Product_Name, Category, Supplier_Name, Unit_Cost_NGN, List_Price_NGN, Max_Allowed_Disc)
        SELECT 
            TRIM(SKU_Code), 
            TRIM(Product_Name),
            UPPER(LEFT(TRIM(Category), 1)) + LOWER(SUBSTRING(TRIM(Category), 2, LEN(TRIM(Category)))),
            TRIM(Supplier_Name),
            ISNULL(TRY_CAST(REPLACE(REPLACE(REPLACE(TRIM(Unit_Cost_NGN), 'NGN', ''), N'₦', ''), ',', '') AS DECIMAL(18,2)), 0.00),
            ISNULL(TRY_CAST(REPLACE(REPLACE(REPLACE(TRIM(List_Price_NGN), 'NGN', ''), N'₦', ''), ',', '') AS DECIMAL(18,2)), 0.00),
            ISNULL(CASE WHEN Max_Allowed_Disc LIKE '%\%%' ESCAPE '\' 
                 THEN TRY_CAST(REPLACE(TRIM(Max_Allowed_Disc), '%', '') AS DECIMAL(10,4)) / 100.0
                 ELSE TRY_CAST(TRIM(Max_Allowed_Disc) AS DECIMAL(10,4))
            END, 0.0000)
        FROM DedupProducts WHERE rn = 1;

        -- 2. Load Dim_Customers Safely
        WITH DedupCustomers AS (
            SELECT *, ROW_NUMBER() OVER (PARTITION BY TRIM(Customer_ID) ORDER BY Customer_ID) AS rn
            FROM stg.Raw_Customers
        )
        INSERT INTO dw.Dim_Customers (Customer_ID, Customer_Name, Segment, City, Account_Manager, Credit_Limit_NGN)
        SELECT 
            TRIM(Customer_ID), 
            TRIM(Customer_Name), 
            TRIM(Segment),
            CASE WHEN LOWER(TRIM(City)) LIKE 'lagos%' THEN 'Lagos'
                 WHEN LOWER(TRIM(City)) LIKE 'abuja%' THEN 'Abuja'
                 ELSE TRIM(City)
            END,
            TRIM(Account_Manager), 
            ISNULL(TRY_CAST(REPLACE(TRIM(Credit_Limit), ',', '') AS DECIMAL(18,2)), 0.00)
        FROM DedupCustomers WHERE rn = 1;

        -- 3. Quarantine Invalid Sales Rows
        INSERT INTO dw.ETL_Quarantine_Log (SourceTable, RecordIdentifier, RejectReason, RawPayload)
        SELECT 
            'stg.Raw_Sales_Orders', 
            Order_Line_ID,
            CASE WHEN TRY_CAST(Qty_Ordered AS INT) IS NULL THEN 'Non-numeric Quantity (' + ISNULL(Qty_Ordered, 'NULL') + ')'
                 WHEN TRY_CAST(Qty_Ordered AS INT) <= 0 THEN 'Zero or Negative Quantity (' + Qty_Ordered + ')'
                 ELSE 'Invalid Date or Price'
            END,
            CONCAT('Order:', Order_ID, ' | Date:', Order_Date, ' | Qty:', Qty_Ordered, ' | Price:', Unit_Sell_Price)
        FROM stg.Raw_Sales_Orders
        WHERE TRY_CAST(Qty_Ordered AS INT) IS NULL 
           OR TRY_CAST(Qty_Ordered AS INT) <= 0
           OR COALESCE(TRY_CONVERT(DATE, TRIM(Order_Date), 23), TRY_CONVERT(DATE, TRIM(Order_Date), 103)) IS NULL;

        -- 4. Load Fact_Sales Safely
        WITH DedupSales AS (
            SELECT *, ROW_NUMBER() OVER (PARTITION BY TRIM(Order_Line_ID) ORDER BY Order_Line_ID) AS rn
            FROM stg.Raw_Sales_Orders
            WHERE TRY_CAST(Qty_Ordered AS INT) > 0
              AND COALESCE(TRY_CONVERT(DATE, TRIM(Order_Date), 23), TRY_CONVERT(DATE, TRIM(Order_Date), 103)) IS NOT NULL
        ),
        EnrichedSales AS (
            SELECT 
                TRIM(s.Order_Line_ID) AS Order_Line_ID, 
                TRIM(s.Order_ID) AS Order_ID,
                CAST(FORMAT(COALESCE(TRY_CONVERT(DATE, TRIM(s.Order_Date), 23), TRY_CONVERT(DATE, TRIM(s.Order_Date), 103)), 'yyyyMMdd') AS INT) AS OrderDateKey,
                c.CustomerKey, 
                p.ProductKey, 
                TRIM(s.Channel) AS Channel, 
                TRIM(s.Sales_Rep) AS Sales_Rep,
                TRIM(s.Fulfillment_Hub) AS Fulfillment_Hub, 
                CAST(s.Qty_Ordered AS INT) AS Qty_Ordered,
                ISNULL(TRY_CAST(REPLACE(REPLACE(REPLACE(TRIM(s.Unit_Sell_Price), 'NGN', ''), N'₦', ''), ',', '') AS DECIMAL(18,2)), 0.00) AS Unit_Sell_Price_NGN, 
                p.Unit_Cost_NGN,
                ISNULL(TRY_CAST(REPLACE(TRIM(s.Discount_Pct), '%', '') AS DECIMAL(10,4)), 0) / 100.0 AS Applied_Discount_Pct,
                p.Max_Allowed_Disc AS Max_Allowed_Disc_Pct
            FROM DedupSales s
            JOIN dw.Dim_Customers c ON TRIM(s.Customer_ID) = c.Customer_ID
            JOIN dw.Dim_Products p  ON TRIM(s.SKU_Code) = p.SKU_Code
            WHERE s.rn = 1
        )
        INSERT INTO dw.Fact_Sales (
            Order_Line_ID, Order_ID, OrderDateKey, CustomerKey, ProductKey,
            Channel, Sales_Rep, Fulfillment_Hub, Qty_Ordered, Unit_Sell_Price_NGN,
            Unit_Cost_NGN, Applied_Discount_Pct, Max_Allowed_Disc_Pct,
            Gross_Revenue_NGN, Discount_Amount_NGN, Net_Revenue_NGN,
            Total_COGS_NGN, Gross_Profit_NGN, Is_Discount_Violation, Discount_Leakage_NGN
        )
        SELECT 
            Order_Line_ID, Order_ID, OrderDateKey, CustomerKey, ProductKey,
            Channel, Sales_Rep, Fulfillment_Hub, Qty_Ordered, Unit_Sell_Price_NGN,
            Unit_Cost_NGN, Applied_Discount_Pct, Max_Allowed_Disc_Pct,
            (Qty_Ordered * Unit_Sell_Price_NGN),
            (Qty_Ordered * Unit_Sell_Price_NGN * Applied_Discount_Pct),
            (Qty_Ordered * Unit_Sell_Price_NGN * (1 - Applied_Discount_Pct)),
            (Qty_Ordered * Unit_Cost_NGN),
            (Qty_Ordered * Unit_Sell_Price_NGN * (1 - Applied_Discount_Pct)) - (Qty_Ordered * Unit_Cost_NGN),
            CASE WHEN Applied_Discount_Pct > Max_Allowed_Disc_Pct THEN 1 ELSE 0 END,
            CASE WHEN Applied_Discount_Pct > Max_Allowed_Disc_Pct 
                 THEN (Qty_Ordered * Unit_Sell_Price_NGN) * (Applied_Discount_Pct - Max_Allowed_Disc_Pct)
                 ELSE 0 END
        FROM EnrichedSales;

        -- 5. Load Fact_Returns Safely
        INSERT INTO dw.Fact_Returns (
            Return_ID, Order_Line_ID, SalesKey, ReturnDateKey, ProductKey, CustomerKey,
            Qty_Returned, Return_Reason, Is_Restockable, Refund_Amount_NGN,
            Over_Refund_Leakage_NGN, Inventory_WriteOff_NGN
        )
        SELECT 
            TRIM(r.Return_ID), TRIM(r.Order_Line_ID), fs.SalesKey,
            CAST(FORMAT(TRY_CONVERT(DATE, TRIM(r.Return_Date), 23), 'yyyyMMdd') AS INT),
            fs.ProductKey, fs.CustomerKey, CAST(r.Qty_Returned AS INT), TRIM(r.Return_Reason),
            CASE WHEN TRIM(r.Restockable_Flg) = 'Yes' THEN 1 ELSE 0 END,
            ISNULL(TRY_CAST(REPLACE(REPLACE(REPLACE(TRIM(r.Refund_Amount), 'NGN', ''), N'₦', ''), ',', '') AS DECIMAL(18,2)), 0.00),
            CASE WHEN ISNULL(TRY_CAST(REPLACE(REPLACE(REPLACE(TRIM(r.Refund_Amount), 'NGN', ''), N'₦', ''), ',', '') AS DECIMAL(18,2)), 0.00) > fs.Net_Revenue_NGN
                 THEN ISNULL(TRY_CAST(REPLACE(REPLACE(REPLACE(TRIM(r.Refund_Amount), 'NGN', ''), N'₦', ''), ',', '') AS DECIMAL(18,2)), 0.00) - fs.Net_Revenue_NGN ELSE 0 END,
            CASE WHEN TRIM(r.Restockable_Flg) = 'No' THEN fs.Total_COGS_NGN ELSE 0 END
        FROM stg.Raw_Returns_Log r
        JOIN dw.Fact_Sales fs ON TRIM(r.Order_Line_ID) = fs.Order_Line_ID;

        -- 6. Load Fact_Logistics Safely
        INSERT INTO dw.Fact_Logistics (
            Shipment_ID, Order_ID, DispatchDateKey, DeliveryDateKey,
            Courier_Partner, Promised_Days, Actual_Transit_Days,
            SLA_Variance_Days, Is_SLA_Breach, Shipping_Fee_NGN
        )
        SELECT 
            TRIM(Shipment_ID), TRIM(Order_ID),
            CAST(FORMAT(CAST(Dispatched_Date AS DATE), 'yyyyMMdd') AS INT),
            CAST(FORMAT(CAST(Delivered_Date AS DATE), 'yyyyMMdd') AS INT),
            TRIM(Courier_Partner), CAST(Promised_Days AS INT),
            DATEDIFF(DAY, CAST(Dispatched_Date AS DATE), CAST(Delivered_Date AS DATE)),
            DATEDIFF(DAY, CAST(Dispatched_Date AS DATE), CAST(Delivered_Date AS DATE)) - CAST(Promised_Days AS INT),
            CASE WHEN DATEDIFF(DAY, CAST(Dispatched_Date AS DATE), CAST(Delivered_Date AS DATE)) > CAST(Promised_Days AS INT)
                 THEN 1 ELSE 0 END,
            ISNULL(TRY_CAST(REPLACE(REPLACE(REPLACE(TRIM(Shipping_Fee), 'NGN', ''), N'₦', ''), ',', '') AS DECIMAL(18,2)), 0.00)
        FROM stg.Raw_Logistics_SLA;

        COMMIT TRANSACTION;
        PRINT 'ETL Pipeline Executed Successfully!';
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END;
GO

-- Execute ETL
EXEC dw.usp_Run_Full_ETL;
GO