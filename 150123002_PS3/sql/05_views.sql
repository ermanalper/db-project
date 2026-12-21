/* 05_views.sql
   V1-V6. Use CREATE OR ALTER VIEW (V4: WITH SCHEMABINDING). End every object with GO.
   The current database is already $(DbName) (set by 01_create_database.sql). Do not add USE statements. */


-- v6
  CREATE OR ALTER VIEW dbo.vw_PatientsWoIdNo
  AS
	SELECT 
		p.PatientID,
		CONCAT(LEFT(p.IdentityNo, 3),
			'******', RIGHT(p.IdentityNo, 2)) AS
			IdentityNo,
		p.FirstName,
		p.LastName,
		p.BirthDate,
		p.Sex,
		p.Email,
		p.Street,
		p.District,
		p.City,
		p.PostalCode,
		p.BloodType,
		p.RegisteredAt
	FROM Patient p
  GO

-- v7
CREATE OR ALTER VIEW dbo.vw_RescheduledAppointmentsChain
AS
	WITH Chain AS (
		SELECT
			a.AppointmentID AS FirstAppointmentID,
			a.AppointmentID,
			NULL AS RescheduledFromID,
			0 AS Level,
			CAST(a.AppointmentID AS varchar(200)) AS Path
		FROM Appointment a
		WHERE a.RescheduledFromID IS NULL
		AND EXISTS(
			SELECT 1 
			FROM Appointment ap
			WHERE ap.RescheduledFromID = a.AppointmentID)

		UNION ALL

		SELECT 
			c.FirstAppointmentID,
			a.AppointmentID, 
			a.RescheduledFromID,
			c.Level + 1 AS Level,
			CAST(CONCAT(c.Path, ' > ', a.AppointmentID) AS varchar(200))
		FROM Appointment a
		JOIN Chain c on c.AppointmentID = a.RescheduledFromID
	)
	SELECT 
		c.*,
		a.AppointmentStart,
		a.Status,
		p.FirstName,
		p.LastName
	FROM Chain c
	JOIN Appointment a on a.AppointmentID = c.AppointmentID
	JOIN Patient p on p.PatientID = a.PatientID
	
GO


--v8
CREATE OR ALTER VIEW dbo.vw_BranchAppointmentsSummary
AS
	SELECT
		b.BranchID,
		b.Name AS BranchName,
		COUNT(a.AppointmentID) AS TotalAppointments,
		SUM(CASE WHEN a.Status = 'scheduled' THEN 1 ELSE 0 END) AS Scheduled,
		SUM(CASE WHEN a.Status = 'completed' THEN 1 ELSE 0 END) AS Completed,
		SUM(CASE WHEN a.Status = 'cancelled' THEN 1 ELSE 0 END) AS Cancelled,
		SUM(CASE WHEN a.Status = 'no_show' THEN 1 ELSE 0 END) AS NoShow,
		CAST(100.0 * SUM(CASE WHEN a.Status = 'no_show' THEN 1 ELSE 0 END)
			/ NULLIF(SUM(CASE WHEN a.Status IN ('completed', 'no_show') THEN 1 ELSE 0 END), 0) AS decimal(5,2)) AS NoShowPercentage

	FROM Branch b
	LEFT JOIN DoctorSchedule ds ON ds.BranchID = b.BranchID
	LEFT JOIN Appointment a ON a.ScheduleID = ds.ScheduleID
	GROUP BY b.BranchID, b.Name
GO
