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
