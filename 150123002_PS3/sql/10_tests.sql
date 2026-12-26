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

PRINT '=== V3 vw_MonthlyIncome ===';
SELECT TOP (10) * FROM dbo.vw_MonthlyIncome ORDER BY [Month], Branch, Specialty;
SELECT COUNT(*) AS TotalRows FROM dbo.vw_MonthlyIncome;
-- ROLLUP rows: total of every month and the grand total
SELECT [Month], Invoices, Revenue, InsurerPart, PatientPart
FROM dbo.vw_MonthlyIncome WHERE Branch = N'All branches' ORDER BY [Month];
-- check: the grand total equals the sum of all invoice lines
SELECT Revenue AS ViewTotal, (SELECT SUM(Quantity * UnitPrice) FROM dbo.InvoiceLine) AS DirectTotal
FROM dbo.vw_MonthlyIncome WHERE [Month] = 'TOTAL';
GO

PRINT '=== V4 vw_InvoiceTotals ===';
SELECT TOP (10) * FROM dbo.vw_InvoiceTotals ORDER BY InvoiceID;
SELECT COUNT(*) AS TotalRows FROM dbo.vw_InvoiceTotals;
-- the view is stored: it has a unique clustered index
SELECT name, type_desc, is_unique FROM sys.indexes WHERE object_id = OBJECT_ID('dbo.vw_InvoiceTotals');
-- check: stored totals equal the totals calculated from the lines
SELECT COUNT(*) AS WrongTotals_Expect0
FROM dbo.vw_InvoiceTotals v WITH (NOEXPAND)
JOIN (SELECT InvoiceID, SUM(Quantity * UnitPrice) AS Total, SUM(PatientShare) AS PatientTotal
	  FROM dbo.InvoiceLine GROUP BY InvoiceID) d ON d.InvoiceID = v.InvoiceID
WHERE v.Total <> d.Total OR v.PatientTotal <> d.PatientTotal;
-- SQL Server updates the stored totals when a line is added
BEGIN TRAN;
	SELECT InvoiceID, LineCount, Total FROM dbo.vw_InvoiceTotals WITH (NOEXPAND) WHERE InvoiceID = 5;   -- before
	INSERT INTO dbo.InvoiceLine (InvoiceID, ServiceID, Quantity, UnitPrice, InsurerShare) VALUES (5, 4, 2, 150.00, 0);
	SELECT InvoiceID, LineCount, Total FROM dbo.vw_InvoiceTotals WITH (NOEXPAND) WHERE InvoiceID = 5;   -- after: +1 line, +300.00
ROLLBACK;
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

PRINT '=== V6 vw_PatientsWoIdNo ===';
SELECT TOP (10) * FROM dbo.vw_PatientsWoIdNo ORDER BY PatientID;
SELECT COUNT(*) AS TotalRows FROM dbo.vw_PatientsWoIdNo;
-- check: no real identity number is visible
SELECT COUNT(*) AS UnmaskedIds_Expect0
FROM dbo.vw_PatientsWoIdNo v
JOIN dbo.Patient p ON p.PatientID = v.PatientID
WHERE v.IdentityNo = p.IdentityNo OR v.IdentityNo NOT LIKE '%******%';
GO

PRINT '=== V7 vw_RescheduledAppointmentsChain ===';
SELECT TOP (10) * FROM dbo.vw_RescheduledAppointmentsChain ORDER BY FirstAppointmentID, Level;
SELECT COUNT(*) AS TotalRows FROM dbo.vw_RescheduledAppointmentsChain;
-- longest chain: 7 > 8 > 9
SELECT TOP (1) Path, Level FROM dbo.vw_RescheduledAppointmentsChain ORDER BY Level DESC, AppointmentID;
-- check: every rescheduled appointment is in the view (Level 0 = first appointment of a chain)
SELECT (SELECT COUNT(*) FROM dbo.vw_RescheduledAppointmentsChain WHERE Level > 0) AS ViewRescheduled,
	   (SELECT COUNT(*) FROM dbo.Appointment WHERE RescheduledFromID IS NOT NULL) AS DirectRescheduled;
GO

PRINT '=== V8 vw_BranchAppointmentsSummary ===';
SELECT TOP (10) * FROM dbo.vw_BranchAppointmentsSummary ORDER BY NoShowPercentage DESC, BranchID;
SELECT COUNT(*) AS TotalRows FROM dbo.vw_BranchAppointmentsSummary;
-- check: the four status columns add up to all appointments
SELECT SUM(Scheduled + Completed + Cancelled + NoShow) AS ViewAppointments,
	   (SELECT COUNT(*) FROM dbo.Appointment) AS DirectAppointments
FROM dbo.vw_BranchAppointmentsSummary;
GO

PRINT '=== V9 vw_PurchaseOrderTotals ===';
SELECT TOP (10) * FROM dbo.vw_PurchaseOrderTotals ORDER BY PurchaseOrderID;
SELECT COUNT(*) AS TotalRows FROM dbo.vw_PurchaseOrderTotals;
-- check: every order is in the view and the grand totals are equal
SELECT (SELECT COUNT(*) FROM dbo.PurchaseOrder) AS Orders,
	   (SELECT SUM(TotalAmount) FROM dbo.vw_PurchaseOrderTotals) AS ViewTotal,
	   (SELECT SUM(OrderedQty * UnitPrice) FROM dbo.PurchaseOrderLine) AS DirectTotal;
GO

PRINT '=== V10 vw_AppointmentDetails ===';
SELECT TOP (10) * FROM dbo.vw_AppointmentDetails ORDER BY AppointmentID;
SELECT COUNT(*) AS TotalRows FROM dbo.vw_AppointmentDetails;
-- check: the joins lose or repeat no appointment
SELECT (SELECT COUNT(*) FROM dbo.vw_AppointmentDetails) AS ViewRows,
	   (SELECT COUNT(DISTINCT AppointmentID) FROM dbo.vw_AppointmentDetails) AS ViewAppointments,
	   (SELECT COUNT(*) FROM dbo.Appointment) AS DirectAppointments;
GO

PRINT '=== V11 vw_DoctorPatients ===';
SELECT TOP (10) * FROM dbo.vw_DoctorPatients ORDER BY DoctorID, PatientID;
SELECT COUNT(*) AS TotalRows FROM dbo.vw_DoctorPatients;
-- check: every doctor-patient pair appears once, whatever the number of appointments
SELECT (SELECT COUNT(*) FROM dbo.vw_DoctorPatients) AS ViewPairs,
	   (SELECT COUNT(*) FROM (SELECT ds.StaffID, a.PatientID
							  FROM dbo.Appointment a JOIN dbo.DoctorSchedule ds ON ds.ScheduleID = a.ScheduleID
							  WHERE a.Status <> 'cancelled' GROUP BY ds.StaffID, a.PatientID) x) AS DirectPairs;
-- a patient whose appointments with doctor 1 are all cancelled is not a patient of doctor 1 any more
BEGIN TRAN;
	DECLARE @PatientID int = (SELECT MIN(PatientID) FROM dbo.vw_DoctorPatients WHERE DoctorID = 1);
	SELECT COUNT(*) AS Before_Expect1 FROM dbo.vw_DoctorPatients WHERE DoctorID = 1 AND PatientID = @PatientID;
	UPDATE a SET Status = 'cancelled', CancelledAt = SYSDATETIME(), CancelReason = 'clinic_request'
	FROM dbo.Appointment a JOIN dbo.DoctorSchedule ds ON ds.ScheduleID = a.ScheduleID
	WHERE ds.StaffID = 1 AND a.PatientID = @PatientID AND a.Status <> 'cancelled';
	SELECT COUNT(*) AS After_Expect0 FROM dbo.vw_DoctorPatients WHERE DoctorID = 1 AND PatientID = @PatientID;
ROLLBACK;
GO

PRINT '=== V12 vw_StaffList ===';
SELECT TOP (10) * FROM dbo.vw_StaffList ORDER BY StaffID;
SELECT COUNT(*) AS TotalRows FROM dbo.vw_StaffList;
-- check: inactive staff are listed too, and no real identity number is shown
SELECT (SELECT COUNT(*) FROM dbo.vw_StaffList WHERE IsActive = 0) AS ViewInactive,
	   (SELECT COUNT(*) FROM dbo.Staff WHERE IsActive = 0) AS DirectInactive,
	   (SELECT COUNT(*) FROM dbo.vw_StaffList v JOIN dbo.Staff s ON s.StaffID = v.StaffID
		WHERE v.IdentityNo = s.IdentityNo) AS NotMasked_Expect0;
GO

PRINT '=== V13 vw_AuditLog ===';
SELECT TOP (10) * FROM dbo.vw_AuditLog ORDER BY AuditID;
SELECT COUNT(*) AS TotalRows FROM dbo.vw_AuditLog;
BEGIN TRAN;   -- rolled back, so the audit log stays as it was
	DECLARE @LastAudit int = ISNULL((SELECT MAX(AuditID) FROM dbo.AuditLog), 0);
	-- a change from the web application: only the changed field is shown, with the user of the application
	EXEC sp_set_session_context N'AppUser', N'ayse.celik';
	UPDATE dbo.Appointment SET Channel = 'online' WHERE AppointmentID = 9;                       -- phone -> online
	-- a change without the web application: ChangedBy is the SQL login
	EXEC sp_set_session_context N'AppUser', NULL;
	DELETE FROM dbo.Appointment WHERE AppointmentID = 9;                                         -- shows all old values
	SELECT RecordID, Operation, Changes,
		   CASE WHEN ChangedBy = N'ayse.celik' THEN 'application user'
				WHEN ChangedBy = SUSER_SNAME() THEN 'SQL login' END AS ChangedByIs
	FROM dbo.vw_AuditLog WHERE AuditID > @LastAudit ORDER BY AuditID;
ROLLBACK;
GO

PRINT '=== V14 vw_PurchaseOrderLines ===';
SELECT TOP (10) * FROM dbo.vw_PurchaseOrderLines ORDER BY PurchaseOrderID, ItemID;
SELECT COUNT(*) AS TotalRows FROM dbo.vw_PurchaseOrderLines;
-- check: one row per order line, remaining = ordered - received
SELECT (SELECT COUNT(*) FROM dbo.PurchaseOrderLine) AS OrderLines,
	   (SELECT SUM(RemainingQty) FROM dbo.vw_PurchaseOrderLines) AS ViewRemaining,
	   (SELECT SUM(OrderedQty - ISNULL(ReceivedQty, 0)) FROM dbo.PurchaseOrderLine) AS DirectRemaining;
-- the receive screen of the application: lines of the open orders (order 4 is one of them)
SELECT PurchaseOrderID, Status, Supplier, Branch, Item, OrderedQty, ReceivedQty, RemainingQty
FROM dbo.vw_PurchaseOrderLines
WHERE Status IN ('sent', 'partially_received')
ORDER BY PurchaseOrderID, ItemID;
GO
PRINT '=== V15 vw_SupplierList ===';
SELECT TOP (10) * FROM dbo.vw_SupplierList ORDER BY SupplierID;
SELECT COUNT(*) AS TotalRows FROM dbo.vw_SupplierList;
-- check: no join fan-out, the counts in the view equal the counts in the tables
SELECT (SELECT COUNT(*) FROM dbo.Supplier) AS Suppliers,
	   (SELECT SUM(Items) FROM dbo.vw_SupplierList) AS ViewItems,
	   (SELECT COUNT(*) FROM dbo.SupplierItem) AS DirectItems,
	   (SELECT SUM(Orders) FROM dbo.vw_SupplierList) AS ViewOrders,
	   (SELECT COUNT(*) FROM dbo.PurchaseOrder) AS DirectOrders;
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
	SELECT Status AS Status_ExpectCompleted FROM dbo.Appointment WHERE AppointmentID = 9;         -- was scheduled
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

PRINT '=== T4 tr_IncrementStockOnDelivery ===';
BEGIN TRAN;   -- rolled back so later tests see the original stock
	SELECT BranchID, ItemID, QuantityOnHand FROM dbo.BranchStock
	WHERE (BranchID = 2 AND ItemID = 5) OR (BranchID = 1 AND ItemID = 7);             -- before
	SELECT PurchaseOrderID, ItemID, OrderedQty, ReceivedQty FROM dbo.PurchaseOrderLine
	WHERE (PurchaseOrderID = 3 AND ItemID = 5) OR (PurchaseOrderID = 4 AND ItemID = 7);
	-- 2 lines of 2 orders in one statement: 500 more of item 5, 200 of item 7
	UPDATE dbo.PurchaseOrderLine SET ReceivedQty = OrderedQty, ReceivedAt = SYSDATETIME()
	WHERE (PurchaseOrderID = 3 AND ItemID = 5) OR (PurchaseOrderID = 4 AND ItemID = 7);
	SELECT BranchID, ItemID, QuantityOnHand FROM dbo.BranchStock
	WHERE (BranchID = 2 AND ItemID = 5) OR (BranchID = 1 AND ItemID = 7);             -- after: +500 and +200
	-- a change that is not a delivery leaves the stock as it is
	UPDATE dbo.PurchaseOrderLine SET UnitPrice = UnitPrice + 1 WHERE PurchaseOrderID IN (3, 4);
	SELECT BranchID, ItemID, QuantityOnHand FROM dbo.BranchStock
	WHERE (BranchID = 2 AND ItemID = 5) OR (BranchID = 1 AND ItemID = 7);             -- same as above
ROLLBACK;
GO
-- one statement: item 7 for branch 1 from 2 orders (50 + 200), item 20 for branch 6 that has no stock row (500)
BEGIN TRAN;
	UPDATE dbo.PurchaseOrderLine SET OrderedQty = 100 WHERE PurchaseOrderID = 1 AND ItemID = 7;   -- 50 already received
	SELECT BranchID, ItemID, QuantityOnHand FROM dbo.BranchStock
	WHERE (BranchID = 1 AND ItemID = 7) OR (BranchID = 6 AND ItemID = 20);            -- before: 1 row, 15
	UPDATE dbo.PurchaseOrderLine SET ReceivedQty = OrderedQty, ReceivedAt = SYSDATETIME()
	WHERE (PurchaseOrderID IN (1, 4) AND ItemID = 7) OR (PurchaseOrderID = 43 AND ItemID = 20);
	SELECT BranchID, ItemID, QuantityOnHand FROM dbo.BranchStock
	WHERE (BranchID = 1 AND ItemID = 7) OR (BranchID = 6 AND ItemID = 20);            -- after: 15 + 250 = 265, new row 500
ROLLBACK;
GO

PRINT '=== T5 tr_SoftDeleteStaff ===';
BEGIN TRAN;
	SELECT StaffID, FirstName, LastName, IsActive FROM dbo.Staff WHERE StaffID IN (3, 4);   -- before: active
	DELETE FROM dbo.Staff WHERE StaffID IN (3, 4);                                          -- 2 rows in one statement
	SELECT StaffID, FirstName, LastName, IsActive FROM dbo.Staff WHERE StaffID IN (3, 4);   -- after: still there, IsActive = 0
	-- an inactive doctor has no free slots any more
	SELECT COUNT(*) AS FreeSlots_Expect0 FROM dbo.fn_FreeSlots(3, '2026-12-11', '2026-12-11');
ROLLBACK;
GO

/* T6-T12: every block has one violating statement and one valid multi-row statement (rolled back) */
PRINT '=== T6 tr_Appointment_ValidSlot ===';
-- schedule 5 = doctor 3, Friday 10:00-16:00, 30 min slots; 2027-01-22 10:00 is already booked
BEGIN TRY
	INSERT INTO dbo.Appointment (AppointmentStart, BookedAt, Channel, PatientID, ScheduleID) VALUES
	('2027-01-22T10:30:00', '2026-12-20', 'phone', 1, 5),
	('2027-01-22T03:00:00', '2026-12-20', 'phone', 2, 5);     -- outside the working hours -> both rejected
END TRY
BEGIN CATCH PRINT 'EXPECTED ERROR: ' + ERROR_MESSAGE(); END CATCH
BEGIN TRY
	INSERT INTO dbo.Appointment (AppointmentStart, BookedAt, Channel, PatientID, ScheduleID) VALUES
	('2027-01-22T10:00:00', '2026-12-20', 'phone', 1, 5);     -- double booking
END TRY
BEGIN CATCH PRINT 'EXPECTED ERROR: ' + ERROR_MESSAGE(); END CATCH
SELECT COUNT(*) AS NewAppointments_Expect0 FROM dbo.Appointment WHERE ScheduleID = 5 AND BookedAt = '2026-12-20';
GO
BEGIN TRAN;
	INSERT INTO dbo.Appointment (AppointmentStart, BookedAt, Channel, PatientID, ScheduleID) VALUES
	('2027-01-22T10:30:00', '2026-12-20', 'phone', 1, 5),
	('2027-01-22T11:00:00', '2026-12-20', 'phone', 2, 5);
	SELECT COUNT(*) AS NewAppointments_Expect2 FROM dbo.Appointment WHERE ScheduleID = 5 AND BookedAt = '2026-12-20';
ROLLBACK;
GO

PRINT '=== T7 tr_DoctorSchedule_OnlyDoctors ===';
SELECT ScheduleID, StaffID FROM dbo.DoctorSchedule WHERE ScheduleID IN (1, 2);          -- before
BEGIN TRY UPDATE dbo.DoctorSchedule SET StaffID = 4 WHERE ScheduleID IN (1, 2); END TRY -- 4 is a receptionist
BEGIN CATCH PRINT 'EXPECTED ERROR: ' + ERROR_MESSAGE(); END CATCH
SELECT ScheduleID, StaffID FROM dbo.DoctorSchedule WHERE ScheduleID IN (1, 2);          -- unchanged
BEGIN TRAN;
	UPDATE dbo.DoctorSchedule SET StaffID = 2 WHERE ScheduleID IN (1, 2);               -- 2 is a doctor
	SELECT ScheduleID, StaffID FROM dbo.DoctorSchedule WHERE ScheduleID IN (1, 2);
ROLLBACK;
GO

PRINT '=== T8 tr_Branch_ManagerWorksThere ===';
SELECT BranchID, ManagerStaffID FROM dbo.Branch WHERE BranchID IN (1, 2);               -- before
-- the managers of branches 1 and 2 change places: they do not work there
BEGIN TRY
	UPDATE b SET ManagerStaffID = o.ManagerStaffID
	FROM dbo.Branch b JOIN dbo.Branch o ON o.BranchID = 3 - b.BranchID WHERE b.BranchID IN (1, 2);
END TRY
BEGIN CATCH PRINT 'EXPECTED ERROR: ' + ERROR_MESSAGE(); END CATCH
SELECT BranchID, ManagerStaffID FROM dbo.Branch WHERE BranchID IN (1, 2);               -- unchanged
BEGIN TRAN;
	UPDATE dbo.Branch SET ManagerStaffID = NULL WHERE BranchID IN (1, 2);
	UPDATE b SET ManagerStaffID = s.StaffID
	FROM dbo.Branch b JOIN dbo.Staff s ON s.BranchID = b.BranchID AND s.StaffType = 'clinic_manager'
	WHERE b.BranchID IN (1, 2);                                                         -- their own managers
	SELECT BranchID, ManagerStaffID FROM dbo.Branch WHERE BranchID IN (1, 2);
ROLLBACK;
GO

PRINT '=== T9 tr_Procedure_RoomAndDevice ===';
SELECT ProcedureID, BranchID, RoomNo, DeviceID FROM dbo.[Procedure] WHERE ProcedureID IN (1, 2);   -- before
-- ECG procedures cannot use device 2, which is in another branch
BEGIN TRY UPDATE dbo.[Procedure] SET DeviceID = 2 WHERE ProcedureID IN (1, 2); END TRY
BEGIN CATCH PRINT 'EXPECTED ERROR: ' + ERROR_MESSAGE(); END CATCH
-- wrong room type: any room of branch 1 that is not an ECG room
BEGIN TRY
	UPDATE dbo.[Procedure] SET RoomNo = (SELECT MIN(RoomNo) FROM dbo.Room WHERE BranchID = 1 AND RoomType <> 'ecg')
	WHERE ProcedureID = 1;
END TRY
BEGIN CATCH PRINT 'EXPECTED ERROR: ' + ERROR_MESSAGE(); END CATCH
SELECT ProcedureID, BranchID, RoomNo, DeviceID FROM dbo.[Procedure] WHERE ProcedureID IN (1, 2);   -- unchanged
BEGIN TRAN;
	INSERT INTO dbo.[Procedure] (ScheduledStart, ScheduledEnd, ServiceID, ExaminationID, BranchID, RoomNo, DeviceID, PerformedByStaffID)
	SELECT DATEADD(year, 1, ScheduledStart), DATEADD(year, 1, ScheduledEnd), ServiceID, ExaminationID, BranchID, RoomNo, DeviceID, PerformedByStaffID
	FROM dbo.[Procedure] WHERE ProcedureID IN (1, 2);
	SELECT @@ROWCOUNT AS ValidRows_Expect2;
ROLLBACK;
GO
-- BR-20: the device is faulty (the trigger rolls back the device change too)
BEGIN TRY
	BEGIN TRAN;
	UPDATE dbo.Device SET Status = 'faulty' WHERE DeviceID = 1;
	UPDATE dbo.[Procedure] SET Notes = N'Checked' WHERE ProcedureID = 1;
	SELECT @@ROWCOUNT AS OldProcedureStillEditable_Expect1;
	INSERT INTO dbo.[Procedure] (ScheduledStart, ScheduledEnd, ServiceID, ExaminationID, BranchID, RoomNo, DeviceID, PerformedByStaffID)
	SELECT DATEADD(year, 1, ScheduledStart), DATEADD(year, 1, ScheduledEnd), ServiceID, ExaminationID, BranchID, RoomNo, DeviceID, PerformedByStaffID
	FROM dbo.[Procedure] WHERE ProcedureID = 1;
	ROLLBACK;
END TRY
BEGIN CATCH PRINT 'EXPECTED ERROR: ' + ERROR_MESSAGE(); IF @@TRANCOUNT > 0 ROLLBACK; END CATCH
-- BR-20: the device is in maintenance on that day
BEGIN TRY
	BEGIN TRAN;
	INSERT INTO dbo.DeviceMaintenance (MaintenanceType, ScheduledDate, DeviceID, CompletedDate) VALUES ('calibration', '2027-11-29', 1, '2027-12-01');
	INSERT INTO dbo.[Procedure] (ScheduledStart, ScheduledEnd, ServiceID, ExaminationID, BranchID, RoomNo, DeviceID, PerformedByStaffID)
	SELECT DATEADD(year, 1, ScheduledStart), DATEADD(year, 1, ScheduledEnd), ServiceID, ExaminationID, BranchID, RoomNo, DeviceID, PerformedByStaffID
	FROM dbo.[Procedure] WHERE ProcedureID = 1;   -- 2027-11-30
	ROLLBACK;
END TRY
BEGIN CATCH PRINT 'EXPECTED ERROR: ' + ERROR_MESSAGE(); IF @@TRANCOUNT > 0 ROLLBACK; END CATCH
-- BR-20: doctor 1 in two branches at the same time (different rooms and devices), both rows in one statement
BEGIN TRY
	INSERT INTO dbo.[Procedure] (ScheduledStart, ScheduledEnd, ServiceID, ExaminationID, BranchID, RoomNo, DeviceID, PerformedByStaffID)
	SELECT '2027-11-30T10:00:00', '2027-11-30T10:30:00', ServiceID, ExaminationID, BranchID, RoomNo, DeviceID, 1
	FROM dbo.[Procedure] WHERE ProcedureID IN (1, 3);
END TRY
BEGIN CATCH PRINT 'EXPECTED ERROR: ' + ERROR_MESSAGE(); END CATCH
SELECT COUNT(*) AS NewProcedures_Expect0 FROM dbo.[Procedure] WHERE ScheduledStart >= '2027-11-01';
GO
-- BR-20 valid case: the next procedure starts when the first one ends, a cancelled one blocks nothing
BEGIN TRAN;
	INSERT INTO dbo.[Procedure] (ScheduledStart, ScheduledEnd, Status, ServiceID, ExaminationID, BranchID, RoomNo, DeviceID, PerformedByStaffID)
	SELECT x.S, x.E, x.Status, p.ServiceID, p.ExaminationID, p.BranchID, p.RoomNo, p.DeviceID, p.PerformedByStaffID
	FROM dbo.[Procedure] p
	CROSS JOIN (VALUES ('2027-11-30T10:00:00', '2027-11-30T10:30:00', 'scheduled'),
					   ('2027-11-30T10:30:00', '2027-11-30T11:00:00', 'scheduled'),
					   ('2027-11-30T10:00:00', '2027-11-30T11:00:00', 'cancelled')) x (S, E, Status)
	WHERE p.ProcedureID = 1;
	SELECT @@ROWCOUNT AS ValidRows_Expect3;
ROLLBACK;
GO

PRINT '=== T10 tr_Invoice_ValidPolicy ===';
SELECT InvoiceID, CompanyID FROM dbo.Invoice WHERE InvoiceID IN (1, 2);                 -- before: SGK
BEGIN TRY UPDATE dbo.Invoice SET CompanyID = 7 WHERE InvoiceID IN (1, 2); END TRY       -- no policy with insurer 7
BEGIN CATCH PRINT 'EXPECTED ERROR: ' + ERROR_MESSAGE(); END CATCH
SELECT InvoiceID, CompanyID FROM dbo.Invoice WHERE InvoiceID IN (1, 2);                 -- unchanged
BEGIN TRAN;
	UPDATE dbo.Invoice SET CompanyID = NULL, ClaimStatus = NULL WHERE InvoiceID IN (1, 2);
	UPDATE dbo.Invoice SET CompanyID = 1, ClaimStatus = 'submitted' WHERE InvoiceID IN (1, 2);   -- valid policies
	SELECT InvoiceID, CompanyID, ClaimStatus FROM dbo.Invoice WHERE InvoiceID IN (1, 2);
ROLLBACK;
GO

PRINT '=== T11 tr_ProcedureType_NotLabTest ===';
BEGIN TRY
	INSERT INTO dbo.ProcedureType (ServiceID, DurationMinutes, RequiredRoomType) VALUES
	(1, 20, 'consultation'), (4, 10, 'laboratory');                                     -- 4 is a lab test -> both rejected
END TRY
BEGIN CATCH PRINT 'EXPECTED ERROR: ' + ERROR_MESSAGE(); END CATCH
SELECT COUNT(*) AS NewProcedureTypes_Expect0 FROM dbo.ProcedureType WHERE ServiceID IN (1, 4);
GO
PRINT '=== T12 tr_LabTest_NotProcedureType ===';
BEGIN TRY
	INSERT INTO dbo.LabTest (ServiceID, SampleType, Unit) VALUES (1, 'other', N'-'), (9, 'other', N'-');   -- 9 is a procedure type
END TRY
BEGIN CATCH PRINT 'EXPECTED ERROR: ' + ERROR_MESSAGE(); END CATCH
SELECT COUNT(*) AS NewLabTests_Expect0 FROM dbo.LabTest WHERE ServiceID IN (1, 9);
GO

PRINT '=== T13 tr_DoctorSchedule_NoOverlap ===';
SELECT ScheduleID, StaffID, BranchID, WeekDay, StartTime, EndTime, ValidFrom, ValidTo FROM dbo.DoctorSchedule WHERE ScheduleID = 1;
-- violation: one statement, two rows; the second block overlaps block 1 in another branch -> both rejected
BEGIN TRY
	INSERT INTO dbo.DoctorSchedule (ScheduleID, WeekDay, StartTime, EndTime, SlotMinutes, ValidFrom, ValidTo, StaffID, BranchID)
	SELECT 901, 7, '09:00', '10:00', 20, ValidFrom, ValidTo, StaffID, BranchID FROM dbo.DoctorSchedule WHERE ScheduleID = 1
	UNION ALL
	SELECT 902, WeekDay, DATEADD(minute, -30, EndTime), DATEADD(minute, 30, EndTime), 30, ValidFrom, NULL, StaffID, 2
	FROM dbo.DoctorSchedule WHERE ScheduleID = 1;
END TRY
BEGIN CATCH PRINT 'EXPECTED ERROR: ' + ERROR_MESSAGE(); END CATCH
SELECT COUNT(*) AS NewBlocks_Expect0 FROM dbo.DoctorSchedule WHERE ScheduleID IN (901, 902);
GO
-- valid case: a block that starts when block 1 ends does not overlap
BEGIN TRAN;
	INSERT INTO dbo.DoctorSchedule (ScheduleID, WeekDay, StartTime, EndTime, SlotMinutes, ValidFrom, ValidTo, StaffID, BranchID)
	SELECT 901, WeekDay, EndTime, DATEADD(minute, 30, EndTime), 30, ValidFrom, ValidTo, StaffID, BranchID
	FROM dbo.DoctorSchedule WHERE ScheduleID = 1;
	SELECT COUNT(*) AS NextBlock_Expect1 FROM dbo.DoctorSchedule WHERE ScheduleID = 901;
ROLLBACK;
GO

/* ---------- Procedures: before -> EXEC -> after; failing call shows rollback ---------- */
PRINT '=== P1 sp_BookAppointment ===';
-- first free future slot of doctor 3, so the test works on any day
DECLARE @Tomorrow date = DATEADD(day, 1, SYSDATETIME());
DECLARE @Until date = DATEADD(day, 60, @Tomorrow);
DECLARE @Slot datetime2 = (SELECT MIN(SlotStart) FROM dbo.fn_FreeSlots(3, @Tomorrow, @Until));
DECLARE @OffSlot datetime2 = DATEADD(minute, 7, @Slot);
DECLARE @rc int, @NewID int, @OtherID int;
SELECT @Slot AS Slot, COUNT(*) AS BookedBefore_Expect0 FROM dbo.Appointment a
JOIN dbo.DoctorSchedule ds ON ds.ScheduleID = a.ScheduleID
WHERE ds.StaffID = 3 AND a.AppointmentStart = @Slot AND a.Status <> 'cancelled';
-- valid booking
EXEC @rc = dbo.sp_BookAppointment @PatientID = 8, @DoctorID = 3, @AppointmentStart = @Slot,
	 @Channel = 'online', @AppointmentID = @NewID OUTPUT;
SELECT @rc AS ReturnCode_Expect0, AppointmentID, AppointmentStart, Status, PatientID
FROM dbo.Appointment WHERE AppointmentID = @NewID;
-- the same slot again, a time between two slots, a past time
EXEC @rc = dbo.sp_BookAppointment 1, 3, @Slot, 'phone', NULL, @OtherID OUTPUT;
SELECT @rc AS SameSlot_Expect2, @OtherID AS NewID_ExpectNull;
EXEC @rc = dbo.sp_BookAppointment 1, 3, @OffSlot, 'phone', NULL, @OtherID OUTPUT;
SELECT @rc AS NotASlotStart_Expect2;
EXEC @rc = dbo.sp_BookAppointment 1, 3, '2026-01-02T10:00:00', 'phone', NULL, @OtherID OUTPUT;
SELECT @rc AS PastTime_Expect1;
SELECT COUNT(*) AS BookedAfter_Expect1 FROM dbo.Appointment a
JOIN dbo.DoctorSchedule ds ON ds.ScheduleID = a.ScheduleID
WHERE ds.StaffID = 3 AND a.AppointmentStart = @Slot AND a.Status <> 'cancelled';
DELETE FROM dbo.Appointment WHERE AppointmentID = @NewID;                            -- clean up (T1 logs this delete)
-- error: unknown patient -> rolled back, the slot is still free
BEGIN TRY
	EXEC dbo.sp_BookAppointment 999999, 3, @Slot, 'online', NULL, @OtherID OUTPUT;
END TRY
BEGIN CATCH PRINT 'EXPECTED ERROR: ' + ERROR_MESSAGE(); END CATCH
SELECT COUNT(*) AS SlotStillFree_Expect1 FROM dbo.fn_FreeSlots(3, @Tomorrow, @Until) WHERE SlotStart = @Slot;
GO

PRINT '=== P2 sp_PostponeAppointment ===';
-- appointment 9 (doctor 1) is the last one of the chain 7 > 8 > 9
DECLARE @Tomorrow date = DATEADD(day, 1, SYSDATETIME());
DECLARE @Until date = DATEADD(day, 60, @Tomorrow);
DECLARE @Slot datetime2 = (SELECT MIN(SlotStart) FROM dbo.fn_FreeSlots(1, @Tomorrow, @Until));
DECLARE @OffSlot datetime2 = DATEADD(minute, 7, @Slot);
DECLARE @rc int, @NewID int;
BEGIN TRAN;   -- rolled back so later tests see the original appointment
	SELECT AppointmentID, Level, Path, AppointmentStart, Status
	FROM dbo.vw_RescheduledAppointmentsChain WHERE FirstAppointmentID = 7 ORDER BY Level;   -- before: 3 rows
	EXEC @rc = dbo.sp_PostponeAppointment @AppointmentID = 9, @PostponedDateTime = @Slot, @NewAppointmentID = @NewID OUTPUT;
	SELECT @rc AS ReturnCode_Expect0, @NewID AS NewAppointmentID;
	SELECT AppointmentID, Level, Path, AppointmentStart, Status
	FROM dbo.vw_RescheduledAppointmentsChain WHERE FirstAppointmentID = 7 ORDER BY Level;   -- after: 9 cancelled, 4th row scheduled
ROLLBACK;
-- failing calls: already cancelled, not a slot start, past time
EXEC @rc = dbo.sp_PostponeAppointment 7, @Slot, @NewID OUTPUT;
SELECT @rc AS AlreadyCancelled_Expect3;
EXEC @rc = dbo.sp_PostponeAppointment 9, @OffSlot, @NewID OUTPUT;
SELECT @rc AS NotASlotStart_Expect2;
EXEC @rc = dbo.sp_PostponeAppointment 9, '2026-01-02T10:00:00', @NewID OUTPUT;
SELECT @rc AS PastTime_Expect1;
SELECT AppointmentID, AppointmentStart, Status FROM dbo.Appointment WHERE AppointmentID = 9;   -- unchanged: scheduled
GO

PRINT '=== P3 sp_IssueInvoice ===';
BEGIN TRAN;   -- every examination has an invoice, so remove the one of examination 1 and issue it again
	DECLARE @rc int, @NewID int;
	SELECT l.ServiceID, l.Quantity, l.UnitPrice, l.InsurerShare, l.PatientShare
	FROM dbo.InvoiceLine l JOIN dbo.Invoice i ON i.InvoiceID = l.InvoiceID
	WHERE i.ExaminationID = 1 ORDER BY l.ServiceID;                                  -- original lines
	DELETE FROM dbo.InvoicePayment WHERE InvoiceID = 1;
	DELETE FROM dbo.InvoiceLine WHERE InvoiceID = 1;
	DELETE FROM dbo.Invoice WHERE InvoiceID = 1;
	SELECT COUNT(*) AS Before_Expect0 FROM dbo.Invoice WHERE ExaminationID = 1;
	EXEC @rc = dbo.sp_IssueInvoice @ExaminationID = 1, @ConsultationServiceID = 1, @StaffID = 4, @InvoiceID = @NewID OUTPUT;
	SELECT @rc AS ReturnCode_Expect0, InvoiceID, ExaminationID, CompanyID, ClaimStatus
	FROM dbo.Invoice WHERE InvoiceID = @NewID;
	SELECT ServiceID, Quantity, UnitPrice, InsurerShare, PatientShare
	FROM dbo.InvoiceLine WHERE InvoiceID = @NewID ORDER BY ServiceID;                -- after: same lines
ROLLBACK;
GO
-- error: examination 1 already has an invoice -> nothing is saved
DECLARE @NewID int;
SELECT COUNT(*) AS InvoicesBefore FROM dbo.Invoice;
BEGIN TRY EXEC dbo.sp_IssueInvoice 1, 1, 4, @NewID OUTPUT; END TRY
BEGIN CATCH PRINT 'EXPECTED ERROR: ' + ERROR_MESSAGE(); END CATCH
SELECT COUNT(*) AS InvoicesAfter_Same FROM dbo.Invoice;
GO

PRINT '=== P4 sp_ReceiveOrder ===';
-- order 4: 200 pieces of item 7 for branch 1, nothing received yet
BEGIN TRAN;   -- rolled back so later tests see the original stock
	DECLARE @rc int;
	SELECT po.Status, l.OrderedQty, l.ReceivedQty, bs.QuantityOnHand
	FROM dbo.PurchaseOrder po
	JOIN dbo.PurchaseOrderLine l ON l.PurchaseOrderID = po.PurchaseOrderID
	JOIN dbo.BranchStock bs ON bs.BranchID = po.DeliveryBranchID AND bs.ItemID = l.ItemID
	WHERE po.PurchaseOrderID = 4;                                                    -- before: sent, stock 15
	EXEC @rc = dbo.sp_ReceiveOrder @PurchaseOrderID = 4, @ItemID = 7, @Qty = 50;     -- first delivery
	SELECT @rc AS ReturnCode_Expect0, po.Status, l.ReceivedQty, bs.QuantityOnHand
	FROM dbo.PurchaseOrder po
	JOIN dbo.PurchaseOrderLine l ON l.PurchaseOrderID = po.PurchaseOrderID
	JOIN dbo.BranchStock bs ON bs.BranchID = po.DeliveryBranchID AND bs.ItemID = l.ItemID
	WHERE po.PurchaseOrderID = 4;                                                    -- partially_received, stock 65 (by T4)
	EXEC @rc = dbo.sp_ReceiveOrder @PurchaseOrderID = 4, @ItemID = 7, @Qty = 150;    -- the rest
	SELECT @rc AS ReturnCode_Expect0, po.Status, l.ReceivedQty, bs.QuantityOnHand
	FROM dbo.PurchaseOrder po
	JOIN dbo.PurchaseOrderLine l ON l.PurchaseOrderID = po.PurchaseOrderID
	JOIN dbo.BranchStock bs ON bs.BranchID = po.DeliveryBranchID AND bs.ItemID = l.ItemID
	WHERE po.PurchaseOrderID = 4;                                                    -- received, stock 215
ROLLBACK;
GO
-- failing calls: draft order, item not in the order
DECLARE @rc int;
EXEC @rc = dbo.sp_ReceiveOrder 5, 1, 10;
SELECT @rc AS DraftOrder_Expect1;
EXEC @rc = dbo.sp_ReceiveOrder 4, 1, 10;
SELECT @rc AS ItemNotInOrder_Expect2;
-- error: more than ordered -> rolled back
BEGIN TRY EXEC dbo.sp_ReceiveOrder 4, 7, 201; END TRY
BEGIN CATCH PRINT 'EXPECTED ERROR: ' + ERROR_MESSAGE(); END CATCH
SELECT po.Status, l.ReceivedQty, bs.QuantityOnHand
FROM dbo.PurchaseOrder po
JOIN dbo.PurchaseOrderLine l ON l.PurchaseOrderID = po.PurchaseOrderID
JOIN dbo.BranchStock bs ON bs.BranchID = po.DeliveryBranchID AND bs.ItemID = l.ItemID
WHERE po.PurchaseOrderID = 4;                                                        -- unchanged: sent, NULL, 15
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
	('2026-12-22T09:00:00', 'scheduled', '2026-12-15T10:00:00', 'online', NULL,                  1, 3),  -- missed  -> no_show
	('2026-12-22T09:30:00', 'scheduled', '2026-12-15T10:00:00', 'online', '2026-12-22T09:20:00', 1, 3),  -- came    -> stays
	('2026-12-22T11:45:00', 'scheduled', '2026-12-15T10:00:00', 'online', NULL,                  1, 3);  -- in grace-> stays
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


PRINT '=== P9 sp_ReceivablesPerInsurer ===';
-- all branches, then one branch, then one day only
EXEC dbo.sp_ReceivablesPerInsurer @From = '2026-01-01', @To = '2026-12-31';
EXEC dbo.sp_ReceivablesPerInsurer @From = '2026-01-01', @To = '2026-12-31', @BranchID = 1;
EXEC dbo.sp_ReceivablesPerInsurer @From = '2026-12-01', @To = '2026-12-01';
-- check: the receivables of the report equal insurer shares minus insurer payments
DECLARE @R TABLE (CompanyID int, Insurer nvarchar(50), Invoices int, NotSubmitted int,
				  InsurerShare decimal(12,2), PaidByInsurer decimal(12,2), Receivable decimal(12,2));
INSERT INTO @R EXEC dbo.sp_ReceivablesPerInsurer @From = '2026-01-01', @To = '2026-12-31';
SELECT (SELECT SUM(Receivable) FROM @R) AS ReportReceivable,
	   (SELECT SUM(l.InsurerShare) FROM dbo.InvoiceLine l JOIN dbo.Invoice i ON i.InvoiceID = l.InvoiceID
		WHERE i.CompanyID IS NOT NULL AND YEAR(i.IssuedAt) = 2026)
	 - (SELECT SUM(ISNULL(InsurerPaidAmount, 0)) FROM dbo.Invoice
		WHERE CompanyID IS NOT NULL AND YEAR(IssuedAt) = 2026) AS DirectReceivable;
GO

PRINT '=== P10 sp_MostExaminedDiagnosis ===';
-- all branches (NULL), then one branch
EXEC dbo.sp_MostExaminedDiagnosis @From = '2026-01-01', @To = '2026-12-31', @BranchID = NULL;
EXEC dbo.sp_MostExaminedDiagnosis @From = '2026-01-01', @To = '2026-12-31', @BranchID = 1;
-- the last day is included: examinations of 2026-12-11 only
EXEC dbo.sp_MostExaminedDiagnosis @From = '2026-12-11', @To = '2026-12-11', @BranchID = NULL;
-- check: the counts add up to all diagnoses of the year
DECLARE @R TABLE (DiagnosisCode varchar(20), DiagnosedCount int);
INSERT INTO @R EXEC dbo.sp_MostExaminedDiagnosis @From = '2026-01-01', @To = '2026-12-31', @BranchID = NULL;
SELECT (SELECT SUM(DiagnosedCount) FROM @R) AS ReportDiagnoses,
	   (SELECT COUNT(*) FROM dbo.ExaminationDiagnosis ed JOIN dbo.Examination e ON e.ExaminationID = ed.ExaminationID
		WHERE YEAR(e.StartedAt) = 2026) AS DirectDiagnoses;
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

PRINT '=== P13 sp_RecordLogin ===';
BEGIN TRAN;   -- rolled back so later tests see the original data
	DECLARE @Start datetime2 = SYSDATETIME();
	SELECT UserID, LastLoginAt FROM dbo.UserAccount WHERE UserID = 2;                            -- before
	EXEC dbo.sp_RecordLogin 2;
	SELECT COUNT(*) AS UpdatedAccounts_Expect1, MIN(UserID) AS UserID_Expect2
	FROM dbo.UserAccount WHERE LastLoginAt >= @Start;                                            -- only this account
ROLLBACK;
GO

PRINT '=== P14 sp_CancelAppointment ===';
BEGIN TRAN;   -- rolled back so later tests see the original data
	DECLARE @rc int;
	-- failing calls first: 'rescheduled' is set only by P2, NULL is no reason
	EXEC @rc = dbo.sp_CancelAppointment 9, 'rescheduled';
	SELECT @rc AS WrongReason_Expect1;
	EXEC @rc = dbo.sp_CancelAppointment 9, NULL;
	SELECT @rc AS NoReason_Expect1;
	SELECT Status, CancelledAt, CancelReason FROM dbo.Appointment WHERE AppointmentID = 9;       -- still scheduled
	EXEC @rc = dbo.sp_CancelAppointment 9, 'patient_request';
	SELECT @rc AS Cancel_Expect0, Status, CancelReason, CASE WHEN CancelledAt IS NOT NULL THEN 'yes' END AS HasCancelTime
	FROM dbo.Appointment WHERE AppointmentID = 9;                                                -- the row stays
	EXEC @rc = dbo.sp_CancelAppointment 9, 'patient_request';
	SELECT @rc AS AlreadyCancelled_Expect3;
	EXEC @rc = dbo.sp_CancelAppointment 1, 'patient_request';
	SELECT @rc AS Completed_Expect3;
	EXEC @rc = dbo.sp_CancelAppointment 99999, 'patient_request';
	SELECT @rc AS NotFound_Expect3;
ROLLBACK;
GO

PRINT '=== P15 sp_SavePatient ===';
BEGIN TRAN;   -- rolled back so later tests see the original patients
	DECLARE @rc int, @id int, @saved int;
	EXEC @rc = dbo.sp_SavePatient NULL, '99999999990', N'Test', N'Hasta', '1990-05-01', 'F', 'test@hasta.com',
		N'Test Cd. 1', N'Kadıköy', N'İstanbul', '34710', 'A+', @id OUTPUT;
	SELECT @rc AS Add_Expect0, PatientID, IdentityNo, LastName, Email FROM dbo.Patient WHERE PatientID = @id;
	-- edit without identity number: the old number stays
	EXEC @rc = dbo.sp_SavePatient @id, NULL, N'Test', N'Yeni', '1990-05-01', 'F', NULL,
		N'Test Cd. 2', N'Kadıköy', N'İstanbul', '34710', 'A+', @saved OUTPUT;
	SELECT @rc AS Edit_Expect0, PatientID, IdentityNo, LastName, Email FROM dbo.Patient WHERE PatientID = @saved;
	-- failing calls: number of the new patient again (add, edit), unknown patient
	EXEC @rc = dbo.sp_SavePatient NULL, '99999999990', N'x', N'x', '1990-05-01', 'F', NULL, N'x', N'x', N'x', '1', NULL, @saved OUTPUT;
	SELECT @rc AS AddSameNumber_Expect1, @saved AS SavedID_ExpectNull;
	EXEC @rc = dbo.sp_SavePatient 1, '99999999990', N'x', N'x', '1990-05-01', 'F', NULL, N'x', N'x', N'x', '1', NULL, @saved OUTPUT;
	SELECT @rc AS EditSameNumber_Expect1;
	EXEC @rc = dbo.sp_SavePatient 99999, NULL, N'x', N'x', '1990-05-01', 'F', NULL, N'x', N'x', N'x', '1', NULL, @saved OUTPUT;
	SELECT @rc AS NotFound_Expect3;
ROLLBACK;
GO
-- error: invalid e-mail -> CK_Patient_EmailFormat, nothing is added
DECLARE @id int, @Before int = (SELECT COUNT(*) FROM dbo.Patient);
BEGIN TRY
	EXEC dbo.sp_SavePatient NULL, '99999999991', N'x', N'x', '1990-05-01', 'F', 'not-an-email', N'x', N'x', N'x', '1', NULL, @id OUTPUT;
END TRY
BEGIN CATCH PRINT 'EXPECTED ERROR: ' + ERROR_MESSAGE(); END CATCH
SELECT COUNT(*) - @Before AS AddedPatients_Expect0 FROM dbo.Patient;
GO

PRINT '=== P16 sp_DeletePatient ===';
BEGIN TRAN;   -- rolled back so later tests see the original patients
	DECLARE @rc int, @id int;
	EXEC dbo.sp_SavePatient NULL, '99999999992', N'Delete', N'Me', '1990-05-01', 'F', NULL, N'x', N'x', N'x', '1', NULL, @id OUTPUT;
	INSERT INTO dbo.PatientPhone (Phone, PatientID) VALUES ('+905551112233', @id);
	SELECT COUNT(*) AS Phones_Before FROM dbo.PatientPhone WHERE PatientID = @id;                -- 1
	EXEC @rc = dbo.sp_DeletePatient @id;
	SELECT @rc AS Delete_Expect0,
		   (SELECT COUNT(*) FROM dbo.Patient WHERE PatientID = @id) AS Patient_After,             -- 0
		   (SELECT COUNT(*) FROM dbo.PatientPhone WHERE PatientID = @id) AS Phones_After;         -- 0 (ON DELETE CASCADE)
	-- a patient with only an insurance policy is not deleted either
	EXEC dbo.sp_SavePatient NULL, '99999999993', N'Has', N'Policy', '1990-05-01', 'F', NULL, N'x', N'x', N'x', '1', NULL, @id OUTPUT;
	UPDATE dbo.InsurancePolicy SET PatientID = @id
	WHERE PolicyNo = (SELECT MIN(PolicyNo) FROM dbo.InsurancePolicy);
	EXEC @rc = dbo.sp_DeletePatient @id;
	SELECT @rc AS HasPolicy_Expect2;
ROLLBACK;
GO
-- failing calls: patient with appointments, unknown patient
DECLARE @rc int;
EXEC @rc = dbo.sp_DeletePatient 1;
SELECT @rc AS HasAppointments_Expect2, (SELECT COUNT(*) FROM dbo.Patient WHERE PatientID = 1) AS StillThere_Expect1;
EXEC @rc = dbo.sp_DeletePatient 99999;
SELECT @rc AS NotFound_Expect3;
GO

PRINT '=== P17 sp_SaveStaff ===';
BEGIN TRAN;   -- rolled back so later tests see the original staff
	DECLARE @rc int, @id int, @saved int;
	EXEC @rc = dbo.sp_SaveStaff NULL, '99999999990', N'Test', N'Doktor', N'doctor', N'Cardiology', N'Dr.',
		'test@meditrack.com', '2026-12-01', 2, @id OUTPUT;
	SELECT @rc AS Add_Expect0, StaffID, IdentityNo, LastName, StaffType, Title, IsActive, BranchID
	FROM dbo.Staff WHERE StaffID = @id;
	-- edit: the number stays without a new one, the type stays 'doctor', name, title and branch change
	EXEC @rc = dbo.sp_SaveStaff @id, NULL, N'Test', N'Yeni', N'receptionist', N'Cardiology', N'Uzm. Dr.',
		'test@meditrack.com', '2026-12-01', 3, @saved OUTPUT;
	SELECT @rc AS Edit_Expect0, StaffID, IdentityNo, LastName, StaffType, Title, IsActive, BranchID
	FROM dbo.Staff WHERE StaffID = @saved;
	-- failing calls: used identity number, manager of branch 1 to branch 2, unknown staff member
	EXEC @rc = dbo.sp_SaveStaff NULL, '99999999990', N'x', N'x', N'receptionist', NULL, N'', 'x@x.com', '2026-12-01', 1, @saved OUTPUT;
	SELECT @rc AS SameNumber_Expect1, @saved AS SavedID_ExpectNull;
	DECLARE @Manager int = (SELECT ManagerStaffID FROM dbo.Branch WHERE BranchID = 1);
	EXEC @rc = dbo.sp_SaveStaff @Manager, NULL, N'x', N'x', N'clinic_manager', NULL, N'', 'x@x.com', '2026-12-01', 2, @saved OUTPUT;
	SELECT @rc AS ManagerMoves_Expect2, (SELECT BranchID FROM dbo.Staff WHERE StaffID = @Manager) AS ManagerBranch_Expect1;
	EXEC @rc = dbo.sp_SaveStaff 99999, NULL, N'x', N'x', N'receptionist', NULL, N'', 'x@x.com', '2026-12-01', 1, @saved OUTPUT;
	SELECT @rc AS NotFound_Expect3;
ROLLBACK;
GO
-- error: unknown title -> CK_Staff_Title, nothing is added
DECLARE @id int, @Before int = (SELECT COUNT(*) FROM dbo.Staff);
BEGIN TRY
	EXEC dbo.sp_SaveStaff NULL, '99999999991', N'x', N'x', N'doctor', N'Cardiology', N'Mr.', 'x@x.com', '2026-12-01', 1, @id OUTPUT;
END TRY
BEGIN CATCH PRINT 'EXPECTED ERROR: ' + ERROR_MESSAGE(); END CATCH
SELECT COUNT(*) - @Before AS AddedStaff_Expect0 FROM dbo.Staff;
GO

PRINT '=== P18 sp_DeleteStaff ===';
BEGIN TRAN;   -- rolled back so later tests see the original staff
	DECLARE @rc int;
	SELECT s.StaffID, s.IsActive AS StaffActive, u.IsActive AS AccountActive
	FROM dbo.Staff s JOIN dbo.UserAccount u ON u.StaffID = s.StaffID WHERE s.StaffID = 4;        -- before: 1, 1
	EXEC @rc = dbo.sp_DeleteStaff 4;
	SELECT @rc AS Deactivate_Expect0, s.StaffID, s.IsActive AS StaffActive, u.IsActive AS AccountActive
	FROM dbo.Staff s JOIN dbo.UserAccount u ON u.StaffID = s.StaffID WHERE s.StaffID = 4;        -- after: row stays, 0, 0
	EXEC @rc = dbo.sp_DeleteStaff 4;
	SELECT @rc AS AlreadyInactive_Expect3;
ROLLBACK;
GO
-- failing calls: branch manager, doctor with an upcoming appointment, unknown staff member
BEGIN TRAN;
	DECLARE @rc int, @NewID int;
	DECLARE @Manager int = (SELECT ManagerStaffID FROM dbo.Branch WHERE BranchID = 1);
	DECLARE @Tomorrow date = DATEADD(day, 1, SYSDATETIME());
	DECLARE @Until date = DATEADD(day, 60, @Tomorrow);
	DECLARE @Slot datetime2 = (SELECT MIN(SlotStart) FROM dbo.fn_FreeSlots(1, @Tomorrow, @Until));
	EXEC @rc = dbo.sp_DeleteStaff @Manager;
	SELECT @rc AS Manager_Expect1;
	EXEC dbo.sp_BookAppointment 8, 1, @Slot, 'phone', NULL, @NewID OUTPUT;
	EXEC @rc = dbo.sp_DeleteStaff 1;
	SELECT @rc AS BusyDoctor_Expect2;
	SELECT COUNT(*) AS StillActive_Expect2 FROM dbo.Staff WHERE StaffID IN (@Manager, 1) AND IsActive = 1;
	EXEC @rc = dbo.sp_DeleteStaff 99999;
	SELECT @rc AS NotFound_Expect3;
ROLLBACK;
GO

PRINT '=== P19 sp_SaveSupplier ===';
-- successful calls inside a transaction that is rolled back, so later tests see the original suppliers
BEGIN TRAN;
	DECLARE @rc int, @id int;
	SELECT MAX(SupplierID) AS MaxSupplierID_Before FROM dbo.Supplier;                      -- 55
	EXEC @rc = dbo.sp_SaveSupplier NULL, N'Test Medikal', '9990001112', 'info@testmedikal.com',
		N'Test Cd. 1', N'Kadıköy', N'İstanbul', '34710', @id OUTPUT;
	SELECT @rc AS Add_Expect0, @id AS NewSupplierID_Expect56;                             -- MAX + 1
	EXEC @rc = dbo.sp_SaveSupplier @id, N'Test Medikal A.S.', '9990001112', NULL,
		N'Test Cd. 2', N'Kadıköy', N'İstanbul', '34710', @id OUTPUT;
	SELECT @rc AS Edit_Expect0, SupplierID, Name, Email, Street
	FROM dbo.Supplier WHERE SupplierID = @id;                                              -- new name, no email
ROLLBACK;
GO
-- failing calls (P19 rolls back its own transaction, nothing changes)
DECLARE @rc int, @id int, @TaxNo varchar(10) = (SELECT TaxNo FROM dbo.Supplier WHERE SupplierID = 1);
EXEC @rc = dbo.sp_SaveSupplier NULL, N'Copy', @TaxNo, NULL, N'x', N'x', N'x', '1', @id OUTPUT;
SELECT @rc AS TaxNoOfSupplier1_Expect1;
EXEC @rc = dbo.sp_SaveSupplier 999, N'x', '9990001113', NULL, N'x', N'x', N'x', '1', @id OUTPUT;
SELECT @rc AS NotFound_Expect3;
-- error: invalid e-mail -> CK_Supplier_EmailFormat, rolled back
BEGIN TRY
	EXEC dbo.sp_SaveSupplier NULL, N'Bad Mail', '9990001114', 'not-an-email', N'x', N'x', N'x', '1', @id OUTPUT;
END TRY
BEGIN CATCH PRINT 'EXPECTED ERROR: ' + ERROR_MESSAGE(); END CATCH
SELECT COUNT(*) AS Suppliers_Expect55 FROM dbo.Supplier;
GO

PRINT '=== P20 sp_DeleteSupplier ===';
BEGIN TRAN;   -- rolled back so later tests see the original suppliers
	DECLARE @rc int, @id int;
	EXEC dbo.sp_SaveSupplier NULL, N'Delete Me Ltd', '9990002223', NULL, N'x', N'x', N'x', '1', @id OUTPUT;
	INSERT INTO dbo.SupplierPhone (Phone, SupplierID) VALUES ('+905551112233', @id);
	SELECT @id AS NewSupplierID,
		   (SELECT COUNT(*) FROM dbo.SupplierPhone WHERE SupplierID = @id) AS Phones_Before;  -- 1
	EXEC @rc = dbo.sp_DeleteSupplier @id;
	SELECT @rc AS Delete_Expect0,
		   (SELECT COUNT(*) FROM dbo.Supplier WHERE SupplierID = @id) AS Supplier_After,       -- 0
		   (SELECT COUNT(*) FROM dbo.SupplierPhone WHERE SupplierID = @id) AS Phones_After;    -- 0 (ON DELETE CASCADE)
ROLLBACK;
GO
-- failing calls: supplier with orders and items, unknown supplier
DECLARE @rc int;
EXEC @rc = dbo.sp_DeleteSupplier 1;
SELECT @rc AS HasOrders_Expect2, (SELECT COUNT(*) FROM dbo.Supplier WHERE SupplierID = 1) AS StillThere_Expect1;
EXEC @rc = dbo.sp_DeleteSupplier 999;
SELECT @rc AS NotFound_Expect3;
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

/* ---------- F3: free slots of a doctor ---------- */
PRINT '=== F3 fn_FreeSlots ===';
-- doctor 3 on Friday 2026-12-11: 10:00-16:00, 30 min slots, 11:00 is booked -> 11 of 12 slots
SELECT * FROM dbo.fn_FreeSlots(3, '2026-12-11', '2026-12-11') ORDER BY SlotStart;
SELECT
	(SELECT COUNT(*) FROM dbo.fn_FreeSlots(3, '2026-12-11', '2026-12-11')
	 WHERE SlotStart = '2026-12-11T11:00:00') AS BookedSlot_Expect0,
	(SELECT COUNT(*) FROM dbo.fn_FreeSlots(2, '2026-12-29', '2026-12-29')) AS DoctorOnLeave_Expect0,
	(SELECT COUNT(*) FROM dbo.fn_FreeSlots(3, '2027-01-04', '2027-01-04')) AS ScheduleExpired_Expect0,
	(SELECT COUNT(*) FROM dbo.fn_FreeSlots(4, '2026-12-07', '2026-12-13')) AS NotADoctor_Expect0;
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
PRINT '=== I3 UX_ExaminationDiagnosis ===';
-- the filtered unique index allows one primary diagnosis per examination
SELECT DiagnosisCode, IsPrimary FROM dbo.ExaminationDiagnosis WHERE ExaminationID = 1;   -- before
BEGIN TRY
	INSERT INTO dbo.ExaminationDiagnosis (DiagnosisCode, ExaminationID, IsPrimary) VALUES ('R51', 1, 1);
END TRY
BEGIN CATCH PRINT 'EXPECTED ERROR: ' + ERROR_MESSAGE(); END CATCH
SELECT COUNT(*) AS PrimaryDiagnoses_Expect1 FROM dbo.ExaminationDiagnosis WHERE ExaminationID = 1 AND IsPrimary = 1;
GO
-- valid: another secondary diagnosis is not in the index
BEGIN TRAN;
	INSERT INTO dbo.ExaminationDiagnosis (DiagnosisCode, ExaminationID, IsPrimary) VALUES ('R51', 1, 0);
	SELECT DiagnosisCode, IsPrimary FROM dbo.ExaminationDiagnosis WHERE ExaminationID = 1;
ROLLBACK;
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

PRINT '=== I5 IX_Appointment_PatientID ===';
-- appointments of one patient: the first step of F2
ALTER INDEX IX_Appointment_PatientID ON dbo.Appointment DISABLE;
SET STATISTICS IO ON;
SELECT AppointmentID FROM dbo.Appointment WHERE PatientID = 1;   -- before
SET STATISTICS IO OFF;
ALTER INDEX IX_Appointment_PatientID ON dbo.Appointment REBUILD;
SET STATISTICS IO ON;
SELECT AppointmentID FROM dbo.Appointment WHERE PatientID = 1;   -- after
SET STATISTICS IO OFF;
GO

/* ---------- Security: one allowed + one denied action per role ---------- */
PRINT '=== R1 roles: one allowed and denied actions per role ===';
PRINT '--- Role_Receptionist ---';
EXECUTE AS USER = 'receptionist_user';
SELECT TOP (3) PatientID, IdentityNo, FirstName, LastName FROM dbo.vw_PatientsWoIdNo ORDER BY PatientID;   -- allowed: masked
EXEC dbo.sp_SearchAppointments @PatientName = N'Al', @PageSize = 3;                                      -- allowed
BEGIN TRY SELECT TOP (3) IdentityNo FROM dbo.Patient; END TRY                                            -- denied: real identity numbers
BEGIN CATCH PRINT 'EXPECTED ERROR: ' + ERROR_MESSAGE(); END CATCH
BEGIN TRY SELECT TOP (3) * FROM dbo.fn_PatientHistory(1); END TRY                                        -- denied: health data
BEGIN CATCH PRINT 'EXPECTED ERROR: ' + ERROR_MESSAGE(); END CATCH
REVERT;
GO
-- allowed: postpone appointment 9 without any right to change the table directly
DECLARE @Tomorrow date = DATEADD(day, 1, SYSDATETIME());
DECLARE @Until date = DATEADD(day, 60, @Tomorrow);
DECLARE @Slot datetime2 = (SELECT MIN(SlotStart) FROM dbo.fn_FreeSlots(1, @Tomorrow, @Until));
DECLARE @rc int, @NewID int;
BEGIN TRAN;
	EXECUTE AS USER = 'receptionist_user';
	EXEC @rc = dbo.sp_PostponeAppointment 9, @Slot, @NewID OUTPUT;
	SELECT @rc AS PostponeByProcedure_Expect0;
	REVERT;
ROLLBACK;
EXECUTE AS USER = 'receptionist_user';
BEGIN TRY UPDATE dbo.Appointment SET Status = 'completed' WHERE AppointmentID = 9; END TRY               -- denied
BEGIN CATCH PRINT 'EXPECTED ERROR: ' + ERROR_MESSAGE(); END CATCH
REVERT;
GO

PRINT '--- Role_Doctor ---';
EXECUTE AS USER = 'doctor_user';
SELECT RecordType, Title, Detail, Flag FROM dbo.fn_PatientHistory(1) ORDER BY RecordDate, RecordType;     -- allowed
DECLARE @NewID int;
BEGIN TRY EXEC dbo.sp_IssueInvoice 1, 1, 4, @NewID OUTPUT; END TRY                                       -- denied
BEGIN CATCH PRINT 'EXPECTED ERROR: ' + ERROR_MESSAGE(); END CATCH
BEGIN TRY SELECT TOP (3) * FROM dbo.vw_InvoiceBalance; END TRY                                           -- revoked
BEGIN CATCH PRINT 'EXPECTED ERROR: ' + ERROR_MESSAGE(); END CATCH
REVERT;
GO

PRINT '--- Role_ClinicManager ---';
EXECUTE AS USER = 'manager_user';
SELECT * FROM dbo.vw_MonthlyIncome WHERE [Month] = 'TOTAL';                                              -- allowed
EXEC dbo.sp_ReceivablesPerInsurer @From = '2026-01-01', @To = '2026-12-31', @BranchID = 1;               -- allowed
BEGIN TRY SELECT TOP (3) Username, PasswordHash FROM dbo.UserAccount; END TRY                            -- denied
BEGIN CATCH PRINT 'EXPECTED ERROR: ' + ERROR_MESSAGE(); END CATCH
REVERT;
GO

PRINT '--- Role_App ---';
BEGIN TRAN;
	DECLARE @LastAudit int = ISNULL((SELECT MAX(AuditID) FROM dbo.AuditLog), 0);
	EXECUTE AS USER = 'app_user';
	UPDATE dbo.Appointment SET CheckedInAt = '2027-01-06T13:55:00' WHERE AppointmentID = 9;               -- allowed: check-in
	SELECT RecordID, Operation FROM dbo.AuditLog WHERE AuditID > @LastAudit;                              -- T1 wrote it
	REVERT;
ROLLBACK;
EXECUTE AS USER = 'app_user';
BEGIN TRY DELETE FROM dbo.Patient WHERE PatientID = 8; END TRY                                           -- denied
BEGIN CATCH PRINT 'EXPECTED ERROR: ' + ERROR_MESSAGE(); END CATCH
BEGIN TRY UPDATE dbo.AuditLog SET Operation = 'DELETE'; END TRY                                          -- denied
BEGIN CATCH PRINT 'EXPECTED ERROR: ' + ERROR_MESSAGE(); END CATCH
REVERT;
GO
SELECT USER_NAME() AS CurrentUser_ExpectDbo;   -- every EXECUTE AS was reverted
GO

/* ---------- Constraints not captured by the diagram: every violation is rejected ---------- */
PRINT '=== C1 BR-27 date orderings (CK_StaffLeave_EndAfterStart, CK_DoctorSchedule_ValidDates, CK_InsurancePolicy_ValidDates) ===';
BEGIN TRY
	INSERT INTO dbo.StaffLeave (StartDate, StaffID, EndDate) VALUES ('2028-01-05', 1, '2028-01-01');   -- ends before it starts
END TRY
BEGIN CATCH PRINT 'EXPECTED ERROR: ' + ERROR_MESSAGE(); END CATCH
BEGIN TRY
	UPDATE dbo.DoctorSchedule SET ValidTo = '2020-01-01' WHERE ScheduleID = 1;                         -- before ValidFrom
END TRY
BEGIN CATCH PRINT 'EXPECTED ERROR: ' + ERROR_MESSAGE(); END CATCH
BEGIN TRY
	UPDATE dbo.InsurancePolicy SET ValidTo = '2020-01-01' WHERE PatientID = 1;                         -- before ValidFrom
END TRY
BEGIN CATCH PRINT 'EXPECTED ERROR: ' + ERROR_MESSAGE(); END CATCH
SELECT (SELECT COUNT(*) FROM dbo.StaffLeave WHERE EndDate < StartDate) AS WrongLeaves_Expect0,
	   (SELECT COUNT(*) FROM dbo.InsurancePolicy WHERE ValidTo < ValidFrom) AS WrongPolicies_Expect0,
	   (SELECT COUNT(*) FROM dbo.DoctorSchedule WHERE ValidTo < ValidFrom) AS WrongSchedules_Expect0;
GO

PRINT '=== C2 BR-16 sending and receiving branch are different (CK_StockTransfer_DifferentBranches) ===';
BEGIN TRY
	INSERT INTO dbo.StockTransfer (TransferDate, Status, FromBranchID, ToBranchID, InitiatedByStaffID)
	VALUES ('2026-12-22', 'requested', 1, 1, 6);
END TRY
BEGIN CATCH PRINT 'EXPECTED ERROR: ' + ERROR_MESSAGE(); END CATCH
SELECT COUNT(*) AS SameBranchTransfers_Expect0 FROM dbo.StockTransfer WHERE FromBranchID = ToBranchID;
GO

PRINT '=== C3 BR-17, BR-18 no double booking, inside the schedule, not on leave (P1 with F3) ===';
-- first free future slot of doctor 3; return code 2 = rejected, no free slot at this time
DECLARE @Tomorrow date = DATEADD(day, 1, SYSDATETIME());
DECLARE @Until date = DATEADD(day, 60, @Tomorrow);
DECLARE @Slot datetime2 = (SELECT MIN(SlotStart) FROM dbo.fn_FreeSlots(3, @Tomorrow, @Until));
DECLARE @SlotDay date = @Slot;
DECLARE @Night datetime2 = DATEADD(hour, 3, CAST(@SlotDay AS datetime2));   -- 03:00 on a working day
DECLARE @rc int, @FirstID int, @NewID int;
SELECT COUNT(*) AS AppointmentsBefore FROM dbo.Appointment;
EXEC @rc = dbo.sp_BookAppointment 1, 3, @Night, 'phone', NULL, @NewID OUTPUT;
SELECT @rc AS OutsideWorkingHours_Expect2;
INSERT INTO dbo.StaffLeave (StartDate, StaffID, EndDate, Reason) VALUES (@SlotDay, 3, @SlotDay, 'other');
EXEC @rc = dbo.sp_BookAppointment 1, 3, @Slot, 'phone', NULL, @NewID OUTPUT;
SELECT @rc AS DoctorOnLeave_Expect2;
DELETE FROM dbo.StaffLeave WHERE StaffID = 3 AND StartDate = @SlotDay;                                 -- clean up
EXEC @rc = dbo.sp_BookAppointment 8, 3, @Slot, 'phone', NULL, @FirstID OUTPUT;
SELECT @rc AS FirstBooking_Expect0;
EXEC @rc = dbo.sp_BookAppointment 1, 3, @Slot, 'phone', NULL, @NewID OUTPUT;
SELECT @rc AS DoubleBooking_Expect2;
DELETE FROM dbo.Appointment WHERE AppointmentID = @FirstID;                                            -- clean up
SELECT COUNT(*) AS AppointmentsAfter_Same FROM dbo.Appointment;
GO

PRINT '=== C4 BR-23 one primary diagnosis per examination (UX_ExaminationDiagnosis) ===';
-- the secondary diagnosis of examination 1 cannot become a second primary one
BEGIN TRY
	UPDATE dbo.ExaminationDiagnosis SET IsPrimary = 1 WHERE ExaminationID = 1 AND IsPrimary = 0;
END TRY
BEGIN CATCH PRINT 'EXPECTED ERROR: ' + ERROR_MESSAGE(); END CATCH
SELECT COUNT(*) AS PrimaryDiagnoses_Expect1 FROM dbo.ExaminationDiagnosis WHERE ExaminationID = 1 AND IsPrimary = 1;
GO

PRINT '=== C5 BR-26 payments cannot exceed the patient share (T3) ===';
-- invoice 1 is fully paid (455.00), even 1.00 more is too much
BEGIN TRY
	INSERT INTO dbo.InvoicePayment (PaidAt, InvoiceID, Amount, Method) VALUES ('2026-12-20T12:00:00', 1, 1.00, 'cash');
END TRY
BEGIN CATCH PRINT 'EXPECTED ERROR: ' + ERROR_MESSAGE(); END CATCH
SELECT PatientShare, Paid, Remaining AS Remaining_Expect0 FROM dbo.vw_InvoiceBalance WHERE InvoiceID = 1;
GO

PRINT '=== C6 BR-28 a branch cannot send more than it has, stock is never negative (P5, CK_BranchStock_PosQuantity) ===';
-- item 5: ask branch 2 for 1 more than it has
DECLARE @T int, @Qty decimal(10,2) = (SELECT QuantityOnHand FROM dbo.BranchStock WHERE BranchID = 2 AND ItemID = 5);
SELECT @Qty AS StockBefore;
INSERT INTO dbo.StockTransfer (TransferDate, Status, FromBranchID, ToBranchID, InitiatedByStaffID)
VALUES ('2026-12-22', 'requested', 2, 1, 6);
SET @T = SCOPE_IDENTITY();
INSERT INTO dbo.StockTransferItem (TransferID, ItemID, Quantity) VALUES (@T, 5, @Qty + 1);
BEGIN TRY EXEC dbo.sp_CompleteStockTransfer @TransferID = @T; END TRY
BEGIN CATCH PRINT 'EXPECTED ERROR: ' + ERROR_MESSAGE(); END CATCH
DELETE FROM dbo.StockTransfer WHERE TransferID = @T;                                                   -- clean up (items cascade)
-- a direct update cannot make it negative either
BEGIN TRY UPDATE dbo.BranchStock SET QuantityOnHand = -1 WHERE BranchID = 2 AND ItemID = 5; END TRY
BEGIN CATCH PRINT 'EXPECTED ERROR: ' + ERROR_MESSAGE(); END CATCH
SELECT QuantityOnHand AS StockAfter_Same FROM dbo.BranchStock WHERE BranchID = 2 AND ItemID = 5;
GO
