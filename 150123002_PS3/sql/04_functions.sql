/* 04_functions.sql
   F1 (scalar) and F2 (inline table-valued). Use CREATE OR ALTER FUNCTION. End every object with GO.
   The current database is already $(DbName) (set by 01_create_database.sql). Do not add USE statements. */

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
