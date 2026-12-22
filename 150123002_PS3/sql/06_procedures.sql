/* 06_procedures.sql
   P1-P10. Use CREATE OR ALTER PROCEDURE. Transactional ones: SET XACT_ABORT ON; BEGIN TRY ... BEGIN TRAN ... COMMIT ... END TRY BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
   The current database is already $(DbName) (set by 01_create_database.sql). Do not add USE statements. */
GO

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
 -- p9
CREATE OR ALTER PROCEDURE dbo.sp_ReceivablesPerInsurer
	@From date,
	@To date,
	@BranchID int = NULL -- NULL = all branches
AS
BEGIN
	SET NOCOUNT ON;

	-- one row per invoice first, so InsurerPaidAmount is not counted once per line
	WITH InvoiceTotals AS (
		SELECT i.InvoiceID, i.CompanyID, i.ClaimStatus,
			   ISNULL(i.InsurerPaidAmount, 0) AS Paid,
			   (SELECT SUM(l.InsurerShare) FROM dbo.InvoiceLine l WHERE l.InvoiceID = i.InvoiceID) AS Due
		FROM dbo.Invoice i
		JOIN dbo.Examination e ON e.ExaminationID = i.ExaminationID
		JOIN dbo.Appointment a ON a.AppointmentID = e.AppointmentID
		JOIN dbo.DoctorSchedule ds ON ds.ScheduleID = a.ScheduleID
		WHERE i.CompanyID IS NOT NULL
		  AND i.IssuedAt >= @From AND i.IssuedAt < DATEADD(day, 1, @To)
		  AND (@BranchID IS NULL OR ds.BranchID = @BranchID)
	)
	SELECT c.CompanyID,
		   c.Name AS Insurer,
		   COUNT(*) AS Invoices,
		   SUM(CASE WHEN t.ClaimStatus = 'not_submitted' THEN 1 ELSE 0 END) AS NotSubmitted,
		   SUM(t.Due) AS InsurerShare,
		   SUM(t.Paid) AS PaidByInsurer,
		   SUM(t.Due - t.Paid) AS Receivable
	FROM InvoiceTotals t
	JOIN dbo.InsuranceCompany c ON c.CompanyID = t.CompanyID
	GROUP BY c.CompanyID, c.Name
	ORDER BY Receivable DESC;
END
GO

-- p10
CREATE OR ALTER PROCEDURE dbo.sp_MostExaminedDiagnosis
	@From date,
	@To date,
	@BranchID int
AS
BEGIN
	SELECT ed.DiagnosisCode, COUNT(ed.DiagnosisCode) AS DiagnosedCount
	FROM ExaminationDiagnosis ed
	JOIN Examination e ON e.ExaminationID = ed.ExaminationID
	JOIN Appointment a on a.AppointmentID = e.AppointmentID
	JOIN DoctorSchedule ds on ds.ScheduleID = a.ScheduleID
	JOIN Staff s on s.StaffID = ds.StaffID
	JOIN Branch b ON b.BranchID = s.BranchID
	WHERE e.StartedAt >= @From AND e.StartedAt < DATEADD(day, 1, @To) AND
		(@BranchID IS NULL OR ds.BranchID = @BranchID)
	GROUP BY ed.DiagnosisCode
	ORDER BY DiagnosedCount DESC

END
GO


-- P5: complete a stock transfer between branches (all or nothing)
CREATE OR ALTER PROCEDURE dbo.sp_CompleteStockTransfer
	@TransferID int
AS
BEGIN
	SET NOCOUNT ON;
	SET XACT_ABORT ON;
	SET TRANSACTION ISOLATION LEVEL SERIALIZABLE;   -- only for this procedure
	BEGIN TRY
		BEGIN TRAN;

		DECLARE @From int, @To int, @Status varchar(20);
		SELECT @From = FromBranchID, @To = ToBranchID, @Status = Status
		FROM dbo.StockTransfer WITH (UPDLOCK)        -- a second caller waits here
		WHERE TransferID = @TransferID;

		IF @Status IS NULL
			THROW 50050, 'P5: transfer not found.', 1;
		IF @Status <> 'requested'
			THROW 50051, 'P5: only a requested transfer can be completed.', 1;
		IF NOT EXISTS (SELECT 1 FROM dbo.StockTransferItem WHERE TransferID = @TransferID)
			THROW 50052, 'P5: the transfer has no items.', 1;

		-- every item must be available in the source branch
		IF EXISTS (
			SELECT 1
			FROM dbo.StockTransferItem ti
			LEFT JOIN dbo.BranchStock bs WITH (UPDLOCK)
				ON bs.BranchID = @From AND bs.ItemID = ti.ItemID
			WHERE ti.TransferID = @TransferID
			  AND ISNULL(bs.QuantityOnHand, 0) < ti.Quantity
		)
			THROW 50053, 'P5: not enough stock in the source branch.', 1;

		-- 1) take from the source branch
		UPDATE bs SET QuantityOnHand = bs.QuantityOnHand - ti.Quantity
		FROM dbo.BranchStock bs
		JOIN dbo.StockTransferItem ti ON ti.ItemID = bs.ItemID
		WHERE ti.TransferID = @TransferID AND bs.BranchID = @From;

		-- 2) add to items the target branch already has
		UPDATE bs SET QuantityOnHand = bs.QuantityOnHand + ti.Quantity
		FROM dbo.BranchStock bs
		JOIN dbo.StockTransferItem ti ON ti.ItemID = bs.ItemID
		WHERE ti.TransferID = @TransferID AND bs.BranchID = @To;

		-- 3) create rows for items the target branch does not have yet
		INSERT INTO dbo.BranchStock (BranchID, ItemID, QuantityOnHand, CriticalLevel)
		SELECT @To, ti.ItemID, ti.Quantity, 0
		FROM dbo.StockTransferItem ti
		WHERE ti.TransferID = @TransferID
		  AND NOT EXISTS (SELECT 1 FROM dbo.BranchStock bs
						  WHERE bs.BranchID = @To AND bs.ItemID = ti.ItemID);

		UPDATE dbo.StockTransfer SET Status = 'received' WHERE TransferID = @TransferID;

		COMMIT;
		RETURN 0;
	END TRY
	BEGIN CATCH
		IF @@TRANCOUNT > 0 ROLLBACK;
		THROW;
	END CATCH
END;
GO


-- P6: mark past, not-checked-in appointments as no_show (batch, set-based)
CREATE OR ALTER PROCEDURE dbo.sp_MarkNoShows
	@AsOf datetime2 = NULL,          -- default: now
	@GraceMinutes int = 30,          -- a patient this late is not yet a no-show
	@MarkedCount int = NULL OUTPUT
AS
BEGIN
	SET NOCOUNT ON;
	SET XACT_ABORT ON;
	IF @GraceMinutes < 0
		THROW 50060, 'P6: grace period cannot be negative.', 1;
	SET @AsOf = ISNULL(@AsOf, SYSDATETIME());

	-- Appointment has a trigger (T1), so OUTPUT must go INTO a table
	DECLARE @Marked TABLE (AppointmentID int, PatientID int, AppointmentStart datetime2);

	BEGIN TRY
		BEGIN TRAN;
		UPDATE dbo.Appointment
		SET Status = 'no_show'
		OUTPUT inserted.AppointmentID, inserted.PatientID, inserted.AppointmentStart
			INTO @Marked
		WHERE Status = 'scheduled'
		  AND CheckedInAt IS NULL
		  AND AppointmentStart < DATEADD(minute, -@GraceMinutes, @AsOf);

		SET @MarkedCount = (SELECT COUNT(*) FROM @Marked);
		COMMIT;

		SELECT AppointmentID, PatientID, AppointmentStart FROM @Marked ORDER BY AppointmentStart;
		RETURN 0;
	END TRY
	BEGIN CATCH
		IF @@TRANCOUNT > 0 ROLLBACK;
		THROW;
	END CATCH
END;
GO


-- P7: appointment search with optional filters, whitelisted sort and paging
CREATE OR ALTER PROCEDURE dbo.sp_SearchAppointments
	@PatientName nvarchar(50) = NULL,   -- prefix of first or last name
	@DoctorID int = NULL,
	@BranchID int = NULL,
	@Status varchar(20) = NULL,
	@FromDate date = NULL,
	@ToDate date = NULL,
	@SortBy varchar(20) = 'date',       -- date | patient | doctor | status
	@SortDir varchar(4) = 'ASC',        -- ASC | DESC
	@PageNumber int = 1,
	@PageSize int = 20,
	@TotalRows int = NULL OUTPUT
AS
BEGIN
	SET NOCOUNT ON;
	IF @PageNumber < 1 OR @PageSize NOT BETWEEN 1 AND 100
		THROW 50070, 'P7: page number must be >= 1 and page size between 1 and 100.', 1;

	-- column names cannot be parameters: map user input to a fixed whitelist
	DECLARE @OrderCol nvarchar(50) = CASE LOWER(@SortBy)
		WHEN 'date'    THEN N'a.AppointmentStart'
		WHEN 'patient' THEN N'p.LastName'
		WHEN 'doctor'  THEN N'd.LastName'
		WHEN 'status'  THEN N'a.Status' END;
	IF @OrderCol IS NULL
		THROW 50071, 'P7: @SortBy must be date, patient, doctor or status.', 1;
	IF UPPER(@SortDir) NOT IN ('ASC', 'DESC')
		THROW 50072, 'P7: @SortDir must be ASC or DESC.', 1;

	-- only the given filters are added; values stay parameters (no injection)
	DECLARE @FromWhere nvarchar(max) = N'
	FROM dbo.Appointment a
	JOIN dbo.Patient p         ON p.PatientID = a.PatientID
	JOIN dbo.DoctorSchedule ds ON ds.ScheduleID = a.ScheduleID
	JOIN dbo.Staff d           ON d.StaffID = ds.StaffID
	JOIN dbo.Branch b          ON b.BranchID = ds.BranchID
	WHERE 1 = 1';
	IF @PatientName IS NOT NULL SET @FromWhere += N' AND (p.FirstName LIKE @PatientName + N''%'' OR p.LastName LIKE @PatientName + N''%'')';
	IF @DoctorID    IS NOT NULL SET @FromWhere += N' AND ds.StaffID = @DoctorID';
	IF @BranchID    IS NOT NULL SET @FromWhere += N' AND ds.BranchID = @BranchID';
	IF @Status      IS NOT NULL SET @FromWhere += N' AND a.Status = @Status';
	IF @FromDate    IS NOT NULL SET @FromWhere += N' AND a.AppointmentStart >= @FromDate';
	IF @ToDate      IS NOT NULL SET @FromWhere += N' AND a.AppointmentStart < DATEADD(day, 1, @ToDate)';

	DECLARE @Offset int = (@PageNumber - 1) * @PageSize;
	DECLARE @Sql nvarchar(max) =
		N'SELECT @Total = COUNT(*)' + @FromWhere + N';
	SELECT a.AppointmentID, a.AppointmentStart, a.Status,
		   p.FirstName + N'' '' + p.LastName AS Patient,
		   d.Title + N'' '' + d.FirstName + N'' '' + d.LastName AS Doctor,
		   b.Name AS Branch' + @FromWhere + N'
	ORDER BY ' + @OrderCol + N' ' + UPPER(@SortDir) + N', a.AppointmentID
	OFFSET @Offset ROWS FETCH NEXT @PageSize ROWS ONLY;';

	EXEC sp_executesql @Sql,
		N'@PatientName nvarchar(50), @DoctorID int, @BranchID int, @Status varchar(20),
		  @FromDate date, @ToDate date, @Offset int, @PageSize int, @Total int OUTPUT',
		@PatientName, @DoctorID, @BranchID, @Status, @FromDate, @ToDate, @Offset, @PageSize,
		@TotalRows OUTPUT;
END;
GO