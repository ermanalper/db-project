/* 08_indexes.sql
   I1-I4 non-clustered indexes (composite, covering INCLUDE, filtered WHERE). Unique clustered index of V4 if the view qualifies.
   The current database is already $(DbName) (set by 01_create_database.sql). Do not add USE statements. */

GO
-- I3
CREATE UNIQUE INDEX UX_ExaminationDiagnosis
ON dbo.ExaminationDiagnosis (ExaminationID)
WHERE IsPrimary = 1;
GO

-- I5
CREATE INDEX IX_Appointment_PatientID
ON dbo.Appointment (PatientID);

GO


-- I1: composite, booked slots of a schedule (F3 / P1 / P2) and doctor joins (P8)
CREATE INDEX IX_Appointment_ScheduleID_Start
ON dbo.Appointment (ScheduleID, AppointmentStart);
GO

-- I2: covering, date-range reports and the no-show batch (P6, P7, V8)
CREATE INDEX IX_Appointment_Start_Covering
ON dbo.Appointment (AppointmentStart)
INCLUDE (Status, PatientID, ScheduleID);
GO

-- I4: foreign key used in joins; T3 sums the payments of an invoice on every insert (V1 too)
CREATE INDEX IX_InvoicePayment_InvoiceID
ON dbo.InvoicePayment (InvoiceID)
INCLUDE (Amount);
GO
