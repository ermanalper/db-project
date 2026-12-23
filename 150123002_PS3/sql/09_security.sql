/* 09_security.sql
   Roles (CREATE ROLE), users WITHOUT LOGIN, ALTER ROLE ... ADD MEMBER, GRANT / DENY / REVOKE.
   The current database is already $(DbName) (set by 01_create_database.sql). Do not add USE statements. */

GO
-- 1) roles
IF DATABASE_PRINCIPAL_ID('Role_Receptionist')  IS NULL CREATE ROLE Role_Receptionist;
IF DATABASE_PRINCIPAL_ID('Role_Doctor')        IS NULL CREATE ROLE Role_Doctor;
IF DATABASE_PRINCIPAL_ID('Role_ClinicManager') IS NULL CREATE ROLE Role_ClinicManager;
IF DATABASE_PRINCIPAL_ID('Role_App')           IS NULL CREATE ROLE Role_App;   -- the backend of Step #4

-- 2) test users (no login, used with EXECUTE AS USER in 10_tests.sql)
IF DATABASE_PRINCIPAL_ID('receptionist_user') IS NULL CREATE USER receptionist_user WITHOUT LOGIN;
IF DATABASE_PRINCIPAL_ID('doctor_user')       IS NULL CREATE USER doctor_user WITHOUT LOGIN;
IF DATABASE_PRINCIPAL_ID('manager_user')      IS NULL CREATE USER manager_user WITHOUT LOGIN;
IF DATABASE_PRINCIPAL_ID('app_user')          IS NULL CREATE USER app_user WITHOUT LOGIN;
GO
ALTER ROLE Role_Receptionist  ADD MEMBER receptionist_user;
ALTER ROLE Role_Doctor        ADD MEMBER doctor_user;
ALTER ROLE Role_ClinicManager ADD MEMBER manager_user;
ALTER ROLE Role_App           ADD MEMBER app_user;
GO

-- 3) receptionist: appointments and invoices, patients only through V6 (masked identity number)
GRANT EXECUTE ON dbo.sp_BookAppointment     TO Role_Receptionist;
GRANT EXECUTE ON dbo.sp_PostponeAppointment TO Role_Receptionist;
GRANT EXECUTE ON dbo.sp_SearchAppointments  TO Role_Receptionist;
GRANT EXECUTE ON dbo.sp_IssueInvoice        TO Role_Receptionist;
GRANT SELECT  ON dbo.fn_FreeSlots           TO Role_Receptionist;
GRANT SELECT  ON dbo.vw_PatientsWoIdNo      TO Role_Receptionist;
GRANT SELECT  ON dbo.vw_InvoiceBalance      TO Role_Receptionist;
-- P7 uses dynamic SQL, which is checked with the caller's own permissions: only the columns it needs
GRANT SELECT ON dbo.Appointment (AppointmentID, AppointmentStart, Status, PatientID, ScheduleID) TO Role_Receptionist;
GRANT SELECT ON dbo.DoctorSchedule (ScheduleID, StaffID, BranchID)     TO Role_Receptionist;
GRANT SELECT ON dbo.Patient (PatientID, FirstName, LastName)           TO Role_Receptionist;
GRANT SELECT ON dbo.Staff (StaffID, Title, FirstName, LastName)        TO Role_Receptionist;
GRANT SELECT ON dbo.Branch (BranchID, Name)                            TO Role_Receptionist;
-- identity number and health data stay hidden, even if another role allows them
DENY SELECT ON dbo.Patient (IdentityNo, BloodType) TO Role_Receptionist;
DENY SELECT ON dbo.ExaminationDiagnosis            TO Role_Receptionist;
DENY SELECT ON dbo.ExaminationPrescription         TO Role_Receptionist;
DENY SELECT ON dbo.LabRequest                      TO Role_Receptionist;
DENY SELECT ON dbo.fn_PatientHistory               TO Role_Receptionist;
GO

-- 4) doctor: patient history and new examination records, cannot issue invoices or touch payments
GRANT SELECT ON dbo.fn_PatientHistory TO Role_Doctor;
GRANT SELECT ON dbo.fn_FreeSlots      TO Role_Doctor;
GRANT SELECT ON dbo.vw_PatientsWoIdNo TO Role_Doctor;
GRANT INSERT ON dbo.Examination             TO Role_Doctor;
GRANT INSERT ON dbo.ExaminationDiagnosis    TO Role_Doctor;
GRANT INSERT ON dbo.ExaminationPrescription TO Role_Doctor;
GRANT INSERT ON dbo.LabRequest              TO Role_Doctor;
DENY EXECUTE ON dbo.sp_IssueInvoice TO Role_Doctor;
DENY SELECT, INSERT, UPDATE, DELETE ON dbo.InvoicePayment TO Role_Doctor;
-- REVOKE: the view was granted first, but doctors do not need invoice balances
GRANT  SELECT ON dbo.vw_InvoiceBalance TO Role_Doctor;
REVOKE SELECT ON dbo.vw_InvoiceBalance FROM Role_Doctor;
GO

-- 5) clinic manager: reports and the audit log, no passwords
GRANT SELECT ON dbo.vw_InvoiceBalance              TO Role_ClinicManager;
GRANT SELECT ON dbo.vw_CriticalStock               TO Role_ClinicManager;
GRANT SELECT ON dbo.vw_MonthlyIncome               TO Role_ClinicManager;
GRANT SELECT ON dbo.vw_InvoiceTotals               TO Role_ClinicManager;
GRANT SELECT ON dbo.vw_InsurersCoveringAllLabTests TO Role_ClinicManager;
GRANT SELECT ON dbo.vw_BranchAppointmentsSummary   TO Role_ClinicManager;
GRANT SELECT ON dbo.AuditLog                       TO Role_ClinicManager;
GRANT EXECUTE ON dbo.sp_DoctorUtilization        TO Role_ClinicManager;
GRANT EXECUTE ON dbo.sp_ReceivablesPerInsurer    TO Role_ClinicManager;
GRANT EXECUTE ON dbo.sp_MostExaminedDiagnosis    TO Role_ClinicManager;
GRANT EXECUTE ON dbo.sp_SupplierPerformance      TO Role_ClinicManager;
GRANT EXECUTE ON dbo.sp_DeviceAndProcedureReport TO Role_ClinicManager;
DENY SELECT ON dbo.UserAccount TO Role_ClinicManager;
GO

-- 6) backend: one account for all users, it checks UserAccount.Role itself
--    can read, add and change data, but cannot delete rows, change tables or edit the audit log
GRANT SELECT, INSERT, UPDATE, EXECUTE ON SCHEMA::dbo TO Role_App;
DENY INSERT, UPDATE, DELETE ON dbo.AuditLog TO Role_App;   -- T1 can still write to it
GO
