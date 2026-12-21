/* 10_tests.sql - one block per manifest ID. Every block starts with
       PRINT '=== <ID> <object name> ===';
   Deliberate violations MUST be caught:  BEGIN TRY ... END TRY
       BEGIN CATCH PRINT 'EXPECTED ERROR: ' + ERROR_MESSAGE(); END CATCH
   The examples below show the expected shape - replace them with your objects. */
SET NOCOUNT OFF;
GO

/* ---------- Views: first 10 rows + total row count ---------- */
PRINT '=== V1 vw_Example ===';
-- SELECT TOP (10) * FROM dbo.vw_Example ORDER BY ...;
-- SELECT COUNT(*) AS TotalRows FROM dbo.vw_Example;
GO

/* ---------- Triggers: before -> multi-row statement -> after (+ violation) ---------- */
PRINT '=== T1 trg_Example_Audit ===';
-- SELECT COUNT(*) AS AuditRowsBefore FROM dbo.AuditLog;
-- UPDATE dbo.Example SET Price = Price * 1.10 WHERE CategoryID = 3;   -- several rows
-- SELECT TOP (10) * FROM dbo.AuditLog ORDER BY AuditID DESC;
GO
PRINT '=== T2 trg_Example_Rule ===';
-- BEGIN TRY
--     INSERT INTO dbo.Example (...) VALUES (...), (...);   -- violates BR-07
-- END TRY
-- BEGIN CATCH PRINT 'EXPECTED ERROR: ' + ERROR_MESSAGE(); END CATCH
GO

/* ---------- Procedures: before -> EXEC -> after; failing call shows rollback ---------- */
PRINT '=== P1 sp_Example ===';
-- SELECT ... ;                                   -- state before
-- EXEC dbo.sp_Example @CustomerID = 12, @Qty = 3;
-- SELECT ... ;                                   -- state after
-- BEGIN TRY EXEC dbo.sp_Example @CustomerID = 12, @Qty = 9999; END TRY
-- BEGIN CATCH PRINT 'EXPECTED ERROR: ' + ERROR_MESSAGE(); END CATCH
-- SELECT ... ;                                   -- unchanged = rolled back
GO

/* ---------- Functions ---------- */
/* ---------- F2: patient history with abnormal-result flag ---------- */
PRINT '=== F2 fn_PatientHistory ===';
-- full history of patient 1 (examination, diagnoses, prescriptions, labs, invoice)
SELECT * FROM dbo.fn_PatientHistory(1) ORDER BY RecordDate, RecordType;
-- only abnormal lab results (expected: cholesterol 232 -> HIGH)
SELECT RecordDate, Title, Detail, Flag FROM dbo.fn_PatientHistory(1) WHERE Flag IS NOT NULL;
-- patient with a LOW result (patient 3, hemoglobin 10.9)
SELECT RecordDate, Title, Detail, Flag FROM dbo.fn_PatientHistory(3) WHERE RecordType = 'lab result';
GO

/* ---------- Indexes: STATISTICS IO before / after ---------- */
PRINT '=== I2 IX_Example_Covering ===';
-- ALTER INDEX IX_Example_Covering ON dbo.Example DISABLE;
-- SET STATISTICS IO ON;
-- SELECT ... benchmark query ...;      -- before
-- SET STATISTICS IO OFF;
-- ALTER INDEX IX_Example_Covering ON dbo.Example REBUILD;
-- SET STATISTICS IO ON;
-- SELECT ... same benchmark query ...; -- after
-- SET STATISTICS IO OFF;
GO

/* ---------- Security: one allowed + one denied action per role ---------- */
PRINT '=== R1 Role_Staff ===';
-- EXECUTE AS USER = 'staff_user';
--     EXEC dbo.sp_Example ...;                                -- allowed
--     BEGIN TRY DELETE FROM dbo.Example WHERE ExampleID = 1; END TRY
--     BEGIN CATCH PRINT 'EXPECTED ERROR: ' + ERROR_MESSAGE(); END CATCH
-- REVERT;
GO
