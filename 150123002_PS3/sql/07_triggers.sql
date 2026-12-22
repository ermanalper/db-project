/* 07_triggers.sql
   T1-T4. Set-based: always JOIN inserted/deleted, never SELECT @x = col FROM inserted.
   The current database is already $(DbName) (set by 01_create_database.sql). Do not add USE statements. */

-- T4
GO

CREATE OR ALTER TRIGGER tr_IncrementStockOnDelivery
ON PurchaseOrderLine
AFTER UPDATE
AS
BEGIN
	UPDATE bs
	SET bs.QuantityOnHand = bs.QuantityOnHand + ISNULL(i.ReceivedQty, 0) - ISNULL(d.ReceivedQty, 0)
	FROM BranchStock bs
	JOIN Inserted i ON i.ItemID = bs.ItemID
	JOIN Deleted d ON d.PurchaseOrderID = i.PurchaseOrderID AND d.ItemID = i.ItemID
	JOIN PurchaseOrder po ON po.PurchaseOrderID = i.PurchaseOrderID
	WHERE bs.BranchID = po.DeliveryBranchID
END

GO

-- T5
CREATE OR ALTER TRIGGER tr_SoftDeleteStaff
ON Staff
INSTEAD OF DELETE
AS
BEGIN
	UPDATE s 
	SET s.IsActive = 0
	FROM Staff s
	JOIN deleted d on d.StaffID = s.StaffID
END

GO


-- T1: audit of Appointment changes (old/new row as JSON)
CREATE OR ALTER TRIGGER dbo.tr_Appointment_Audit
ON dbo.Appointment
AFTER UPDATE, DELETE
AS
BEGIN
	SET NOCOUNT ON;
	IF NOT EXISTS (SELECT 1 FROM deleted) RETURN;   -- statement touched no rows

	INSERT INTO dbo.AuditLog (TableName, RecordID, Operation, OldValue, NewValue)
	SELECT
		'Appointment',
		CAST(d.AppointmentID AS varchar(50)),
		CASE WHEN i.AppointmentID IS NULL THEN 'DELETE' ELSE 'UPDATE' END,
		(SELECT d.AppointmentStart, d.Status, d.Channel, d.CheckedInAt, d.CancelledAt,
				d.CancelReason, d.PatientID, d.ScheduleID, d.RescheduledFromID
		 FOR JSON PATH, WITHOUT_ARRAY_WRAPPER, INCLUDE_NULL_VALUES),
		CASE WHEN i.AppointmentID IS NULL THEN NULL
			 ELSE (SELECT i.AppointmentStart, i.Status, i.Channel, i.CheckedInAt, i.CancelledAt,
						  i.CancelReason, i.PatientID, i.ScheduleID, i.RescheduledFromID
				   FOR JSON PATH, WITHOUT_ARRAY_WRAPPER, INCLUDE_NULL_VALUES) END
	FROM deleted d
	LEFT JOIN inserted i ON i.AppointmentID = d.AppointmentID;
END;
GO

-- T2: BR-22 an examination needs a checked-in appointment
CREATE OR ALTER TRIGGER dbo.tr_Examination_RequiresCheckIn
ON dbo.Examination
AFTER INSERT, UPDATE
AS
BEGIN
	SET NOCOUNT ON;
	IF NOT EXISTS (SELECT 1 FROM inserted) RETURN;

	IF EXISTS (
		SELECT 1
		FROM inserted i
		JOIN dbo.Appointment a ON a.AppointmentID = i.AppointmentID
		WHERE a.CheckedInAt IS NULL
		   OR a.Status IN ('cancelled', 'no_show')
		   OR i.StartedAt < a.CheckedInAt
	)
	BEGIN
		ROLLBACK TRANSACTION;
		THROW 50022, 'BR-22: an examination needs a checked-in appointment and cannot start before check-in.', 1;
	END
END;
GO


-- T3: BR-26 payments of an invoice cannot exceed the patient share
CREATE OR ALTER TRIGGER dbo.tr_InvoicePayment_NotAbovePatientShare
ON dbo.InvoicePayment
AFTER INSERT, UPDATE
AS
BEGIN
	SET NOCOUNT ON;
	IF NOT EXISTS (SELECT 1 FROM inserted) RETURN;

	-- the new rows are already in the table, so SUM includes them
	IF EXISTS (
		SELECT 1
		FROM (SELECT DISTINCT InvoiceID FROM inserted) x
		CROSS APPLY (SELECT SUM(p.Amount) AS Paid
					 FROM dbo.InvoicePayment p WHERE p.InvoiceID = x.InvoiceID) pay
		CROSS APPLY (SELECT ISNULL(SUM(l.PatientShare), 0) AS Due
					 FROM dbo.InvoiceLine l WHERE l.InvoiceID = x.InvoiceID) due
		WHERE pay.Paid > due.Due
	)
	BEGIN
		ROLLBACK TRANSACTION;
		THROW 50026, 'BR-26: total payments of an invoice cannot exceed the patient share.', 1;
	END
END;
GO