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
	@PatientID int = NULL,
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
	IF @PatientID   IS NOT NULL SET @FromWhere += N' AND p.PatientID = @PatientID';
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
		N'@PatientName nvarchar(50), @PatientID int, @DoctorID int, @BranchID int, @Status varchar(20),
		  @FromDate date, @ToDate date, @Offset int, @PageSize int, @Total int OUTPUT',
		@PatientName, @PatientID, @DoctorID, @BranchID, @Status, @FromDate, @ToDate, @Offset, @PageSize,
		@TotalRows OUTPUT;
END;
GO


-- P8: doctor utilization (booked / available slots) and waiting times
CREATE OR ALTER PROCEDURE dbo.sp_DoctorUtilization
	@FromDate date,
	@ToDate date,
	@BranchID int = NULL
AS
BEGIN
	SET NOCOUNT ON;
	IF @FromDate IS NULL OR @ToDate IS NULL OR @FromDate > @ToDate
		THROW 50080, 'P8: give a valid date range (@FromDate <= @ToDate).', 1;
	IF DATEDIFF(day, @FromDate, @ToDate) > 365
		THROW 50081, 'P8: the date range cannot be longer than one year.', 1;

	WITH Days AS (                       -- one row per day in the range
		SELECT @FromDate AS D
		UNION ALL
		SELECT DATEADD(day, 1, D) FROM Days WHERE D < @ToDate
	),
	Capacity AS (                        -- available slots per doctor
		SELECT ds.StaffID,
			   SUM(DATEDIFF(minute, ds.StartTime, ds.EndTime) / ds.SlotMinutes) AS Slots
		FROM dbo.DoctorSchedule ds
		JOIN Days d
		  ON DATEDIFF(day, '19000101', d.D) % 7 + 1 = ds.WeekDay   -- 1 = Monday, any DATEFIRST
		 AND d.D >= ds.ValidFrom
		 AND (ds.ValidTo IS NULL OR d.D <= ds.ValidTo)
		WHERE @BranchID IS NULL OR ds.BranchID = @BranchID
		GROUP BY ds.StaffID
	),
	Booked AS (                          -- appointments per doctor (cancelled ones free the slot)
		SELECT ds.StaffID,
			   COUNT(*) AS Booked,
			   SUM(CASE WHEN a.Status = 'completed' THEN 1 ELSE 0 END) AS Completed,
			   SUM(CASE WHEN a.Status = 'no_show'   THEN 1 ELSE 0 END) AS NoShows,
			   AVG(CAST(a.WaitingDays AS decimal(10,2))) AS AvgLeadDays,
			   AVG(CAST(DATEDIFF(minute, a.CheckedInAt, e.StartedAt) AS decimal(10,2))) AS AvgWaitMinutes
		FROM dbo.Appointment a
		JOIN dbo.DoctorSchedule ds ON ds.ScheduleID = a.ScheduleID
		LEFT JOIN dbo.Examination e ON e.AppointmentID = a.AppointmentID
		WHERE a.Status <> 'cancelled'
		  AND a.AppointmentStart >= @FromDate
		  AND a.AppointmentStart < DATEADD(day, 1, @ToDate)
		  AND (@BranchID IS NULL OR ds.BranchID = @BranchID)
		GROUP BY ds.StaffID
	)
	SELECT s.StaffID,
		   s.Title + N' ' + s.FirstName + N' ' + s.LastName AS Doctor,
		   s.Specialty,
		   c.Slots AS AvailableSlots,
		   ISNULL(b.Booked, 0) AS Booked,
		   ISNULL(b.Completed, 0) AS Completed,
		   ISNULL(b.NoShows, 0) AS NoShows,
		   CAST(100.0 * ISNULL(b.Booked, 0) / NULLIF(c.Slots, 0) AS decimal(5,1)) AS UtilizationPct,
		   CAST(b.AvgLeadDays AS decimal(6,1)) AS AvgLeadDays,
		   CAST(b.AvgWaitMinutes AS decimal(6,1)) AS AvgWaitMinutes
	FROM Capacity c
	JOIN dbo.Staff s ON s.StaffID = c.StaffID
	LEFT JOIN Booked b ON b.StaffID = c.StaffID
	ORDER BY UtilizationPct DESC, s.StaffID
	OPTION (MAXRECURSION 366);
END;
GO


-- P11: supplier performance (fill rate, on-time rate, delivery time) with ranking
CREATE OR ALTER PROCEDURE dbo.sp_SupplierPerformance
	@FromDate date = NULL,   -- filter on OrderDate; NULL = no limit
	@ToDate date = NULL
AS
BEGIN
	SET NOCOUNT ON;
	IF @FromDate > @ToDate
		THROW 50110, 'P11: @FromDate cannot be after @ToDate.', 1;

	WITH Lines AS (              -- one row per order line that was really sent
		SELECT po.SupplierID, po.PurchaseOrderID, po.OrderDate, po.ExpectedDate,
			   l.OrderedQty, l.UnitPrice, ISNULL(l.ReceivedQty, 0) AS ReceivedQty, l.ReceivedAt
		FROM dbo.PurchaseOrder po
		JOIN dbo.PurchaseOrderLine l ON l.PurchaseOrderID = po.PurchaseOrderID
		WHERE po.Status NOT IN ('draft', 'cancelled')
		  AND (@FromDate IS NULL OR po.OrderDate >= @FromDate)
		  AND (@ToDate   IS NULL OR po.OrderDate <= @ToDate)
	),
	PerSupplier AS (
		SELECT SupplierID,
			   COUNT(DISTINCT PurchaseOrderID) AS Orders,
			   	CAST(SUM(OrderedQty * UnitPrice)  AS decimal(12,2)) AS OrderedValue,
			   CAST(SUM(ReceivedQty * UnitPrice) AS decimal(12,2)) AS ReceivedValue,
			   CAST(100.0 * SUM(ReceivedQty) / SUM(OrderedQty) AS decimal(5,1)) AS FillRatePct,
			   CAST(100.0 * SUM(CASE WHEN CAST(ReceivedAt AS date) <= ExpectedDate THEN 1 ELSE 0 END)
					/ NULLIF(COUNT(ReceivedAt), 0) AS decimal(5,1)) AS OnTimePct,   -- only delivered lines
			   CAST(AVG(CAST(DATEDIFF(day, OrderDate, ReceivedAt) AS decimal(10,2))) AS decimal(6,1)) AS AvgDeliveryDays
		FROM Lines
		GROUP BY SupplierID
	)
	SELECT s.SupplierID, s.Name,
		   ISNULL(p.Orders, 0) AS Orders,
		   p.OrderedValue, p.ReceivedValue, p.FillRatePct, p.OnTimePct, p.AvgDeliveryDays,
		   CASE WHEN p.SupplierID IS NULL THEN NULL
				ELSE RANK() OVER (ORDER BY CASE WHEN p.SupplierID IS NULL THEN 1 ELSE 0 END,
										   p.OnTimePct DESC, p.FillRatePct DESC) END AS PerformanceRank
	FROM dbo.Supplier s
	LEFT JOIN PerSupplier p ON p.SupplierID = s.SupplierID
	ORDER BY CASE WHEN p.SupplierID IS NULL THEN 1 ELSE 0 END, PerformanceRank, s.SupplierID;
END;
GO


-- P12: device usage / downtime and material cost per procedure type
CREATE OR ALTER PROCEDURE dbo.sp_DeviceAndProcedureReport
	@FromDate date,
	@ToDate date
AS
BEGIN
	SET NOCOUNT ON;
	IF @FromDate IS NULL OR @ToDate IS NULL OR @FromDate > @ToDate
		THROW 50120, 'P12: give a valid date range (@FromDate <= @ToDate).', 1;
	DECLARE @Days int = DATEDIFF(day, @FromDate, @ToDate) + 1;

	-- A) devices: usage and downtime inside the range
	WITH Usage AS (
		SELECT pr.DeviceID,
			   COUNT(*) AS Procedures,
			   SUM(DATEDIFF(minute, pr.ScheduledStart, pr.ScheduledEnd)) AS BusyMinutes
		FROM dbo.[Procedure] pr
		WHERE pr.Status = 'performed'
		  AND pr.PerformedAt >= @FromDate AND pr.PerformedAt < DATEADD(day, 1, @ToDate)
		GROUP BY pr.DeviceID
	),
	Downtime AS (            -- only the days that overlap the range; open work lasts to @ToDate
		SELECT m.DeviceID,
			   SUM(DATEDIFF(day, x.S, x.E) + 1) AS DownDays
		FROM dbo.DeviceMaintenance m
		CROSS APPLY (SELECT CASE WHEN m.ScheduledDate > @FromDate THEN m.ScheduledDate ELSE @FromDate END AS S,
							CASE WHEN ISNULL(m.CompletedDate, @ToDate) < @ToDate
								 THEN ISNULL(m.CompletedDate, @ToDate) ELSE @ToDate END AS E) x
		WHERE x.S <= x.E
		GROUP BY m.DeviceID
	)
	SELECT d.DeviceID, d.DeviceType, d.Model, d.BranchID, d.Status,
		   ISNULL(u.Procedures, 0)  AS Procedures,
		   ISNULL(u.BusyMinutes, 0) AS BusyMinutes,
		   ISNULL(dt.DownDays, 0)   AS DownDays,
		   CAST(100.0 * (@Days - ISNULL(dt.DownDays, 0)) / @Days AS decimal(5,1)) AS AvailabilityPct
	FROM dbo.Device d
	LEFT JOIN Usage u     ON u.DeviceID = d.DeviceID
	LEFT JOIN Downtime dt ON dt.DeviceID = d.DeviceID
	WHERE d.Status <> 'retired'
	ORDER BY DownDays DESC, Procedures DESC, d.DeviceID;

	-- B) procedure types: material cost per use and in the range
	WITH CostPerUse AS (
		SELECT si.ServiceID, SUM(si.QuantityPerUse * i.UnitCost) AS MaterialCost
		FROM dbo.ServiceItem si
		JOIN dbo.Item i ON i.ItemID = si.ItemID
		GROUP BY si.ServiceID
	),
	Performed AS (
		SELECT pr.ServiceID, COUNT(*) AS TimesPerformed
		FROM dbo.[Procedure] pr
		WHERE pr.Status = 'performed'
		  AND pr.PerformedAt >= @FromDate AND pr.PerformedAt < DATEADD(day, 1, @ToDate)
		GROUP BY pr.ServiceID
	)
	SELECT s.ServiceID, s.Name, s.CurrentPrice,
		   CAST(ISNULL(c.MaterialCost, 0) AS decimal(10,2)) AS MaterialCostPerUse,
		   ISNULL(p.TimesPerformed, 0) AS TimesPerformed,
		   CAST(ISNULL(c.MaterialCost, 0) * ISNULL(p.TimesPerformed, 0) AS decimal(12,2)) AS TotalMaterialCost,
		   CAST(s.CurrentPrice - ISNULL(c.MaterialCost, 0) AS decimal(10,2)) AS MarginPerUse
	FROM dbo.ProcedureType pt
	JOIN dbo.[Service] s ON s.ServiceID = pt.ServiceID
	LEFT JOIN CostPerUse c ON c.ServiceID = pt.ServiceID
	LEFT JOIN Performed p  ON p.ServiceID = pt.ServiceID
	ORDER BY TotalMaterialCost DESC, s.ServiceID;
END;
GO

-- P13: last login time of an account (the web application calls it after a successful login)
CREATE OR ALTER PROCEDURE dbo.sp_RecordLogin
	@UserID int
AS
BEGIN
	SET NOCOUNT ON;
	UPDATE dbo.UserAccount SET LastLoginAt = SYSDATETIME() WHERE UserID = @UserID;
END
GO

-- P14: cancel a scheduled appointment (the row stays; 'rescheduled' is set only by P2)
CREATE OR ALTER PROCEDURE dbo.sp_CancelAppointment
	@AppointmentID int,
	@CancelReason varchar(20)
AS
BEGIN
	SET NOCOUNT ON;

	IF @CancelReason IS NULL OR @CancelReason NOT IN ('patient_request', 'clinic_request')
		RETURN 1; -- invalid reason

	UPDATE dbo.Appointment
	SET Status = 'cancelled', CancelledAt = SYSDATETIME(), CancelReason = @CancelReason
	WHERE AppointmentID = @AppointmentID AND Status = 'scheduled';

	IF @@ROWCOUNT = 0
		RETURN 3; -- appointment not found or not scheduled (same code as P2)

	RETURN 0; -- success
END
GO

-- P15: add a patient (@PatientID NULL) or edit one
-- on edit @IdentityNo NULL keeps the old number: the receptionist sees it only masked (V6)
CREATE OR ALTER PROCEDURE dbo.sp_SavePatient
	@PatientID int,
	@IdentityNo varchar(11),
	@FirstName nvarchar(50),
	@LastName nvarchar(50),
	@BirthDate date,
	@Sex varchar(1),
	@Email varchar(40),
	@Street nvarchar(100),
	@District nvarchar(50),
	@City nvarchar(50),
	@PostalCode varchar(20),
	@BloodType varchar(3),
	@SavedPatientID int OUTPUT
AS
BEGIN
	SET NOCOUNT ON;
	SET @SavedPatientID = NULL;

	IF EXISTS (SELECT 1 FROM dbo.Patient
			   WHERE IdentityNo = @IdentityNo AND (@PatientID IS NULL OR PatientID <> @PatientID))
		RETURN 1; -- another patient has this identity number

	IF @PatientID IS NULL
	BEGIN
		INSERT INTO dbo.Patient (IdentityNo, FirstName, LastName, BirthDate, Sex, Email, Street, District, City, PostalCode, BloodType)
		VALUES (@IdentityNo, @FirstName, @LastName, @BirthDate, @Sex, @Email, @Street, @District, @City, @PostalCode, @BloodType);

		SET @SavedPatientID = SCOPE_IDENTITY();
		RETURN 0; -- added
	END;

	UPDATE dbo.Patient
	SET IdentityNo = ISNULL(@IdentityNo, IdentityNo), FirstName = @FirstName, LastName = @LastName,
		BirthDate = @BirthDate, Sex = @Sex, Email = @Email, Street = @Street, District = @District,
		City = @City, PostalCode = @PostalCode, BloodType = @BloodType
	WHERE PatientID = @PatientID;

	IF @@ROWCOUNT = 0
		RETURN 3; -- patient not found

	SET @SavedPatientID = @PatientID;
	RETURN 0; -- edited
END
GO

-- P16: delete a patient registered by mistake; a patient with appointments or policies is never deleted
CREATE OR ALTER PROCEDURE dbo.sp_DeletePatient
	@PatientID int
AS
BEGIN
	SET NOCOUNT ON;

	IF EXISTS (SELECT 1 FROM dbo.Appointment WHERE PatientID = @PatientID)
		OR EXISTS (SELECT 1 FROM dbo.InsurancePolicy WHERE PatientID = @PatientID)
		RETURN 2; -- patient has records

	-- phones, allergies, chronic conditions and the user account go with the patient (ON DELETE CASCADE)
	DELETE FROM dbo.Patient WHERE PatientID = @PatientID;

	IF @@ROWCOUNT = 0
		RETURN 3; -- patient not found

	RETURN 0; -- deleted
END
GO

-- P17: add a staff member (@StaffID NULL) or edit one
-- on edit @IdentityNo NULL keeps the old number and @StaffType is ignored:
-- the schedule and the role of the user account depend on the type
CREATE OR ALTER PROCEDURE dbo.sp_SaveStaff
	@StaffID int,
	@IdentityNo varchar(11),
	@FirstName nvarchar(50),
	@LastName nvarchar(50),
	@StaffType nvarchar(30),
	@Specialty nvarchar(30),
	@Title nvarchar(10),
	@Email varchar(40),
	@HireDate date,
	@BranchID int,
	@SavedStaffID int OUTPUT
AS
BEGIN
	SET NOCOUNT ON;
	SET @SavedStaffID = NULL;

	IF EXISTS (SELECT 1 FROM dbo.Staff
			   WHERE IdentityNo = @IdentityNo AND (@StaffID IS NULL OR StaffID <> @StaffID))
		RETURN 1; -- another staff member has this identity number

	IF @StaffID IS NULL
	BEGIN
		INSERT INTO dbo.Staff (IdentityNo, FirstName, LastName, StaffType, Specialty, Title, Email, HireDate, BranchID)
		VALUES (@IdentityNo, @FirstName, @LastName, @StaffType, @Specialty, @Title, @Email, @HireDate, @BranchID);

		SET @SavedStaffID = SCOPE_IDENTITY();
		RETURN 0; -- added
	END;

	-- BR-09: a branch manager works in the branch (T8 checks this only when Branch changes)
	IF EXISTS (SELECT 1 FROM dbo.Branch WHERE ManagerStaffID = @StaffID AND BranchID <> @BranchID)
		RETURN 2;

	UPDATE dbo.Staff
	SET IdentityNo = ISNULL(@IdentityNo, IdentityNo), FirstName = @FirstName, LastName = @LastName,
		Specialty = @Specialty, Title = @Title, Email = @Email, HireDate = @HireDate, BranchID = @BranchID
	WHERE StaffID = @StaffID;

	IF @@ROWCOUNT = 0
		RETURN 3; -- staff member not found

	SET @SavedStaffID = @StaffID;
	RETURN 0; -- edited
END
GO

-- P18: deactivate a staff member and close the user account in one transaction
CREATE OR ALTER PROCEDURE dbo.sp_DeleteStaff
	@StaffID int
AS
BEGIN
	SET NOCOUNT ON;
	SET XACT_ABORT ON;

	IF NOT EXISTS (SELECT 1 FROM dbo.Staff WHERE StaffID = @StaffID AND IsActive = 1)
		RETURN 3; -- not found or already inactive

	IF EXISTS (SELECT 1 FROM dbo.Branch WHERE ManagerStaffID = @StaffID)
		RETURN 1; -- every branch needs its manager

	IF EXISTS (SELECT 1 FROM dbo.Appointment a
			   JOIN dbo.DoctorSchedule ds ON ds.ScheduleID = a.ScheduleID
			   WHERE ds.StaffID = @StaffID AND a.Status = 'scheduled' AND a.AppointmentStart > SYSDATETIME())
		RETURN 2; -- doctor with upcoming appointments

	BEGIN TRY
		BEGIN TRAN;
		DELETE FROM dbo.Staff WHERE StaffID = @StaffID; -- T5 sets IsActive = 0 instead
		UPDATE dbo.UserAccount SET IsActive = 0 WHERE StaffID = @StaffID;
		COMMIT;
		RETURN 0; -- deactivated
	END TRY
	BEGIN CATCH
		IF @@TRANCOUNT > 0 ROLLBACK;
		THROW;
	END CATCH;
END
GO


-- P19: add a supplier (@SupplierID NULL) or edit one
CREATE OR ALTER PROCEDURE dbo.sp_SaveSupplier
	@SupplierID int,
	@Name nvarchar(100),
	@TaxNo varchar(10),
	@Email varchar(50),
	@Street nvarchar(100),
	@District nvarchar(50),
	@City nvarchar(50),
	@PostalCode varchar(10),
	@SavedSupplierID int OUTPUT
AS
BEGIN
	SET NOCOUNT ON;
	SET XACT_ABORT ON;
	SET @SavedSupplierID = NULL;

	BEGIN TRY
		BEGIN TRAN;

		IF EXISTS (SELECT 1 FROM dbo.Supplier WITH (UPDLOCK, HOLDLOCK)
				   WHERE TaxNo = @TaxNo AND (@SupplierID IS NULL OR SupplierID <> @SupplierID))
		BEGIN
			ROLLBACK;
			RETURN 1; -- another supplier has this tax number
		END;

		IF @SupplierID IS NULL
		BEGIN
			-- SupplierID is not IDENTITY: the next number is read under a lock that is held until COMMIT,
			-- so two users adding a supplier at the same time cannot get the same number
			SELECT @SavedSupplierID = ISNULL(MAX(SupplierID), 0) + 1
			FROM dbo.Supplier WITH (UPDLOCK, HOLDLOCK);

			INSERT INTO dbo.Supplier (SupplierID, Name, TaxNo, Email, Street, District, City, PostalCode)
			VALUES (@SavedSupplierID, @Name, @TaxNo, @Email, @Street, @District, @City, @PostalCode);

			COMMIT;
			RETURN 0; -- added
		END;

		UPDATE dbo.Supplier
		SET Name = @Name, TaxNo = @TaxNo, Email = @Email, Street = @Street,
			District = @District, City = @City, PostalCode = @PostalCode
		WHERE SupplierID = @SupplierID;

		IF @@ROWCOUNT = 0
		BEGIN
			ROLLBACK;
			RETURN 3; -- supplier not found
		END;

		SET @SavedSupplierID = @SupplierID;
		COMMIT;
		RETURN 0; -- edited
	END TRY
	BEGIN CATCH
		IF @@TRANCOUNT > 0 ROLLBACK;
		THROW; -- e.g. CK_Supplier_EmailFormat, CK_Supplier_ValidTaxNo
	END CATCH;
END
GO

-- P20: delete a supplier added by mistake; a supplier with items or orders is never deleted
CREATE OR ALTER PROCEDURE dbo.sp_DeleteSupplier
	@SupplierID int
AS
BEGIN
	SET NOCOUNT ON;

	IF EXISTS (SELECT 1 FROM dbo.PurchaseOrder WHERE SupplierID = @SupplierID)
		OR EXISTS (SELECT 1 FROM dbo.SupplierItem WHERE SupplierID = @SupplierID)
		RETURN 2; -- supplier has orders or items

	-- the phones go with the supplier (ON DELETE CASCADE)
	DELETE FROM dbo.Supplier WHERE SupplierID = @SupplierID;

	IF @@ROWCOUNT = 0
		RETURN 3; -- supplier not found

	RETURN 0; -- deleted
END
GO
