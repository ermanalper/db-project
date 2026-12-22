/* 10_tests.sql - one block per manifest ID. Every block starts with
       PRINT '=== <ID> <object name> ===';
   Deliberate violations MUST be caught:  BEGIN TRY ... END TRY
       BEGIN CATCH PRINT 'EXPECTED ERROR: ' + ERROR_MESSAGE(); END CATCH
   The examples below show the expected shape - replace them with your objects. */
SET NOCOUNT OFF;
GO

/* ---------- Views: first 10 rows + total row count ---------- */
PRINT '=== V1 vw_InvoiceBalance ===';
SELECT TOP (10) * FROM dbo.vw_InvoiceBalance ORDER BY Remaining DESC, InvoiceID;
SELECT COUNT(*) AS TotalRows FROM dbo.vw_InvoiceBalance;
-- check: total remaining equals patient shares minus all payments
SELECT SUM(Remaining) AS ViewRemaining,
	   (SELECT SUM(PatientShare) FROM dbo.InvoiceLine) - (SELECT SUM(Amount) FROM dbo.InvoicePayment) AS DirectRemaining
FROM dbo.vw_InvoiceBalance;
-- window functions: invoices of the patient with the most invoices, in date order
SELECT PatientID, InvoiceID, IssuedAt, Remaining, PatientRunningBalance, DaysSincePreviousInvoice
FROM dbo.vw_InvoiceBalance
WHERE PatientID = (SELECT TOP (1) PatientID FROM dbo.vw_InvoiceBalance
				   GROUP BY PatientID ORDER BY COUNT(*) DESC, PatientID)
ORDER BY IssuedAt, InvoiceID;
GO
PRINT '=== V2 vw_CriticalStock ===';
SELECT TOP (10) * FROM dbo.vw_CriticalStock ORDER BY NeedsOrder DESC, BranchID, ItemID, PriceRank;
SELECT COUNT(*) AS TotalRows FROM dbo.vw_CriticalStock;
-- shopping list: only items that still need an order, cheapest supplier
SELECT Branch, Item, QuantityOnHand, CriticalLevel, Supplier, UnitPrice
FROM dbo.vw_CriticalStock WHERE NeedsOrder = 1 AND PriceRank = 1 ORDER BY BranchID;
GO

PRINT '=== V5 vw_InsurersCoveringAllLabTests ===';
SELECT TOP (10) * FROM dbo.vw_InsurersCoveringAllLabTests ORDER BY CompanyID;
SELECT COUNT(*) AS TotalRows FROM dbo.vw_InsurersCoveringAllLabTests;
-- same answer with counting: covered active lab tests = all active lab tests
SELECT c.CompanyID
FROM dbo.Coverage c
JOIN dbo.LabTest lt  ON lt.ServiceID = c.ServiceID
JOIN dbo.[Service] s ON s.ServiceID = lt.ServiceID AND s.IsActive = 1
WHERE c.CoveragePercent > 0
GROUP BY c.CompanyID
HAVING COUNT(*) = (SELECT COUNT(*) FROM dbo.LabTest lt JOIN dbo.[Service] s
				   ON s.ServiceID = lt.ServiceID AND s.IsActive = 1);
-- the view follows the data: Marmara gets the 4 missing tests, SGK drops one test to 0 %
BEGIN TRAN;
	INSERT INTO dbo.Coverage (CompanyID, ServiceID, CoveragePercent)
	SELECT 2, lt.ServiceID, 50 FROM dbo.LabTest lt
	WHERE NOT EXISTS (SELECT 1 FROM dbo.Coverage c WHERE c.CompanyID = 2 AND c.ServiceID = lt.ServiceID);
	UPDATE dbo.Coverage SET CoveragePercent = 0 WHERE CompanyID = 1 AND ServiceID = 8;
	SELECT CompanyID, Name, LabTestsCovered FROM dbo.vw_InsurersCoveringAllLabTests;   -- Marmara only
ROLLBACK;
GO

/* ---------- Triggers: before -> multi-row statement -> after (+ violation) ---------- */
PRINT '=== T1 tr_Appointment_Audit ===';
BEGIN TRAN;   -- rolled back at the end so later tests see the original data
	DECLARE @LastAudit int = ISNULL((SELECT MAX(AuditID) FROM dbo.AuditLog), 0);
	SELECT AppointmentID, Status, Channel FROM dbo.Appointment WHERE AppointmentID IN (6, 9);   -- before
	UPDATE dbo.Appointment SET Channel = 'reception' WHERE AppointmentID IN (6, 9);              -- 2 rows in one statement
	DELETE FROM dbo.Appointment WHERE AppointmentID = 9;                                         -- 1 delete
	SELECT AuditID, RecordID, Operation, OldValue, NewValue                                      -- after: 3 audit rows
	FROM dbo.AuditLog WHERE AuditID > @LastAudit ORDER BY AuditID;
ROLLBACK;
GO
PRINT '=== T2 tr_Examination_RequiresCheckIn ===';
-- violation: one statement, two rows (appt 9 not checked in, appt 6 no_show) -> whole statement rejected
BEGIN TRY
	INSERT INTO dbo.Examination (StartedAt, Complaint, AppointmentID) VALUES
	('2027-01-06T14:05:00', N'Control visit', 9),
	('2026-12-10T10:05:00', N'Back pain', 6);
END TRY
BEGIN CATCH PRINT 'EXPECTED ERROR: ' + ERROR_MESSAGE(); END CATCH
SELECT COUNT(*) AS ExamsForAppt6And9_Expect0 FROM dbo.Examination WHERE AppointmentID IN (6, 9);
GO
-- valid case: check in appointment 9 first, then the examination is accepted
BEGIN TRAN;
	UPDATE dbo.Appointment SET CheckedInAt = '2027-01-06T13:55:00' WHERE AppointmentID = 9;
	INSERT INTO dbo.Examination (StartedAt, Complaint, AppointmentID)
	VALUES ('2027-01-06T14:05:00', N'Control visit', 9);
	SELECT ExaminationID, StartedAt, AppointmentID FROM dbo.Examination WHERE AppointmentID = 9;  -- 1 row
ROLLBACK;
GO

PRINT '=== T3 tr_InvoicePayment_NotAbovePatientShare ===';
-- before: invoice 2 -> patient share 453.00, paid 253.00, 200.00 left
SELECT (SELECT SUM(PatientShare) FROM dbo.InvoiceLine    WHERE InvoiceID = 2) AS PatientShare,
       (SELECT SUM(Amount)       FROM dbo.InvoicePayment WHERE InvoiceID = 2) AS Paid;
-- violation: each payment fits alone, but together 250 > 200 -> whole statement rejected
BEGIN TRY
	INSERT INTO dbo.InvoicePayment (PaidAt, InvoiceID, Amount, Method) VALUES
	('2026-12-20T10:00:00', 2, 150.00, 'card'),
	('2026-12-20T10:01:00', 2, 100.00, 'cash');
END TRY
BEGIN CATCH PRINT 'EXPECTED ERROR: ' + ERROR_MESSAGE(); END CATCH
SELECT COUNT(*) AS NewPayments_Expect0 FROM dbo.InvoicePayment WHERE InvoiceID = 2 AND PaidAt >= '2026-12-20';
GO
-- valid: exactly the remaining 200.00 in two rows
BEGIN TRAN;
	INSERT INTO dbo.InvoicePayment (PaidAt, InvoiceID, Amount, Method) VALUES
	('2026-12-20T10:00:00', 2, 150.00, 'card'),
	('2026-12-20T10:01:00', 2, 50.00, 'cash');
	SELECT (SELECT SUM(PatientShare) FROM dbo.InvoiceLine    WHERE InvoiceID = 2) AS PatientShare,
	       (SELECT SUM(Amount)       FROM dbo.InvoicePayment WHERE InvoiceID = 2) AS Paid_Expect453;
ROLLBACK;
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


PRINT '=== P5 sp_CompleteStockTransfer ===';
-- valid: branch 1 -> 2, item 2 (branch 2 has it: UPDATE) and item 7 (branch 2 lacks it: INSERT)
BEGIN TRAN;   -- rolled back so later tests see the original stock
	INSERT INTO dbo.StockTransfer (TransferDate, Status, FromBranchID, ToBranchID, InitiatedByStaffID)
	VALUES ('2026-12-22', 'requested', 1, 2, 6);
	DECLARE @T int = SCOPE_IDENTITY();
	INSERT INTO dbo.StockTransferItem (TransferID, ItemID, Quantity) VALUES (@T, 2, 50), (@T, 7, 5);
	SELECT BranchID, ItemID, QuantityOnHand FROM dbo.BranchStock
	WHERE BranchID IN (1, 2) AND ItemID IN (2, 7) ORDER BY ItemID, BranchID;          -- before: 500/80, 15/-
	EXEC dbo.sp_CompleteStockTransfer @TransferID = @T;
	SELECT BranchID, ItemID, QuantityOnHand FROM dbo.BranchStock
	WHERE BranchID IN (1, 2) AND ItemID IN (2, 7) ORDER BY ItemID, BranchID;          -- after: 450/130, 10/5
	SELECT TransferID, Status FROM dbo.StockTransfer WHERE TransferID = @T;          -- received
ROLLBACK;
GO
-- error: transfer 1 is already received
BEGIN TRY EXEC dbo.sp_CompleteStockTransfer @TransferID = 1; END TRY
BEGIN CATCH PRINT 'EXPECTED ERROR: ' + ERROR_MESSAGE(); END CATCH
GO
-- error: item 7 has only 15 in branch 1 -> nothing moves, not even item 2
INSERT INTO dbo.StockTransfer (TransferDate, Status, FromBranchID, ToBranchID, InitiatedByStaffID)
VALUES ('2026-12-22', 'requested', 1, 2, 6);
DECLARE @T int = SCOPE_IDENTITY();
INSERT INTO dbo.StockTransferItem (TransferID, ItemID, Quantity) VALUES (@T, 2, 10), (@T, 7, 100);
BEGIN TRY EXEC dbo.sp_CompleteStockTransfer @TransferID = @T; END TRY
BEGIN CATCH PRINT 'EXPECTED ERROR: ' + ERROR_MESSAGE(); END CATCH
SELECT BranchID, ItemID, QuantityOnHand FROM dbo.BranchStock
WHERE BranchID IN (1, 2) AND ItemID IN (2, 7) ORDER BY ItemID, BranchID;              -- unchanged: 500/80, 15
SELECT TransferID, Status FROM dbo.StockTransfer WHERE TransferID = @T;              -- still requested
DELETE FROM dbo.StockTransfer WHERE TransferID = @T;                                 -- clean up (items cascade)
GO


PRINT '=== P6 sp_MarkNoShows ===';
BEGIN TRAN;   -- rolled back so later tests see the original data
	DECLARE @LastAudit int = ISNULL((SELECT MAX(AuditID) FROM dbo.AuditLog), 0);
	-- three appointments today, check time is 12:00 with 30 min grace
	INSERT INTO dbo.Appointment (AppointmentStart, Status, BookedAt, Channel, CheckedInAt, PatientID, ScheduleID) VALUES
	('2026-12-22T09:00:00', 'scheduled', '2026-12-15T10:00:00', 'online', NULL,                  1, 1),  -- missed  -> no_show
	('2026-12-22T09:30:00', 'scheduled', '2026-12-15T10:00:00', 'online', '2026-12-22T09:20:00', 1, 1),  -- came    -> stays
	('2026-12-22T11:45:00', 'scheduled', '2026-12-15T10:00:00', 'online', NULL,                  1, 1);  -- in grace-> stays
	DECLARE @Count int;
	EXEC dbo.sp_MarkNoShows @AsOf = '2026-12-22T12:00:00', @GraceMinutes = 30, @MarkedCount = @Count OUTPUT;
	SELECT @Count AS Marked_Expect1;
	SELECT AppointmentID, AppointmentStart, Status, CheckedInAt FROM dbo.Appointment
	WHERE AppointmentStart >= '2026-12-22' AND AppointmentStart < '2026-12-23' ORDER BY AppointmentStart;
	-- T1 wrote the change to the audit log
	SELECT RecordID, Operation, JSON_VALUE(OldValue, '$.Status') AS OldStatus, JSON_VALUE(NewValue, '$.Status') AS NewStatus
	FROM dbo.AuditLog WHERE AuditID > @LastAudit;
	-- running it again marks nothing (idempotent)
	EXEC dbo.sp_MarkNoShows @AsOf = '2026-12-22T12:00:00', @MarkedCount = @Count OUTPUT;
	SELECT @Count AS SecondRun_Expect0;
ROLLBACK;
GO
-- error: negative grace period
BEGIN TRY EXEC dbo.sp_MarkNoShows @GraceMinutes = -5; END TRY
BEGIN CATCH PRINT 'EXPECTED ERROR: ' + ERROR_MESSAGE(); END CATCH
GO


PRINT '=== P7 sp_SearchAppointments ===';
DECLARE @Total int;
-- no filter, newest first, page 1 and page 2 of size 4 (page 2 continues page 1)
EXEC dbo.sp_SearchAppointments @SortBy = 'date', @SortDir = 'DESC', @PageNumber = 1, @PageSize = 4, @TotalRows = @Total OUTPUT;
SELECT @Total AS TotalRows;
EXEC dbo.sp_SearchAppointments @SortBy = 'date', @SortDir = 'DESC', @PageNumber = 2, @PageSize = 4;
-- combined filters: branch 1, completed, sorted by patient
EXEC dbo.sp_SearchAppointments @BranchID = 1, @Status = 'completed', @SortBy = 'patient', @TotalRows = @Total OUTPUT;
SELECT @Total AS Branch1Completed;
-- name prefix
EXEC dbo.sp_SearchAppointments @PatientName = N'Al';
-- injection attempt is only a search value: 0 rows, table still exists
EXEC dbo.sp_SearchAppointments @PatientName = N'x''; DROP TABLE dbo.AuditLog; --', @TotalRows = @Total OUTPUT;
SELECT @Total AS Injection_Expect0, CASE WHEN OBJECT_ID('dbo.AuditLog') IS NOT NULL THEN 'yes' END AS AuditLogStillExists;
-- error: sort key outside the whitelist
BEGIN TRY EXEC dbo.sp_SearchAppointments @SortBy = 'AppointmentID; DROP TABLE dbo.Patient'; END TRY
BEGIN CATCH PRINT 'EXPECTED ERROR: ' + ERROR_MESSAGE(); END CATCH
GO


PRINT '=== P8 sp_DoctorUtilization ===';
-- two weeks of test data, all branches
EXEC dbo.sp_DoctorUtilization @FromDate = '2026-11-30', @ToDate = '2026-12-13';
-- same range, one branch only
EXEC dbo.sp_DoctorUtilization @FromDate = '2026-11-30', @ToDate = '2026-12-13', @BranchID = 1;
-- weekday check: 2026-11-30 must be 1 (Monday) whatever DATEFIRST is
SET DATEFIRST 7;
SELECT DATEDIFF(day, '19000101', CAST('2026-11-30' AS date)) % 7 + 1 AS Monday_Expect1,
	   DATEPART(weekday, CAST('2026-11-30' AS date)) AS DatepartGives2;
SET DATEFIRST 1;
-- error: reversed range
BEGIN TRY EXEC dbo.sp_DoctorUtilization @FromDate = '2026-12-31', @ToDate = '2026-12-01'; END TRY
BEGIN CATCH PRINT 'EXPECTED ERROR: ' + ERROR_MESSAGE(); END CATCH
GO


PRINT '=== P11 sp_SupplierPerformance ===';
-- all orders: draft and cancelled orders are ignored
EXEC dbo.sp_SupplierPerformance;
-- November orders only
EXEC dbo.sp_SupplierPerformance @FromDate = '2026-11-01', @ToDate = '2026-11-30';
-- error: reversed range
BEGIN TRY EXEC dbo.sp_SupplierPerformance @FromDate = '2026-12-31', @ToDate = '2026-01-01'; END TRY
BEGIN CATCH PRINT 'EXPECTED ERROR: ' + ERROR_MESSAGE(); END CATCH
GO


PRINT '=== P12 sp_DeviceAndProcedureReport ===';
-- 21 days; device 5 is under maintenance since 2026-12-14 (not finished) -> 7 down days
EXEC dbo.sp_DeviceAndProcedureReport @FromDate = '2026-11-30', @ToDate = '2026-12-20';
-- error: missing range
BEGIN TRY EXEC dbo.sp_DeviceAndProcedureReport @FromDate = NULL, @ToDate = '2026-12-20'; END TRY
BEGIN CATCH PRINT 'EXPECTED ERROR: ' + ERROR_MESSAGE(); END CATCH
GO

/* ---------- Functions ---------- */

/* ---------- F1: age in full years ---------- */
PRINT '=== F1 fn_Age ===';
SELECT
	dbo.fn_Age('2000-12-31', '2001-01-01') AS OneDayOld_Expect0,      -- DATEDIFF alone would give 1
	dbo.fn_Age('2000-06-15', '2026-06-14') AS DayBeforeBirthday_Expect25,
	dbo.fn_Age('2000-06-15', '2026-06-15') AS OnBirthday_Expect26,
	dbo.fn_Age('2008-02-29', '2026-02-28') AS LeapDayBorn_Expect18,
	dbo.fn_Age(NULL, '2026-01-01')         AS NullInput_ExpectNull;
-- used in V6: patients with their age
SELECT TOP (5) PatientID, FirstName, BirthDate, Age FROM dbo.vw_PatientsWoIdNo ORDER BY PatientID;
GO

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
PRINT '=== I1 IX_Appointment_ScheduleID_Start ===';
-- booked slots of schedule 1 on 2026-12-07; I2 is also off so that it cannot replace I1
ALTER INDEX IX_Appointment_ScheduleID_Start ON dbo.Appointment DISABLE;
ALTER INDEX IX_Appointment_Start_Covering ON dbo.Appointment DISABLE;
SET STATISTICS IO ON;
SELECT AppointmentID, AppointmentStart FROM dbo.Appointment
WHERE ScheduleID = 1 AND AppointmentStart >= '2026-12-07' AND AppointmentStart < '2026-12-08';   -- before
SET STATISTICS IO OFF;
ALTER INDEX IX_Appointment_ScheduleID_Start ON dbo.Appointment REBUILD;
ALTER INDEX IX_Appointment_Start_Covering ON dbo.Appointment REBUILD;
SET STATISTICS IO ON;
SELECT AppointmentID, AppointmentStart FROM dbo.Appointment
WHERE ScheduleID = 1 AND AppointmentStart >= '2026-12-07' AND AppointmentStart < '2026-12-08';   -- after
SET STATISTICS IO OFF;
GO
PRINT '=== I2 IX_Appointment_Start_Covering ===';
-- December appointments with status, patient and schedule (all columns come from the index)
ALTER INDEX IX_Appointment_Start_Covering ON dbo.Appointment DISABLE;
SET STATISTICS IO ON;
SELECT AppointmentStart, Status, PatientID, ScheduleID FROM dbo.Appointment
WHERE AppointmentStart >= '2026-12-01' AND AppointmentStart < '2026-12-08';   -- before
SET STATISTICS IO OFF;
ALTER INDEX IX_Appointment_Start_Covering ON dbo.Appointment REBUILD;
SET STATISTICS IO ON;
SELECT AppointmentStart, Status, PatientID, ScheduleID FROM dbo.Appointment
WHERE AppointmentStart >= '2026-12-01' AND AppointmentStart < '2026-12-08';   -- after
SET STATISTICS IO OFF;
GO
PRINT '=== I4 IX_InvoicePayment_InvoiceID ===';
-- what T3 computes for an invoice on every payment insert
ALTER INDEX IX_InvoicePayment_InvoiceID ON dbo.InvoicePayment DISABLE;
SET STATISTICS IO ON;
SELECT SUM(Amount) AS Paid FROM dbo.InvoicePayment WHERE InvoiceID = 2;   -- before
SET STATISTICS IO OFF;
ALTER INDEX IX_InvoicePayment_InvoiceID ON dbo.InvoicePayment REBUILD;
SET STATISTICS IO ON;
SELECT SUM(Amount) AS Paid FROM dbo.InvoicePayment WHERE InvoiceID = 2;   -- after
SET STATISTICS IO OFF;
GO

/* ---------- Security: one allowed + one denied action per role ---------- */
PRINT '=== R1 Role_Staff ===';
-- EXECUTE AS USER = 'staff_user';
--     EXEC dbo.sp_Example ...;                                -- allowed
--     BEGIN TRY DELETE FROM dbo.Example WHERE ExampleID = 1; END TRY
--     BEGIN CATCH PRINT 'EXPECTED ERROR: ' + ERROR_MESSAGE(); END CATCH
-- REVERT;
GO
