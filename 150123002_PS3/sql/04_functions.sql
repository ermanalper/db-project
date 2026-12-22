/* 04_functions.sql
   F1 (scalar) and F2 (inline table-valued). Use CREATE OR ALTER FUNCTION. End every object with GO.
   The current database is already $(DbName) (set by 01_create_database.sql). Do not add USE statements. */

GO

-- F1: age in full years on a given date
CREATE OR ALTER FUNCTION dbo.fn_Age (@BirthDate date, @AsOf date)
RETURNS int
WITH SCHEMABINDING, RETURNS NULL ON NULL INPUT
AS
BEGIN
	-- DATEDIFF(year) counts year boundaries, so subtract 1 if the birthday
	-- has not come yet in the @AsOf year
	DECLARE @Years int = DATEDIFF(year, @BirthDate, @AsOf);
	IF DATEADD(year, @Years, @BirthDate) > @AsOf
		SET @Years -= 1;
	RETURN @Years;
END;
GO

-- F2
CREATE OR ALTER FUNCTION dbo.fn_PatientHistory (@PatientID int)
RETURNS TABLE
AS
RETURN
(
	-- examinations of this patient (the patient is reached through Appointment)
	WITH Exams AS (
		SELECT e.ExaminationID, e.StartedAt, e.Complaint, e.Findings
		FROM dbo.Examination e
		JOIN dbo.Appointment a ON a.AppointmentID = e.AppointmentID
		WHERE a.PatientID = @PatientID
	)
	SELECT ex.ExaminationID, ex.StartedAt AS RecordDate, 'examination' AS RecordType,
		   		   ex.Complaint AS Title, ex.Findings AS Detail, CAST(NULL AS varchar(4)) AS Flag
	FROM Exams ex

	UNION ALL
	SELECT ex.ExaminationID, ex.StartedAt, 'diagnosis',
		   d.DiagnosisCode, CASE WHEN d.IsPrimary = 1 THEN 'primary' ELSE 'secondary' END, NULL
	FROM Exams ex
	JOIN dbo.ExaminationDiagnosis d ON d.ExaminationID = ex.ExaminationID

	UNION ALL
	SELECT ex.ExaminationID, ex.StartedAt, 'prescription',
		   p.Medication, CONCAT(p.Dose, ', ', p.Frequency, ', ', p.DurationDays, ' days'), NULL
	FROM Exams ex
	JOIN dbo.ExaminationPrescription p ON p.ExaminationID = ex.ExaminationID

	UNION ALL
	SELECT ex.ExaminationID, COALESCE(r.ResultAt, ex.StartedAt), 'lab result',
		   s.Name,
		   CASE WHEN r.ResultValue IS NULL THEN 'waiting for result'
				ELSE CONCAT(CAST(r.ResultValue AS decimal(10,2)), ' ', t.Unit) END,
		   CASE WHEN r.ResultValue < t.RefMin THEN 'LOW'
				WHEN r.ResultValue > t.RefMax THEN 'HIGH' END -- NULL = normal or no result yet
	FROM Exams ex
	JOIN dbo.LabRequest r ON r.ExaminationID = ex.ExaminationID
	JOIN dbo.LabTest t ON t.ServiceID = r.ServiceID
	JOIN dbo.[Service] s ON s.ServiceID = t.ServiceID

	UNION ALL
	SELECT ex.ExaminationID, i.IssuedAt, 'invoice',
		   CONCAT('Invoice ', i.InvoiceID),
		   CONCAT('total ', SUM(l.Quantity * l.UnitPrice), ', patient share ', SUM(l.PatientShare)), NULL
	FROM Exams ex
	JOIN dbo.Invoice i ON i.ExaminationID = ex.ExaminationID
	JOIN dbo.InvoiceLine l ON l.InvoiceID = i.InvoiceID
	GROUP BY ex.ExaminationID, i.InvoiceID, i.IssuedAt
);
GO



 -- F3

CREATE OR ALTER FUNCTION dbo.fn_FreeSlots (@StaffID int, @From date, @To date)
RETURNS @Slots TABLE (
	ScheduleID int,
	BranchID int,
	SlotStart datetime2,
	SlotEnd datetime2
)
AS
BEGIN
	DECLARE @d date = @From;
	DECLARE @n int;
	DECLARE @Added int;

	-- go day by day
	WHILE @d <= @To
	BEGIN
		-- skip the day if the doctor is on leave
		IF NOT EXISTS (SELECT 1 FROM dbo.StaffLeave
					   WHERE StaffID = @StaffID AND @d BETWEEN StartDate AND EndDate)
		BEGIN
			SET @n = 0; -- slot number: 0 is the first slot of the block
			SET @Added = 1;

			-- add slot 0, 1, 2, ... until no slot fits in the block
			WHILE @Added > 0
			BEGIN
				INSERT INTO @Slots (ScheduleID, BranchID, SlotStart, SlotEnd)
				SELECT s.ScheduleID, s.BranchID,
					   DATEADD(minute, DATEDIFF(minute, '00:00', s.StartTime) + @n * s.SlotMinutes, CAST(@d AS datetime2)),
					   DATEADD(minute, DATEDIFF(minute, '00:00', s.StartTime) + (@n + 1) * s.SlotMinutes, CAST(@d AS datetime2))
				FROM dbo.DoctorSchedule s
				JOIN dbo.Staff st ON st.StaffID = s.StaffID
				WHERE s.StaffID = @StaffID
				  AND st.IsActive = 1
				  AND s.WeekDay = DATEDIFF(day, '19000101', @d) % 7 + 1 -- 1 = Monday
				  AND s.ValidFrom <= @d
				  AND (s.ValidTo IS NULL OR s.ValidTo >= @d)
				  AND (@n + 1) * s.SlotMinutes <= DATEDIFF(minute, s.StartTime, s.EndTime); -- slot must end before EndTime

				SET @Added = @@ROWCOUNT;
				SET @n = @n + 1;
			END;
		END;

		SET @d = DATEADD(day, 1, @d);
	END;

	-- remove the booked slots (a cancelled appointment does not block its slot)
	DELETE FROM @Slots
	WHERE SlotStart IN (SELECT a.AppointmentStart
						FROM dbo.Appointment a
						JOIN dbo.DoctorSchedule s ON s.ScheduleID = a.ScheduleID
						WHERE s.StaffID = @StaffID AND a.Status <> 'cancelled');

	RETURN;
END;
GO
