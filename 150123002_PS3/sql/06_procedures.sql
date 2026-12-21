/* 06_procedures.sql
   P1-P10. Use CREATE OR ALTER PROCEDURE. Transactional ones: SET XACT_ABORT ON; BEGIN TRY ... BEGIN TRAN ... COMMIT ... END TRY BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
   The current database is already $(DbName) (set by 01_create_database.sql). Do not add USE statements. */

CREATE OR ALTER PROCEDURE dbo.sp_BookAppointment
	@PatientID int,
	@DoctorID int,
	@AppointmentStart datetime2,
	@Channel varchar(20),
	@RegisteredByStaffID int = NULL,
	@AppointmentID int OUTPUT
AS
BEGIN
	SET XACT_ABORT ON;
	SET @AppointmentID = NULL;

	IF @AppointmentStart <= SYSDATETIME()
		RETURN 1; -- past time

	DECLARE @ScheduleID int;

	SET TRANSACTION ISOLATION LEVEL SERIALIZABLE;
	BEGIN TRY
		BEGIN TRAN;

		-- F3 checks the schedule, the slot boundaries, leave, inactive doctor and booked slots
		SELECT @ScheduleID = f.ScheduleID
		FROM dbo.fn_FreeSlots(@DoctorID, CAST(@AppointmentStart AS date), CAST(@AppointmentStart AS date)) f
		WHERE f.SlotStart = @AppointmentStart;

		IF @ScheduleID IS NULL
		BEGIN
			ROLLBACK;
			RETURN 2; -- no free slot at this time
		END;

		-- lock the slot so that two users cannot book it at the same moment
		IF EXISTS (SELECT 1 FROM dbo.Appointment WITH (UPDLOCK, HOLDLOCK)
				   WHERE ScheduleID = @ScheduleID AND AppointmentStart = @AppointmentStart
					 AND Status <> 'cancelled')
		BEGIN
			ROLLBACK;
			RETURN 2;
		END;

		INSERT INTO dbo.Appointment (AppointmentStart, BookedAt, Channel, PatientID, ScheduleID, RegisteredByStaffID)
		VALUES (@AppointmentStart, SYSDATETIME(), @Channel, @PatientID, @ScheduleID, @RegisteredByStaffID);

		SET @AppointmentID = SCOPE_IDENTITY();

		COMMIT;
		RETURN 0; -- success
	END TRY
	BEGIN CATCH
		IF @@TRANCOUNT > 0 ROLLBACK;
		THROW;
	END CATCH;
END
GO

CREATE OR ALTER PROCEDURE dbo.sp_PostponeAppointment
	@AppointmentID int,
	@PostponedDateTime datetime2,
	@NewAppointmentID int OUTPUT
AS
BEGIN
	SET NOCOUNT ON;
	SET XACT_ABORT ON;
	SET @NewAppointmentID = NULL;

	IF @PostponedDateTime <= SYSDATETIME()
		RETURN 1; -- past time

	DECLARE @DoctorID int, @PatientID int, @Channel varchar(20), @RegisteredByStaffID int, @ScheduleID int;

	SET TRANSACTION ISOLATION LEVEL SERIALIZABLE;
	BEGIN TRY
		BEGIN TRAN;

		-- the old appointment must still be scheduled
		SELECT @DoctorID = ds.StaffID, @PatientID = a.PatientID,
			   @Channel = a.Channel, @RegisteredByStaffID = a.RegisteredByStaffID
		FROM dbo.Appointment a WITH (UPDLOCK)
		JOIN dbo.DoctorSchedule ds ON ds.ScheduleID = a.ScheduleID
		WHERE a.AppointmentID = @AppointmentID AND a.Status = 'scheduled';

		IF @DoctorID IS NULL
		BEGIN
			ROLLBACK;
			RETURN 3; -- appointment not found or not scheduled
		END;

		-- same doctor, new time must be a free slot (F3)
		SELECT @ScheduleID = f.ScheduleID
		FROM dbo.fn_FreeSlots(@DoctorID, CAST(@PostponedDateTime AS date), CAST(@PostponedDateTime AS date)) f
		WHERE f.SlotStart = @PostponedDateTime;

		IF @ScheduleID IS NULL
			OR EXISTS (SELECT 1 FROM dbo.Appointment WITH (UPDLOCK, HOLDLOCK)
					   WHERE ScheduleID = @ScheduleID AND AppointmentStart = @PostponedDateTime
						 AND Status <> 'cancelled')
		BEGIN
			ROLLBACK;
			RETURN 2; -- no free slot at this time
		END;

		-- cancel the old one
		UPDATE dbo.Appointment
		SET Status = 'cancelled', CancelledAt = SYSDATETIME(), CancelReason = 'rescheduled'
		WHERE AppointmentID = @AppointmentID;

		-- the new one points to the old one (V7 follows this chain)
		INSERT INTO dbo.Appointment (AppointmentStart, BookedAt, Channel, PatientID, ScheduleID, RegisteredByStaffID, RescheduledFromID)
		VALUES (@PostponedDateTime, SYSDATETIME(), @Channel, @PatientID, @ScheduleID, @RegisteredByStaffID, @AppointmentID);

		SET @NewAppointmentID = SCOPE_IDENTITY();

		COMMIT;
		RETURN 0; -- success
	END TRY
	BEGIN CATCH
		IF @@TRANCOUNT > 0 ROLLBACK;
		THROW;
	END CATCH;
END
GO

CREATE OR ALTER PROCEDURE dbo.sp_IssueInvoice
	@ExaminationID int,
	@ConsultationServiceID int,
	@StaffID int,
	@InvoiceID int OUTPUT
AS
BEGIN
	SET NOCOUNT ON;
	SET XACT_ABORT ON;

	BEGIN TRY
		BEGIN TRAN;

		-- the patient's policy that is valid on the examination day (NULL = no insurance)
		DECLARE @CompanyID int = (
			SELECT TOP 1 p.CompanyID
			FROM dbo.Examination e
			JOIN dbo.Appointment a ON a.AppointmentID = e.AppointmentID
			JOIN dbo.InsurancePolicy p ON p.PatientID = a.PatientID
			WHERE e.ExaminationID = @ExaminationID
			  AND CAST(e.StartedAt AS date) BETWEEN p.ValidFrom AND p.ValidTo);

		INSERT INTO dbo.Invoice (IssuedAt, ClaimStatus, ExaminationID, CompanyID, PreparedByStaffID)
		VALUES (SYSDATETIME(), CASE WHEN @CompanyID IS NOT NULL THEN 'not_submitted' END,
				@ExaminationID, @CompanyID, @StaffID);

		SET @InvoiceID = SCOPE_IDENTITY();

		-- consultation + lab tests + performed procedures, priced now, insurer pays its coverage percent
		INSERT INTO dbo.InvoiceLine (InvoiceID, ServiceID, Quantity, UnitPrice, InsurerShare)
		SELECT @InvoiceID, s.ServiceID, COUNT(*), s.CurrentPrice,
			   COUNT(*) * s.CurrentPrice * ISNULL(c.CoveragePercent, 0) / 100
		FROM (SELECT @ConsultationServiceID AS ServiceID
			  UNION ALL SELECT ServiceID FROM dbo.LabRequest WHERE ExaminationID = @ExaminationID
			  UNION ALL SELECT ServiceID FROM dbo.[Procedure] WHERE ExaminationID = @ExaminationID AND Status = 'performed') x
		JOIN dbo.[Service] s ON s.ServiceID = x.ServiceID
		LEFT JOIN dbo.Coverage c ON c.CompanyID = @CompanyID AND c.ServiceID = s.ServiceID
		GROUP BY s.ServiceID, s.CurrentPrice, c.CoveragePercent;

		COMMIT;
		RETURN 0;
	END TRY
	BEGIN CATCH
		IF @@TRANCOUNT > 0 ROLLBACK;
		THROW;
	END CATCH;
END
GO

CREATE OR ALTER PROCEDURE dbo.sp_ReceiveOrder
	@PurchaseOrderID int,
	@ItemID int,
	@Qty decimal(10,2) -- amount that arrived now
AS
BEGIN
	SET NOCOUNT ON;
	SET XACT_ABORT ON;

	BEGIN TRY
		BEGIN TRAN;

		IF NOT EXISTS (SELECT 1 FROM dbo.PurchaseOrder WITH (UPDLOCK)
					   WHERE PurchaseOrderID = @PurchaseOrderID AND Status IN ('sent', 'partially_received'))
		BEGIN
			ROLLBACK;
			RETURN 1; -- order not found, draft, cancelled or already received
		END;

		-- stock is not changed here: T4 adds the difference to BranchStock
		UPDATE dbo.PurchaseOrderLine
		SET ReceivedQty = ISNULL(ReceivedQty, 0) + @Qty, ReceivedAt = SYSDATETIME()
		WHERE PurchaseOrderID = @PurchaseOrderID AND ItemID = @ItemID;

		IF @@ROWCOUNT = 0
		BEGIN
			ROLLBACK;
			RETURN 2; -- item is not in this order
		END;

		-- received when every line is complete
		UPDATE dbo.PurchaseOrder
		SET Status = CASE WHEN EXISTS (SELECT 1 FROM dbo.PurchaseOrderLine
									   WHERE PurchaseOrderID = @PurchaseOrderID
										 AND ISNULL(ReceivedQty, 0) < OrderedQty)
						  THEN 'partially_received' ELSE 'received' END
		WHERE PurchaseOrderID = @PurchaseOrderID;

		COMMIT;
		RETURN 0;
	END TRY
	BEGIN CATCH
		IF @@TRANCOUNT > 0 ROLLBACK;
		THROW;
	END CATCH;
END
GO
