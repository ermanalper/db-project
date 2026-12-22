/* 05_views.sql
   V1-V6. Use CREATE OR ALTER VIEW (V4: WITH SCHEMABINDING). End every object with GO.
   The current database is already $(DbName) (set by 01_create_database.sql). Do not add USE statements. */
GO
--v3
CREATE OR ALTER VIEW dbo.vw_MonthlyIncome
AS
	SELECT
		CASE WHEN GROUPING(CONVERT(char(7), i.IssuedAt, 120)) = 1 THEN 'TOTAL'
			 ELSE CONVERT(char(7), i.IssuedAt, 120) END AS [Month], -- e.g. 2026-11
		CASE WHEN GROUPING(b.Name) = 1 THEN N'All branches' ELSE b.Name END AS Branch,
		CASE WHEN GROUPING(st.Specialty) = 1 THEN N'All specialties' ELSE st.Specialty END AS Specialty,
		COUNT(DISTINCT i.InvoiceID) AS Invoices,
		SUM(l.Quantity * l.UnitPrice) AS Revenue,
		SUM(l.InsurerShare) AS InsurerPart,
		SUM(l.PatientShare) AS PatientPart
	FROM Invoice i
	JOIN InvoiceLine l ON l.InvoiceID = i.InvoiceID
	JOIN Examination e ON e.ExaminationID = i.ExaminationID
	JOIN Appointment a ON a.AppointmentID = e.AppointmentID
	JOIN DoctorSchedule ds ON ds.ScheduleID = a.ScheduleID
	JOIN Branch b ON b.BranchID = ds.BranchID
	JOIN Staff st ON st.StaffID = ds.StaffID
	GROUP BY ROLLUP (CONVERT(char(7), i.IssuedAt, 120), b.Name, st.Specialty)
	HAVING SUM(l.Quantity * l.UnitPrice) > 0
GO

-- v4 
CREATE OR ALTER VIEW dbo.vw_InvoiceTotals
WITH SCHEMABINDING
AS
	SELECT
		l.InvoiceID,
		COUNT_BIG(*) AS LineCount, -- required in an indexed view with GROUP BY
		SUM(l.Quantity * l.UnitPrice) AS Total,
		SUM(l.InsurerShare) AS InsurerTotal,
		SUM(l.PatientShare) AS PatientTotal
	FROM dbo.InvoiceLine l
	JOIN dbo.Invoice i ON i.InvoiceID = l.InvoiceID
	GROUP BY l.InvoiceID
GO

CREATE UNIQUE CLUSTERED INDEX UX_vw_InvoiceTotals
ON dbo.vw_InvoiceTotals (InvoiceID);
GO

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
		dbo.fn_Age(p.BirthDate, CAST(GETDATE() AS date)) AS Age,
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

