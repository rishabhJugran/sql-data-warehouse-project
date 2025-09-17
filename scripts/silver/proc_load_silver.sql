/*
===============================================================================
Stored Procedure: Load Silver Layer (Bronze -> Silver)
===============================================================================
Script Purpose:
    This stored procedure performs the ETL (Extract, Transform, Load) process to 
    populate the 'silver' schema tables from the 'bronze' schema.
	Actions Performed:
		- Truncates Silver tables.
		- Inserts transformed and cleansed data from Bronze into Silver tables.
		
Parameters:
    None. 
	  This stored procedure does not accept any parameters or return any values.

Usage Example:
    EXEC Silver.load_silver;
===============================================================================
*/

CREATE OR ALTER PROCEDURE silver.load_silver AS
BEGIN
	DECLARE @start_time DATETIME, @end_time DATETIME, @batch_start_time DATETIME, @batch_end_time DATETIME
	BEGIN TRY
		
		SET @start_time = GETDATE()
		-- Inserting Cleaned data into crm_cust_info 
		PRINT '----------------------------------------------';
		PRINT 'Truncating and updating silver.crm_cust_info';
		PRINT '---------------------------------------------';

		TRUNCATE TABLE silver.crm_cust_info;

		INSERT INTO silver.crm_cust_info (cst_id,
			cst_key,
			cst_firstname,
			cst_lastname,
			cst_marital_status,
			cst_gndr,
			cst_create_date
			)

		SELECT 
			cst_id,
			cst_key,
			TRIM(cst_firstname) AS cst_firstname, -- trimming extra spaces - data cleaning
			TRIM(cst_lastname) AS cst_lastname, -- trimming extra spaces - data cleaning
			CASE
				WHEN UPPER(TRIM(cst_marital_status))='S' THEN 'Single'
				WHEN UPPER(TRIM(cst_marital_status))='M' THEN 'Married'
				ELSE 'n/a' -- Data Normalization 
			END AS cst_marital_status,
			CASE
				WHEN UPPER(TRIM(cst_gndr))='F' THEN 'Female'
				WHEN UPPER(TRIM(cst_gndr))='M' THEN 'Male'
				ELSE 'n/a' -- Data Normalization 
			END AS cst_gndr,
			cst_create_date
		FROM (
			SELECT *, ROW_NUMBER() OVER (PARTITION BY cst_id ORDER BY cst_create_date DESC) as rn
			FROM bronze.crm_cust_info
			WHERE cst_id IS NOT NULL) as cleaned_crm_cust_info -- Removing Null values and duplicates from primary key
		WHERE rn=1;
		
		SET @end_time = GETDATE()

		PRINT 'TIME DURATION FOR TABLE LOADING IN silver.crm_cust_info ' + CAST(DATEDIFF(second, @start_time, @end_time) AS NVARCHAR) + ' SECONDS';

		-- Inserting Cleaned data into crm_prd_info

		SET @start_time = GETDATE()

		PRINT '----------------------------------------------';
		PRINT 'Truncating and updating silver.crm_prd_info';
		PRINT '---------------------------------------------';

		TRUNCATE TABLE silver.crm_prd_info;

		INSERT INTO silver.crm_prd_info (prd_id, cat_id, prd_key, prd_nm, prd_cost, prd_line, prd_start_dt, prd_end_dt)
		SELECT 
			prd_id,
			REPLACE(SUBSTRING(prd_key,1,5),'-','_') AS cat_id,
			TRIM(SUBSTRING(prd_key,7,LEN(prd_key))) AS prd_key,
			prd_nm,
			ISNULL(prd_cost, 0) AS prd_cost,
			CASE UPPER(TRIM(prd_line))
				WHEN 'M' THEN 'Mountain'
				WHEN 'R' THEN 'Road'
				WHEN 'S' THEN 'Other Sales'
				WHEN 'T' THEN 'Touring'
				ELSE 'n/a'
			END AS prd_line,
			CAST(prd_start_dt AS DATE) AS prd_start_dt,
			CAST(
				LEAD(prd_start_dt) OVER (PARTITION BY prd_key ORDER BY prd_start_dt) - 1 AS DATE
				) AS prd_end_dt
		FROM bronze.crm_prd_info;
		
		SET @end_time = GETDATE()

		PRINT 'TIME DURATION FOR TABLE LOADING IN silver.crm_prd_info ' + CAST(DATEDIFF(second, @start_time, @end_time) AS NVARCHAR) + ' SECONDS';
		
		-- Inserting Cleaned data into crm_sales_details

		SET @start_time = GETDATE()

		PRINT '----------------------------------------------';
		PRINT 'Truncating and updating silver.crm_sales_details';
		PRINT '---------------------------------------------';

		TRUNCATE TABLE silver.crm_sales_details;

		INSERT INTO silver.crm_sales_details (
			sls_ord_num,
			sls_prd_key,
			sls_cust_id,
			sls_order_dt,
			sls_ship_dt,
			sls_due_dt,
			sls_sales,
			sls_quantity,
			sls_price
		)

		SELECT 
			sls_ord_num,
			sls_prd_key,
			sls_cust_id,
			CASE
				WHEN sls_order_dt = 0 OR LEN(sls_order_dt) != 8 THEN NULL
				ELSE CAST(CAST(sls_order_dt AS VARCHAR) AS DATE)
			END AS sls_order_dt,
			CASE
				WHEN sls_ship_dt = 0 OR LEN(sls_ship_dt) != 8 THEN NULL
				ELSE CAST(CAST(sls_ship_dt AS VARCHAR) AS DATE)
			END AS sls_ship_dt,
			CASE
				WHEN sls_due_dt = 0 OR LEN(sls_due_dt) != 8 THEN NULL
				ELSE CAST(CAST(sls_due_dt AS VARCHAR) AS DATE)
			END AS sls_due_dt,
			CASE
				WHEN (sls_sales IS NULL) OR (sls_sales <= 0) OR (sls_sales != sls_quantity * sls_price) THEN sls_quantity * sls_price
				ELSE sls_sales
			END AS sls_sales,
			sls_quantity,
			CASE
				WHEN (sls_price IS NULL) OR (sls_price <= 0) THEN sls_sales / ISNULL(sls_quantity, 0)
				ELSE sls_price
			END AS sls_price
		FROM
			bronze.crm_sales_details;
		
		SET @end_time = GETDATE()

		PRINT 'TIME DURATION FOR TABLE LOADING IN silver.crm_sales_details ' + CAST(DATEDIFF(second, @start_time, @end_time) AS NVARCHAR) + ' SECONDS';

		-- Inserting Cleaned data to silver.erp_cust_az12
		
		SET @start_time = GETDATE()

		PRINT '----------------------------------------------';
		PRINT 'Truncating and updating silver.erp_cust_az12';
		PRINT '---------------------------------------------';

		TRUNCATE TABLE silver.erp_cust_az12;

		INSERT INTO silver.erp_cust_az12 (
			cid,
			bdate,
			gen
		)

		select
			CASE
				WHEN cid LIKE 'NAS%' THEN SUBSTRING(cid,4,LEN(cid))
				ELSE cid
			END AS cid,
			CASE
				WHEN bdate > GETDATE() THEN NULL
				ELSE bdate
			END AS bdate,
			CASE UPPER(TRIM(gen))
				WHEN 'M' THEN 'Male'
				WHEN'MALE' THEN 'Male'
				WHEN 'F' THEN 'Female'
				WHEN 'FEMALE' THEN 'Female'
				ELSE 'n/a'
			END AS gen
		from bronze.erp_cust_az12;

		SET @end_time = GETDATE()

		PRINT 'TIME DURATION FOR TABLE LOADING IN silver.erp_cust_az12 ' + CAST(DATEDIFF(second, @start_time, @end_time) AS NVARCHAR) + ' SECONDS';


		-- Inserting data into erp_loc_a101

		SET @start_time = GETDATE()
		PRINT '----------------------------------------------';
		PRINT 'Truncating and updating silver.erp_loc_a101';
		PRINT '---------------------------------------------';

		TRUNCATE TABLE silver.erp_loc_a101;

		INSERT INTO silver.erp_loc_a101 (
			cid, cntry
		)
		SELECT
			REPLACE(cid, '-','') AS cid,
			CASE	
				WHEN UPPER(TRIM(cntry)) IN ('US','USA') THEN 'United States'
				WHEN UPPER(TRIM(cntry)) = 'DE' THEN 'Germany'
				WHEN UPPER(TRIM(cntry)) IS NULL OR LEN(TRIM(cntry)) < 1 THEN 'n/a'
				ELSE TRIM(cntry)
			END AS cntry
		FROM
			bronze.erp_loc_a101;

		SET @end_time = GETDATE()

		PRINT 'TIME DURATION FOR TABLE LOADING IN silver.erp_loc_a101 ' + CAST(DATEDIFF(second, @start_time, @end_time) AS NVARCHAR) + ' SECONDS';
		
		-- Inserting data into erp_px_cat_g1v2

		SET @start_time = GETDATE()
		PRINT '----------------------------------------------';
		PRINT 'Truncating and updating silver.erp_px_cat_g1v2';
		PRINT '---------------------------------------------';

		TRUNCATE TABLE silver.erp_px_cat_g1v2;

		INSERT INTO silver.erp_px_cat_g1v2 (
			id,
			cat,
			subcat,
			maintenance
		)

		SELECT
			id,
			cat,
			subcat,
			maintenance
		FROM
			bronze.erp_px_cat_g1v2
		
		SET @end_time = GETDATE()

		PRINT 'TIME DURATION FOR TABLE LOADING IN silver.erp_px_cat_g1v2 ' + CAST(DATEDIFF(second, @start_time, @end_time) AS NVARCHAR) + ' SECONDS';

	END TRY
	BEGIN CATCH
		PRINT 'ERROR OCCURED DURING LOADING SILVER LAYER';
		PRINT 'ERROR MESSAGE :' + ERROR_MESSAGE();
		PRINT 'ERROR NUMBER :' + CAST (ERROR_NUMBER() AS NVARCHAR);
		PRINT 'ERROR STATE :' + CAST (ERROR_STATE() AS NVARCHAR);
	END CATCH
END
