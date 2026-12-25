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


-- V1: invoices with patient share, payments and remaining balance
CREATE OR ALTER VIEW dbo.vw_InvoiceBalance
AS
	SELECT i.InvoiceID, i.IssuedAt,
		   p.PatientID, p.FirstName + N' ' + p.LastName AS Patient,
		   ic.Name AS Insurer,
		   ln.Total, ln.InsurerShare, ln.PatientShare,
		   ISNULL(pay.Paid, 0) AS Paid,
		   ln.PatientShare - ISNULL(pay.Paid, 0) AS Remaining,
		   CASE WHEN ISNULL(pay.Paid, 0) = 0 AND ln.PatientShare > 0 THEN 'unpaid'
				WHEN ISNULL(pay.Paid, 0) < ln.PatientShare THEN 'partial'
				ELSE 'paid' END AS PaymentStatus,
		   		   pay.LastPaidAt,
		   -- open balance of the patient up to and including this invoice (running total)
		   SUM(ln.PatientShare - ISNULL(pay.Paid, 0)) OVER (
				PARTITION BY p.PatientID ORDER BY i.IssuedAt, i.InvoiceID
				ROWS UNBOUNDED PRECEDING) AS PatientRunningBalance,
		   -- days since the patient's previous invoice (NULL for the first one)
		   DATEDIFF(day, LAG(i.IssuedAt) OVER (PARTITION BY p.PatientID ORDER BY i.IssuedAt, i.InvoiceID),
				i.IssuedAt) AS DaysSincePreviousInvoice
	FROM dbo.Invoice i
	JOIN dbo.Examination e ON e.ExaminationID = i.ExaminationID
	JOIN dbo.Appointment a ON a.AppointmentID = e.AppointmentID
	JOIN dbo.Patient p     ON p.PatientID = a.PatientID
	LEFT JOIN dbo.InsuranceCompany ic ON ic.CompanyID = i.CompanyID
	-- lines and payments are summed separately (joining both would multiply rows)
	CROSS APPLY (SELECT CAST(SUM(l.Quantity * l.UnitPrice) AS decimal(12,2)) AS Total,
						SUM(l.InsurerShare) AS InsurerShare,
						SUM(l.PatientShare) AS PatientShare
				 FROM dbo.InvoiceLine l WHERE l.InvoiceID = i.InvoiceID) ln
	OUTER APPLY (SELECT SUM(ip.Amount) AS Paid, MAX(ip.PaidAt) AS LastPaidAt
				 FROM dbo.InvoicePayment ip WHERE ip.InvoiceID = i.InvoiceID) pay;
GO

-- V2: items under the critical level in a branch, with the suppliers that sell them
CREATE OR ALTER VIEW dbo.vw_CriticalStock
AS
	SELECT bs.BranchID, b.Name AS Branch,
		   bs.ItemID, it.Name AS Item, it.Unit,
		   bs.QuantityOnHand, bs.CriticalLevel,
		   ISNULL(oo.OnOrderQty, 0) AS OnOrderQty,           -- ordered, not received yet
		   CASE WHEN bs.QuantityOnHand + ISNULL(oo.OnOrderQty, 0) < bs.CriticalLevel
				THEN 1 ELSE 0 END AS NeedsOrder,
		   s.SupplierID, s.Name AS Supplier, si.UnitPrice, si.LeadTimeDays,
		   ROW_NUMBER() OVER (PARTITION BY bs.BranchID, bs.ItemID
							  ORDER BY si.UnitPrice, si.LeadTimeDays) AS PriceRank   -- 1 = cheapest
	FROM dbo.BranchStock bs
	JOIN dbo.Branch b ON b.BranchID = bs.BranchID
	JOIN dbo.Item it  ON it.ItemID = bs.ItemID
	OUTER APPLY (SELECT SUM(l.OrderedQty - ISNULL(l.ReceivedQty, 0)) AS OnOrderQty
				 FROM dbo.PurchaseOrderLine l
				 JOIN dbo.PurchaseOrder po ON po.PurchaseOrderID = l.PurchaseOrderID
				 WHERE po.DeliveryBranchID = bs.BranchID AND l.ItemID = bs.ItemID
				   AND po.Status IN ('sent', 'partially_received')) oo
	LEFT JOIN dbo.SupplierItem si ON si.ItemID = bs.ItemID   -- item with no supplier still appears
	LEFT JOIN dbo.Supplier s      ON s.SupplierID = si.SupplierID
	WHERE bs.QuantityOnHand < bs.CriticalLevel;
GO


-- V5: insurers that cover every active lab test (relational division)
CREATE OR ALTER VIEW dbo.vw_InsurersCoveringAllLabTests
AS
	SELECT ic.CompanyID, ic.Name, ic.Type,
		   st.LabTestsCovered, st.MinCoveragePct, st.AvgCoveragePct
	FROM dbo.InsuranceCompany ic
	CROSS APPLY (SELECT COUNT(*) AS LabTestsCovered,
						MIN(c.CoveragePercent) AS MinCoveragePct,
						CAST(AVG(1.0 * c.CoveragePercent) AS decimal(5,1)) AS AvgCoveragePct
				 FROM dbo.Coverage c
				 JOIN dbo.LabTest lt  ON lt.ServiceID = c.ServiceID
				 JOIN dbo.[Service] s ON s.ServiceID = lt.ServiceID AND s.IsActive = 1
				 WHERE c.CompanyID = ic.CompanyID AND c.CoveragePercent > 0) st
	-- there is no active lab test that this insurer does not cover
	WHERE NOT EXISTS (
		SELECT 1
		FROM dbo.LabTest lt
		JOIN dbo.[Service] s ON s.ServiceID = lt.ServiceID AND s.IsActive = 1
		WHERE NOT EXISTS (
			SELECT 1 FROM dbo.Coverage c
			WHERE c.CompanyID = ic.CompanyID
			  AND c.ServiceID = lt.ServiceID
			  AND c.CoveragePercent > 0));
GO


-- V9: total amount of each purchase order (derived attribute PURCHASE_ORDER.TotalAmount)
CREATE OR ALTER VIEW dbo.vw_PurchaseOrderTotals
AS
	SELECT PurchaseOrderID,
		   CAST(SUM(OrderedQty * UnitPrice) AS decimal(12,2)) AS TotalAmount
	FROM dbo.PurchaseOrderLine
	GROUP BY PurchaseOrderID;
GO

-- V10: one appointment with the names and the doctor id (manage screen of the web application)
CREATE OR ALTER VIEW dbo.vw_AppointmentDetails
AS
	SELECT a.AppointmentID, a.AppointmentStart, a.Status, a.Channel, a.CancelReason,
		   p.PatientID, p.FirstName + N' ' + p.LastName AS Patient,
		   d.StaffID AS DoctorID, d.Title + N' ' + d.FirstName + N' ' + d.LastName AS Doctor,
		   b.Name AS Branch
	FROM dbo.Appointment a
	JOIN dbo.Patient p         ON p.PatientID = a.PatientID
	JOIN dbo.DoctorSchedule ds ON ds.ScheduleID = a.ScheduleID
	JOIN dbo.Staff d           ON d.StaffID = ds.StaffID
	JOIN dbo.Branch b          ON b.BranchID = ds.BranchID;
GO

-- V11: patients of each doctor (at least one appointment that is not cancelled)
CREATE OR ALTER VIEW dbo.vw_DoctorPatients
AS
	SELECT DISTINCT ds.StaffID AS DoctorID, p.*
	FROM dbo.Appointment a
	JOIN dbo.DoctorSchedule ds   ON ds.ScheduleID = a.ScheduleID
	JOIN dbo.vw_PatientsWoIdNo p ON p.PatientID = a.PatientID -- V6: masked identity number
	WHERE a.Status <> 'cancelled';
GO

-- V12: staff list with the branch name and masked identity number
CREATE OR ALTER VIEW dbo.vw_StaffList
AS
	SELECT s.StaffID,
		   CONCAT(LEFT(s.IdentityNo, 3), '******', RIGHT(s.IdentityNo, 2)) AS IdentityNo,
		   s.FirstName, s.LastName, s.StaffType, s.Specialty, s.Title, s.Email, s.HireDate, s.IsActive,
		   s.BranchID, b.Name AS Branch
	FROM dbo.Staff s
	JOIN dbo.Branch b ON b.BranchID = s.BranchID;
GO

-- V13: audit log with the changed fields as text (old -> new); a deleted row shows all its old values
CREATE OR ALTER VIEW dbo.vw_AuditLog
AS
	SELECT l.AuditID, l.ChangedAt, l.ChangedBy, l.TableName, l.RecordID, l.Operation,
		   CASE WHEN l.Operation = 'DELETE' THEN l.OldValue ELSE c.Changes COLLATE DATABASE_DEFAULT END AS Changes
	FROM dbo.AuditLog l
	OUTER APPLY (SELECT STRING_AGG(CONCAT(o.[key], ': ', ISNULL(o.value, N'-'), N' -> ', ISNULL(n.value, N'-')), ', ') AS Changes
				 FROM OPENJSON(l.OldValue) o
				 JOIN OPENJSON(l.NewValue) n ON n.[key] = o.[key]
				 WHERE ISNULL(o.value, N'') <> ISNULL(n.value, N'')) c;
GO


-- V14: lines of the purchase orders with what is still to be received (purchasing screen)
CREATE OR ALTER VIEW dbo.vw_PurchaseOrderLines
AS
	SELECT po.PurchaseOrderID, po.OrderDate, po.ExpectedDate, po.Status,
		   po.SupplierID, s.Name AS Supplier, po.DeliveryBranchID AS BranchID, b.Name AS Branch,
		   l.ItemID, it.Name AS Item, it.Unit, l.UnitPrice, l.OrderedQty,
		   ISNULL(l.ReceivedQty, 0) AS ReceivedQty,
		   l.OrderedQty - ISNULL(l.ReceivedQty, 0) AS RemainingQty,
		   l.ReceivedAt
	FROM dbo.PurchaseOrder po
	JOIN dbo.PurchaseOrderLine l ON l.PurchaseOrderID = po.PurchaseOrderID
	JOIN dbo.Supplier s          ON s.SupplierID = po.SupplierID
	JOIN dbo.Branch b            ON b.BranchID = po.DeliveryBranchID
	JOIN dbo.Item it             ON it.ItemID = l.ItemID;
GO

-- V15: suppliers with their phones and the number of items and orders (a supplier with orders cannot be deleted)
CREATE OR ALTER VIEW dbo.vw_SupplierList
AS
	SELECT s.SupplierID, s.Name, s.TaxNo, s.Email, s.Street, s.District, s.City, s.PostalCode,
		   ph.Phones, si.Items, po.Orders
	FROM dbo.Supplier s
	OUTER APPLY (SELECT STRING_AGG(sp.Phone, ', ') AS Phones
				 FROM dbo.SupplierPhone sp WHERE sp.SupplierID = s.SupplierID) ph
	CROSS APPLY (SELECT COUNT(*) AS Items
				 FROM dbo.SupplierItem x WHERE x.SupplierID = s.SupplierID) si
	CROSS APPLY (SELECT COUNT(*) AS Orders
				 FROM dbo.PurchaseOrder o WHERE o.SupplierID = s.SupplierID) po;
GO
