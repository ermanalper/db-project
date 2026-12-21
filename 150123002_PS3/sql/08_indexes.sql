/* 08_indexes.sql
   I1-I4 non-clustered indexes (composite, covering INCLUDE, filtered WHERE). Unique clustered index of V4 if the view qualifies.
   The current database is already $(DbName) (set by 01_create_database.sql). Do not add USE statements. */

CREATE INDEX IX_Appointment_PatientID
ON dbo.Appointment (PatientID);