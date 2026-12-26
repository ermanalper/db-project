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
	SET NOCOUNT ON;

	-- one row per branch and item: two orders can deliver the same item to the same branch
	DECLARE @Diff TABLE (BranchID int, ItemID int, Qty decimal(12,2));
	INSERT INTO @Diff
	SELECT po.DeliveryBranchID, i.ItemID, SUM(ISNULL(i.ReceivedQty, 0) - ISNULL(d.ReceivedQty, 0))
	FROM Inserted i
	JOIN Deleted d ON d.PurchaseOrderID = i.PurchaseOrderID AND d.ItemID = i.ItemID
	JOIN PurchaseOrder po ON po.PurchaseOrderID = i.PurchaseOrderID
	GROUP BY po.DeliveryBranchID, i.ItemID
	HAVING SUM(ISNULL(i.ReceivedQty, 0) - ISNULL(d.ReceivedQty, 0)) <> 0;

	UPDATE bs
	SET bs.QuantityOnHand = bs.QuantityOnHand + x.Qty
	FROM BranchStock bs
	JOIN @Diff x ON x.BranchID = bs.BranchID AND x.ItemID = bs.ItemID;

	-- first delivery of an item that the branch does not have yet
	INSERT INTO BranchStock (BranchID, ItemID, QuantityOnHand, CriticalLevel)
	SELECT x.BranchID, x.ItemID, x.Qty, 0
	FROM @Diff x
	WHERE NOT EXISTS (SELECT 1 FROM BranchStock bs WHERE bs.BranchID = x.BranchID AND bs.ItemID = x.ItemID);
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

-- T2: BR-22 an examination needs a checked-in appointment and completes it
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

	-- the examination completes the appointment
	UPDATE a SET Status = 'completed'
	FROM dbo.Appointment a
	JOIN inserted i ON i.AppointmentID = a.AppointmentID
	WHERE a.Status = 'scheduled';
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

-- T6: BR-17, BR-18 an active appointment is on a free slot of the schedule and not in a leave
CREATE OR ALTER TRIGGER dbo.tr_Appointment_ValidSlot
ON dbo.Appointment
AFTER INSERT, UPDATE
AS
BEGIN
	SET NOCOUNT ON;

	-- only new, moved or re-activated appointments (check-in or no-show changes are not checked again)
	DECLARE @New TABLE (AppointmentID int, StaffID int, ScheduleID int, StartAt datetime2);
	INSERT INTO @New
	SELECT i.AppointmentID, ds.StaffID, i.ScheduleID, i.AppointmentStart
	FROM inserted i
	JOIN dbo.DoctorSchedule ds ON ds.ScheduleID = i.ScheduleID
	LEFT JOIN deleted d ON d.AppointmentID = i.AppointmentID
	WHERE i.Status <> 'cancelled'
	  AND (d.AppointmentID IS NULL OR d.Status = 'cancelled'
		   OR d.AppointmentStart <> i.AppointmentStart OR d.ScheduleID <> i.ScheduleID);

	IF EXISTS (
		SELECT 1
		FROM @New n
		JOIN dbo.DoctorSchedule ds ON ds.ScheduleID = n.ScheduleID
		CROSS APPLY (SELECT CAST(n.StartAt AS date) AS Day,
							DATEDIFF(second, ds.StartTime, CAST(n.StartAt AS time)) AS FromStart) x
		WHERE DATEDIFF(day, '19000101', x.Day) % 7 + 1 <> ds.WeekDay -- 1 = Monday
		   OR x.Day < ds.ValidFrom OR x.Day > ds.ValidTo
		   OR x.FromStart < 0
		   OR x.FromStart % (ds.SlotMinutes * 60) <> 0               -- not a slot start
		   OR x.FromStart + ds.SlotMinutes * 60 > DATEDIFF(second, ds.StartTime, ds.EndTime)
		   OR EXISTS (SELECT 1 FROM dbo.StaffLeave l
					  WHERE l.StaffID = n.StaffID AND x.Day BETWEEN l.StartDate AND l.EndDate)
	)
	BEGIN
		ROLLBACK TRANSACTION;
		THROW 50018, 'BR-18: the appointment is not on a slot of the schedule or the doctor is on leave.', 1;
	END

	IF EXISTS (
		SELECT 1
		FROM @New n
		JOIN dbo.DoctorSchedule ds ON ds.StaffID = n.StaffID
		JOIN dbo.Appointment a ON a.ScheduleID = ds.ScheduleID AND a.AppointmentStart = n.StartAt
		WHERE a.AppointmentID <> n.AppointmentID AND a.Status <> 'cancelled'
	)
	BEGIN
		ROLLBACK TRANSACTION;
		THROW 50017, 'BR-17: the doctor already has an appointment at this time.', 1;
	END
END;
GO

-- T7: BR-19 only doctors have schedule blocks
CREATE OR ALTER TRIGGER dbo.tr_DoctorSchedule_OnlyDoctors
ON dbo.DoctorSchedule
AFTER INSERT, UPDATE
AS
BEGIN
	SET NOCOUNT ON;
	IF UPDATE(StaffID) AND EXISTS (
		SELECT 1 FROM inserted i
		JOIN dbo.Staff s ON s.StaffID = i.StaffID
		WHERE s.StaffType <> 'doctor')
	BEGIN
		ROLLBACK TRANSACTION;
		THROW 50019, 'BR-19: only a doctor can have a schedule.', 1;
	END
END;
GO

-- T8: BR-09, BR-19 a branch manager is a clinic manager who works in that branch
CREATE OR ALTER TRIGGER dbo.tr_Branch_ManagerWorksThere
ON dbo.Branch
AFTER INSERT, UPDATE
AS
BEGIN
	SET NOCOUNT ON;
	IF UPDATE(ManagerStaffID) AND EXISTS (
		SELECT 1 FROM inserted i
		JOIN dbo.Staff s ON s.StaffID = i.ManagerStaffID
		WHERE s.BranchID <> i.BranchID OR s.StaffType <> 'clinic_manager')
	BEGIN
		ROLLBACK TRANSACTION;
		THROW 50009, 'BR-09/BR-19: the manager must be a clinic manager who works in this branch.', 1;
	END
END;
GO

-- T9: BR-21 room type fits the procedure type, room and device are in the same branch
--     BR-20 the device is active and not in maintenance; room, device and doctor are free
CREATE OR ALTER TRIGGER dbo.tr_Procedure_RoomAndDevice
ON dbo.[Procedure]
AFTER INSERT, UPDATE
AS
BEGIN
	SET NOCOUNT ON;
	IF (UPDATE(ServiceID) OR UPDATE(BranchID) OR UPDATE(RoomNo) OR UPDATE(DeviceID)) AND EXISTS (
		SELECT 1 FROM inserted i
		JOIN dbo.ProcedureType pt ON pt.ServiceID = i.ServiceID
		JOIN dbo.Room r   ON r.BranchID = i.BranchID AND r.RoomNo = i.RoomNo
		JOIN dbo.Device d ON d.DeviceID = i.DeviceID
		WHERE r.RoomType <> pt.RequiredRoomType
		   OR d.BranchID IS NULL OR d.BranchID <> i.BranchID)
	BEGIN
		ROLLBACK TRANSACTION;
		THROW 50021, 'BR-21: wrong room type, or the device is not in the branch of the room.', 1;
	END

	-- BR-20: only new, moved or re-activated procedures (a later device fault does not block old ones)
	DECLARE @New TABLE (ProcedureID int);
	INSERT INTO @New
	SELECT i.ProcedureID
	FROM inserted i
	LEFT JOIN deleted d ON d.ProcedureID = i.ProcedureID
	WHERE i.Status <> 'cancelled'
	  AND (d.ProcedureID IS NULL OR d.Status = 'cancelled' OR d.DeviceID <> i.DeviceID
		   OR d.BranchID <> i.BranchID OR d.RoomNo <> i.RoomNo OR d.PerformedByStaffID <> i.PerformedByStaffID
		   OR d.ScheduledStart <> i.ScheduledStart OR d.ScheduledEnd <> i.ScheduledEnd);

	IF EXISTS (
		SELECT 1 FROM @New n
		JOIN dbo.[Procedure] p ON p.ProcedureID = n.ProcedureID
		JOIN dbo.Device d ON d.DeviceID = p.DeviceID
		WHERE d.Status <> 'active'
		   OR EXISTS (SELECT 1 FROM dbo.DeviceMaintenance m
					  WHERE m.DeviceID = p.DeviceID -- open maintenance has no end yet (same as P12)
						AND CAST(p.ScheduledStart AS date) BETWEEN m.ScheduledDate AND ISNULL(m.CompletedDate, '9999-12-31')))
	BEGIN
		ROLLBACK TRANSACTION;
		THROW 50020, 'BR-20: the device is not active or is in maintenance on that day.', 1;
	END

	IF EXISTS (
		SELECT 1 FROM @New n
		JOIN dbo.[Procedure] p ON p.ProcedureID = n.ProcedureID
		JOIN dbo.[Procedure] o ON o.ProcedureID <> p.ProcedureID AND o.Status <> 'cancelled'
			AND o.ScheduledStart < p.ScheduledEnd AND p.ScheduledStart < o.ScheduledEnd
		WHERE o.DeviceID = p.DeviceID OR o.PerformedByStaffID = p.PerformedByStaffID
		   OR (o.BranchID = p.BranchID AND o.RoomNo = p.RoomNo))
	BEGIN
		ROLLBACK TRANSACTION;
		THROW 50020, 'BR-20: the room, the device or the doctor has another procedure at this time.', 1;
	END
END;
GO

-- T10: BR-25 the charged insurer has a policy of the patient that is valid on the examination day
CREATE OR ALTER TRIGGER dbo.tr_Invoice_ValidPolicy
ON dbo.Invoice
AFTER INSERT, UPDATE
AS
BEGIN
	SET NOCOUNT ON;
	IF (UPDATE(CompanyID) OR UPDATE(ExaminationID)) AND EXISTS (
		SELECT 1 FROM inserted i
		JOIN dbo.Examination e ON e.ExaminationID = i.ExaminationID
		JOIN dbo.Appointment a ON a.AppointmentID = e.AppointmentID
		WHERE i.CompanyID IS NOT NULL
		  AND NOT EXISTS (SELECT 1 FROM dbo.InsurancePolicy p
						  WHERE p.PatientID = a.PatientID AND p.CompanyID = i.CompanyID
							AND CAST(e.StartedAt AS date) BETWEEN p.ValidFrom AND p.ValidTo))
	BEGIN
		ROLLBACK TRANSACTION;
		THROW 50025, 'BR-25: the patient has no valid policy with this insurer on the examination day.', 1;
	END
END;
GO

-- T11, T12: BR-12 a service is a lab test or a procedure type, never both (disjoint subtypes)
CREATE OR ALTER TRIGGER dbo.tr_ProcedureType_NotLabTest
ON dbo.ProcedureType
AFTER INSERT, UPDATE
AS
BEGIN
	SET NOCOUNT ON;
	IF EXISTS (SELECT 1 FROM inserted i JOIN dbo.LabTest lt ON lt.ServiceID = i.ServiceID)
	BEGIN
		ROLLBACK TRANSACTION;
		THROW 50012, 'BR-12: this service is already a lab test.', 1;
	END
END;
GO
CREATE OR ALTER TRIGGER dbo.tr_LabTest_NotProcedureType
ON dbo.LabTest
AFTER INSERT, UPDATE
AS
BEGIN
	SET NOCOUNT ON;
	IF EXISTS (SELECT 1 FROM inserted i JOIN dbo.ProcedureType pt ON pt.ServiceID = i.ServiceID)
	BEGIN
		ROLLBACK TRANSACTION;
		THROW 50012, 'BR-12: this service is already a procedure type.', 1;
	END
END;
GO

-- T13: BR-30 schedule blocks of the same doctor do not overlap, even in different branches
CREATE OR ALTER TRIGGER dbo.tr_DoctorSchedule_NoOverlap
ON dbo.DoctorSchedule
AFTER INSERT, UPDATE
AS
BEGIN
	SET NOCOUNT ON;
	IF EXISTS (
		SELECT 1 FROM inserted i
		JOIN dbo.DoctorSchedule ds ON ds.StaffID = i.StaffID AND ds.WeekDay = i.WeekDay AND ds.ScheduleID <> i.ScheduleID
		WHERE i.StartTime < ds.EndTime AND ds.StartTime < i.EndTime
		  AND i.ValidFrom <= ISNULL(ds.ValidTo, '9999-12-31') -- ValidTo NULL = no end date
		  AND ds.ValidFrom <= ISNULL(i.ValidTo, '9999-12-31'))
	BEGIN
		ROLLBACK TRANSACTION;
		THROW 50030, 'BR-30: the doctor already has a schedule block at this time.', 1;
	END
END;
GO
