/* 03_data.sql
   Data as INSERT ... VALUES statements only (multi-row VALUES lists are fine, max 1000 rows per INSERT). Insert parents before children. No BULK INSERT / OPENROWSET / external files.
   The current database is already $(DbName) (set by 01_create_database.sql). Do not add USE statements. */

-- TEST DATA (a few rows per table). The full data (>= 1500 rows) comes later.
-- Triggers are created after this file, so this data is not checked by them.

INSERT INTO Branch (BranchID, Name, Street, District, City, PostalCode, Phone, ManagerStartDate, ManagerStaffID) VALUES
(1, N'Kadıköy', N'Bahariye Cad. 42', N'Kadıköy', N'İstanbul', '34710', '+902165550101', NULL, NULL),
(2, N'Beşiktaş', N'Barbaros Blv. 18', N'Beşiktaş', N'İstanbul', '34353', '+902125550102', NULL, NULL),
(3, N'Üsküdar', N'Selmani Pak Cad. 7', N'Üsküdar', N'İstanbul', '34664', '+902165550103', NULL, NULL);

-- StaffID is IDENTITY: 1-3 doctors, 4 receptionist, 5 lab technician, 6 purchasing officer, 7 biomedical technician, 8-10 managers
INSERT INTO Staff (IdentityNo, FirstName, LastName, StaffType, Specialty, Title, Email, HireDate, IsActive, BranchID) VALUES
('41283650971', N'Ahmet', N'Yılmaz', 'doctor', N'Cardiology', N'Prof. Dr.', 'ahmet.yilmaz@meditrack.com', '2019-03-04', 1, 1),
('35627184093', N'Elif', N'Demir', 'doctor', N'Pediatrics', N'Uzm. Dr.', 'elif.demir@meditrack.com', '2021-09-13', 1, 2),
('28940613755', N'Mehmet', N'Kaya', 'doctor', N'Dermatology', N'Dr.', 'mehmet.kaya@meditrack.com', '2023-02-01', 1, 3),
('52318407629', N'Ayşe', N'Çelik', 'receptionist', NULL, N'', 'ayse.celik@meditrack.com', '2022-05-16', 1, 1),
('19750342861', N'Fatma', N'Koç', 'lab_technician', NULL, N'', 'fatma.koc@meditrack.com', '2020-10-05', 1, 1),
('60482917355', N'Emre', N'Aydın', 'purchasing_officer', NULL, N'', 'emre.aydin@meditrack.com', '2021-01-11', 1, 1),
('33861502947', N'Selin', N'Yıldız', 'biomedical_technician', NULL, N'', 'selin.yildiz@meditrack.com', '2022-08-22', 1, 2),
('47096281533', N'Hakan', N'Öztürk', 'clinic_manager', NULL, N'', 'hakan.ozturk@meditrack.com', '2018-06-01', 1, 1),
('25174930687', N'Derya', N'Arslan', 'clinic_manager', NULL, N'', 'derya.arslan@meditrack.com', '2019-11-18', 1, 2),
('58639027419', N'Murat', N'Şahin', 'clinic_manager', NULL, N'', 'murat.sahin@meditrack.com', '2020-02-03', 1, 3);

-- circular FK: Branch is inserted first without a manager, the manager is set after Staff exists
UPDATE Branch SET ManagerStaffID = 8,  ManagerStartDate = '2018-06-01' WHERE BranchID = 1;
UPDATE Branch SET ManagerStaffID = 9,  ManagerStartDate = '2020-01-06' WHERE BranchID = 2;
UPDATE Branch SET ManagerStaffID = 10, ManagerStartDate = '2021-03-01' WHERE BranchID = 3;

INSERT INTO StaffPhone (Phone, StaffID) VALUES
('+905325550201', 1), ('+905335550202', 2), ('+905425550203', 3), ('+905355550204', 4), ('+905365550205', 5),
('+905375550206', 6), ('+905385550207', 7), ('+905395550208', 8), ('+905415550209', 9), ('+905435550210', 10);

INSERT INTO StaffLeave (StartDate, StaffID, EndDate, Reason) VALUES
('2026-07-06', 1, '2026-07-17', 'annual'),
('2026-08-03', 2, '2026-08-14', 'annual'),
('2026-10-12', 3, '2026-10-14', 'congress'),
('2026-11-09', 4, '2026-11-10', 'sick'),
('2026-12-28', 2, '2027-01-01', 'annual');

-- PatientID is IDENTITY: 1-8 in this order (3 and 4 are children)
INSERT INTO Patient (IdentityNo, FirstName, LastName, BirthDate, Sex, Email, Street, District, City, PostalCode, BloodType, RegisteredAt) VALUES
('14672830955', N'Ali', N'Yıldırım', '1968-04-12', 'M', 'ali.yildirim@example.com', N'Moda Cad. 15', N'Kadıköy', N'İstanbul', '34710', 'A+', '2025-02-10T09:40:00'),
('36519048277', N'Merve', N'Aksoy', '1985-09-23', 'F', 'merve.aksoy@example.com', N'Hakimiyet Cad. 8', N'Üsküdar', N'İstanbul', '34664', '0+', '2025-06-03T14:05:00'),
('70248513693', N'Can', N'Polat', '2018-03-05', 'M', NULL, N'Ihlamur Yolu 21', N'Beşiktaş', N'İstanbul', '34353', 'B+', '2025-09-18T11:20:00'),
('71593062847', N'Defne', N'Güneş', '2020-07-19', 'F', NULL, N'Çırağan Cad. 33', N'Beşiktaş', N'İstanbul', '34349', NULL, '2026-01-22T10:10:00'),
('12083746599', N'Hüseyin', N'Kurt', '1955-11-30', 'M', NULL, N'Söğütlüçeşme Cad. 4', N'Kadıköy', N'İstanbul', '34714', 'AB-', '2025-03-27T15:30:00'),
('45930172681', N'Zehra', N'Özdemir', '1992-02-14', 'F', 'zehra.ozdemir@example.com', N'Bağdat Cad. 210', N'Maltepe', N'İstanbul', '34846', 'A-', '2026-04-08T13:15:00'),
('29461805737', N'Burak', N'Şimşek', '1979-12-28', 'M', 'burak.simsek@example.com', N'Çavuşdere Cad. 52', N'Üsküdar', N'İstanbul', '34664', '0-', '2026-05-14T16:45:00'),
('63815290475', N'Ece', N'Tan', '2001-06-08', 'F', 'ece.tan@example.com', N'Acıbadem Cad. 77', N'Kadıköy', N'İstanbul', '34718', 'B-', '2026-12-10T12:00:00');

INSERT INTO PatientPhone (Phone, PatientID) VALUES
('+905305550301', 1), ('+905315550302', 2), ('+905325550303', 3), ('+905335550304', 4), ('+905345550305', 5),
('+905355550306', 6), ('+905365550307', 7), ('+905375550308', 8), ('+902165550309', 5);

INSERT INTO PatientAllergy (Allergy, PatientID) VALUES
(N'Penicillin', 1), (N'Pollen', 3), (N'Peanut', 4), (N'Latex', 6), (N'Aspirin', 7);

INSERT INTO PatientChronicCondition (DiagnosisCode, PatientID) VALUES
('I10', 1), ('E78.5', 1), ('E11', 5), ('I10', 5), ('J45', 7);

INSERT INTO Room (RoomNo, BranchID, RoomType, Floor) VALUES
('1-01', 1, 'consultation', 1), ('1-02', 1, 'ecg', 1), ('1-03', 1, 'laboratory', 1),
('1-01', 2, 'consultation', 1), ('1-02', 2, 'laboratory', 1), ('2-01', 2, 'ultrasound', 2),
('1-01', 3, 'consultation', 1), ('1-02', 3, 'intervention', 1), ('2-01', 3, 'ultrasound', 2), ('0-01', 3, 'storage', 0);

-- WeekDay: 1 = Monday
INSERT INTO DoctorSchedule (ScheduleID, WeekDay, StartTime, EndTime, SlotMinutes, ValidFrom, ValidTo, StaffID, BranchID) VALUES
(1, 1, '09:00', '12:00', 20, '2026-01-01', NULL, 1, 1),
(2, 3, '13:00', '17:00', 20, '2026-01-01', NULL, 1, 1),
(3, 2, '09:00', '13:00', 15, '2026-01-01', NULL, 2, 2),
(4, 4, '09:00', '13:00', 15, '2026-01-01', NULL, 2, 2),
(5, 5, '10:00', '16:00', 30, '2026-01-01', NULL, 3, 3),
(6, 1, '13:00', '17:00', 30, '2026-01-01', '2026-12-31', 3, 3);

-- 7 -> 8 -> 9 is a rescheduling chain; RegisteredByStaffID is NULL for online bookings
SET IDENTITY_INSERT Appointment ON;
INSERT INTO Appointment (AppointmentID, AppointmentStart, Status, BookedAt, Channel, CheckedInAt, CancelledAt, CancelReason, PatientID, ScheduleID, RegisteredByStaffID, RescheduledFromID) VALUES
(1,  '2026-11-30T09:00:00', 'completed', '2026-11-20T10:15:00', 'online',    '2026-11-30T08:50:00', NULL, NULL, 1, 1, NULL, NULL),
(2,  '2026-12-07T09:20:00', 'completed', '2026-12-01T11:30:00', 'phone',     '2026-12-07T09:10:00', NULL, NULL, 5, 1, 4, NULL),
(3,  '2026-12-01T09:15:00', 'completed', '2026-11-27T16:00:00', 'reception', '2026-12-01T09:05:00', NULL, NULL, 3, 3, 4, NULL),
(4,  '2026-12-04T10:30:00', 'completed', '2026-11-25T09:45:00', 'online',    '2026-12-04T10:20:00', NULL, NULL, 2, 5, NULL, NULL),
(5,  '2026-12-11T11:00:00', 'completed', '2026-12-08T14:20:00', 'phone',     '2026-12-11T10:55:00', NULL, NULL, 7, 5, 4, NULL),
(6,  '2026-12-10T10:00:00', 'no_show',   '2026-12-03T20:10:00', 'online',    NULL, NULL, NULL, 4, 4, NULL, NULL),
(7,  '2026-12-02T13:20:00', 'cancelled', '2026-11-24T12:00:00', 'online',    NULL, '2026-12-01T09:30:00', 'rescheduled', 6, 2, NULL, NULL),
(8,  '2026-12-09T13:40:00', 'cancelled', '2026-12-01T09:30:00', 'phone',     NULL, '2026-12-08T15:00:00', 'rescheduled', 6, 2, 4, 7),
(9,  '2027-01-06T14:00:00', 'scheduled', '2026-12-08T15:00:00', 'phone',     NULL, NULL, NULL, 6, 2, 4, 8),
(10, '2026-12-15T10:00:00', 'cancelled', '2026-12-09T10:40:00', 'reception', NULL, '2026-12-14T17:25:00', 'patient_request', 3, 3, 4, NULL);
SET IDENTITY_INSERT Appointment OFF;

SET IDENTITY_INSERT Examination ON;
INSERT INTO Examination (ExaminationID, StartedAt, Complaint, Findings, DoctorNotes, AppointmentID) VALUES
(1, '2026-11-30T09:04:00', N'Headache and high blood pressure at home', N'Blood pressure 155/95, regular heart rhythm', N'Control in one month', 1),
(2, '2026-12-07T09:25:00', N'Chest pain when climbing stairs', N'No murmur, blood pressure 140/85', N'Stress test may be needed', 2),
(3, '2026-12-01T09:18:00', N'Fever, sore throat and stomach ache for two days', N'Temperature 38.4, red throat', NULL, 3),
(4, '2026-12-04T10:33:00', N'Growing mole on the back', N'Irregular mole, 7 mm', N'Removed and sent to pathology', 4),
(5, '2026-12-11T11:02:00', N'Painless lump on the neck and dry skin', N'Mobile cyst, 12 mm', NULL, 5);
SET IDENTITY_INSERT Examination OFF;

INSERT INTO ExaminationDiagnosis (DiagnosisCode, ExaminationID, IsPrimary) VALUES
('I10', 1, 1), ('E78.5', 1, 0), ('I20.9', 2, 1), ('E11.9', 2, 0), ('J06.9', 3, 1), ('D22.9', 4, 1), ('L72.0', 5, 1);

INSERT INTO ExaminationPrescription (Medication, ExaminationID, Dose, Frequency, DurationDays) VALUES
(N'Amlodipine', 1, N'5 mg', N'Once a day', 30),
(N'Atorvastatin', 1, N'20 mg', N'Once a day', 30),
(N'Nitroglycerin', 2, N'0.4 mg', N'When needed', 30),
(N'Paracetamol syrup', 3, N'5 ml', N'Every 6 hours', 5),
(N'Fusidic acid cream', 4, N'Thin layer', N'Twice a day', 7);

-- 1-3 consultation, 4-8 lab test, 9-13 procedure
INSERT INTO [Service] (ServiceID, Name, Category, CurrentPrice, IsActive) VALUES
(1, N'Cardiology consultation', 'consultation', 1500.00, 1),
(2, N'Pediatrics consultation', 'consultation', 1200.00, 1),
(3, N'Dermatology consultation', 'consultation', 1200.00, 1),
(4, N'Fasting glucose', 'lab_test', 150.00, 1),
(5, N'Hemoglobin', 'lab_test', 180.00, 1),
(6, N'Total cholesterol', 'lab_test', 200.00, 1),
(7, N'TSH', 'lab_test', 250.00, 1),
(8, N'Urine pH', 'lab_test', 120.00, 1),
(9, N'ECG', 'procedure', 600.00, 1),
(10, N'Abdominal ultrasound', 'procedure', 1400.00, 1),
(11, N'Neck ultrasound', 'procedure', 1100.00, 1),
(12, N'Minor skin excision', 'procedure', 3000.00, 1),
(13, N'Wound suturing', 'procedure', 1800.00, 1);

INSERT INTO LabTest (ServiceID, SampleType, Unit, RefMin, RefMax) VALUES
(4, 'blood', N'mg/dL', 70, 100),
(5, 'blood', N'g/dL', 11.5, 17),
(6, 'blood', N'mg/dL', 0, 200),
(7, 'blood', N'mIU/L', 0.4, 4),
(8, 'urine', N'pH', 4.5, 8);

INSERT INTO ProcedureType (ServiceID, DurationMinutes, RequiredRoomType) VALUES
(9, 15, 'ecg'), (10, 30, 'ultrasound'), (11, 20, 'ultrasound'), (12, 45, 'intervention'), (13, 30, 'intervention');

INSERT INTO Device (DeviceID, SerialNo, DeviceType, Model, Manufacturer, PurchaseDate, WarrantyEnd, Status, BranchID, RoomNo) VALUES
(1, N'ECG-2023-0417', 'ecg', N'PageWriter TC50', N'Philips', '2023-04-10', '2026-04-10', 'active', 1, '1-02'),
(2, N'US-2022-1180', 'ultrasound', N'LOGIQ P9', N'GE HealthCare', '2022-11-21', '2025-11-21', 'active', 2, '2-01'),
(3, N'US-2024-0032', 'ultrasound', N'DC-70', N'Mindray', '2024-01-15', '2027-01-15', 'active', 3, '2-01'),
(4, N'AN-2023-0655', 'analyzer', N'BS-240', N'Mindray', '2023-06-05', '2026-06-05', 'active', 1, '1-03'),
(5, N'CF-2021-0291', 'centrifuge', N'EBA 200', N'Hettich', '2021-02-18', '2023-02-18', 'under_maintenance', 2, '1-02'),
(6, N'EL-2024-0108', 'other', N'VIO 3', N'Erbe', '2024-03-12', '2027-03-12', 'active', 3, '1-02'),
(7, N'ECG-2015-0073', 'ecg', N'MAC 1200', N'GE HealthCare', '2015-05-20', NULL, 'retired', NULL, NULL);

INSERT INTO DeviceMaintenance (MaintenanceType, ScheduledDate, DeviceID, CompletedDate, Description) VALUES
('preventive', '2026-03-10', 1, '2026-03-10', N'Yearly check, cables replaced'),
('calibration', '2026-06-15', 2, '2026-06-16', N'Probe calibration'),
('fault_repair', '2026-09-02', 3, '2026-09-05', N'Screen failure repaired'),
('calibration', '2026-08-20', 4, '2026-08-20', N'Calibration with control serum'),
('preventive', '2026-12-14', 5, NULL, N'Rotor and motor check');

SET IDENTITY_INSERT [Procedure] ON;
INSERT INTO [Procedure] (ProcedureID, ScheduledStart, ScheduledEnd, Status, PerformedAt, Notes, ServiceID, ExaminationID, BranchID, RoomNo, DeviceID, PerformedByStaffID) VALUES
(1, '2026-11-30T09:30:00', '2026-11-30T09:45:00', 'performed', '2026-11-30T09:32:00', N'Normal sinus rhythm', 9, 1, 1, '1-02', 1, 1),
(2, '2026-12-07T10:00:00', '2026-12-07T10:15:00', 'performed', '2026-12-07T10:03:00', N'ST depression', 9, 2, 1, '1-02', 1, 1),
(3, '2026-12-01T10:00:00', '2026-12-01T10:30:00', 'performed', '2026-12-01T10:05:00', N'No abnormality', 10, 3, 2, '2-01', 2, 2),
(4, '2026-12-04T14:00:00', '2026-12-04T14:45:00', 'performed', '2026-12-04T14:02:00', N'Mole removed, 3 stitches', 12, 4, 3, '1-02', 6, 3),
(5, '2026-12-14T10:00:00', '2026-12-14T10:20:00', 'cancelled', NULL, NULL, 11, 5, 3, '2-01', 3, 3),
(6, '2027-01-08T14:00:00', '2027-01-08T14:45:00', 'scheduled', NULL, NULL, 12, 5, 3, '1-02', 6, 3);
SET IDENTITY_INSERT [Procedure] OFF;

INSERT INTO LabRequest (ExaminationID, ServiceID, ResultValue, ResultAt) VALUES
(1, 4, 95, '2026-11-30T15:10:00'),
(1, 6, 232, '2026-11-30T15:10:00'), -- above the reference range
(2, 4, 168, '2026-12-07T15:40:00'), -- above the reference range
(2, 5, 13.8, '2026-12-07T15:40:00'),
(3, 5, 10.9, '2026-12-01T16:20:00'), -- below the reference range
(5, 7, NULL, NULL); -- result not entered yet

INSERT INTO InsuranceCompany (CompanyID, Name, Type) VALUES
(1, N'SGK', 'public'),
(2, N'Marmara Sigorta', 'private'),
(3, N'Boğaz Sigorta', 'private'),
(4, N'Anka Sigorta', 'private'),
(5, N'Çınar Sağlık', 'private');

INSERT INTO InsurancePolicy (PatientID, CompanyID, PolicyNo, ValidFrom, ValidTo) VALUES
(1, 1, 'SGK-100245', '2026-01-01', '2026-12-31'),
(5, 1, 'SGK-100871', '2026-01-01', '2026-12-31'),
(3, 2, 'MRM-2026-0418', '2026-03-01', '2027-02-28'),
(2, 3, 'BGZ-2026-1133', '2026-06-15', '2027-06-14'),
(6, 2, 'MRM-2025-0902', '2025-05-01', '2026-04-30'); -- expired

-- SGK covers every lab test (needed by V5)
INSERT INTO Coverage (CompanyID, ServiceID, CoveragePercent) VALUES
(1, 1, 80), (1, 4, 90), (1, 5, 90), (1, 6, 90), (1, 7, 90), (1, 8, 90), (1, 9, 80),
(2, 2, 70), (2, 5, 60), (2, 10, 50),
(3, 3, 50), (3, 12, 60);

SET IDENTITY_INSERT Invoice ON;
INSERT INTO Invoice (InvoiceID, IssuedAt, ClaimStatus, InsurerPaidAmount, ExaminationID, CompanyID, PreparedByStaffID) VALUES
(1, '2026-11-30T10:30:00', 'paid', 1995.00, 1, 1, 4),
(2, '2026-12-07T10:40:00', 'partially_paid', 1000.00, 2, 1, 4),
(3, '2026-12-01T11:00:00', 'submitted', NULL, 3, 2, 4),
(4, '2026-12-04T15:10:00', 'not_submitted', NULL, 4, 3, 4),
(5, '2026-12-11T11:30:00', NULL, NULL, 5, NULL, 4); -- patient without insurance
SET IDENTITY_INSERT Invoice OFF;

-- PatientShare is computed, so it is not inserted
INSERT INTO InvoiceLine (InvoiceID, ServiceID, Quantity, UnitPrice, InsurerShare) VALUES
(1, 1, 1, 1500.00, 1200.00), (1, 4, 1, 150.00, 135.00), (1, 6, 1, 200.00, 180.00), (1, 9, 1, 600.00, 480.00),
(2, 1, 1, 1500.00, 1200.00), (2, 4, 1, 150.00, 135.00), (2, 5, 1, 180.00, 162.00), (2, 9, 1, 600.00, 480.00),
(3, 2, 1, 1200.00, 840.00), (3, 5, 1, 180.00, 108.00), (3, 10, 1, 1400.00, 700.00),
(4, 3, 1, 1200.00, 600.00), (4, 12, 1, 3000.00, 1800.00),
(5, 3, 1, 1200.00, 0.00), (5, 7, 1, 250.00, 0.00);

-- invoices 1 and 3 are fully paid, the others still have a balance
INSERT INTO InvoicePayment (PaidAt, InvoiceID, Amount, Method) VALUES
('2026-11-30T10:35:00', 1, 200.00, 'cash'),
('2026-12-03T14:00:00', 1, 255.00, 'card'),
('2026-12-07T10:45:00', 2, 253.00, 'card'),
('2026-12-01T11:05:00', 3, 1132.00, 'card'),
('2026-12-04T15:15:00', 4, 1000.00, 'transfer'),
('2026-12-14T09:50:00', 4, 500.00, 'transfer'),
('2026-12-11T11:35:00', 5, 450.00, 'cash');

INSERT INTO Item (ItemID, Name, Category, Unit, UnitCost) VALUES
(1, N'Nitrile glove M', 'glove', N'box', 120.00),
(2, N'Syringe 5 ml', 'syringe', N'piece', 4.50),
(3, N'Blood collection tube', 'other', N'piece', 6.00),
(4, N'Glucose test kit', 'test_kit', N'piece', 25.00),
(5, N'Ultrasound gel', 'gel', N'ml', 0.30),
(6, N'Sterile gauze', 'dressing', N'piece', 3.00),
(7, N'ECG electrode', 'other', N'piece', 5.00),
(8, N'Suture set', 'other', N'piece', 85.00);

INSERT INTO ServiceItem (ServiceID, ItemID, QuantityPerUse) VALUES
(4, 2, 1), (4, 4, 1), (5, 2, 1), (5, 3, 1), (6, 3, 1),
(9, 7, 10), (10, 5, 30), (12, 1, 0.02), (12, 6, 4), (12, 8, 1);

-- (1, 7), (2, 2) and (3, 1) are below the critical level
INSERT INTO BranchStock (BranchID, ItemID, QuantityOnHand, CriticalLevel) VALUES
(1, 2, 500, 100), (1, 3, 300, 100), (1, 4, 60, 50), (1, 7, 15, 50),
(2, 2, 80, 100), (2, 3, 200, 50), (2, 5, 2000, 500),
(3, 1, 5, 10), (3, 6, 400, 100), (3, 8, 12, 10);

INSERT INTO Supplier (SupplierID, Name, TaxNo, Email, Street, District, City, PostalCode) VALUES
(1, N'Anadolu Medikal', '3810456721', 'siparis@anadolumedikal.example.com', N'Perpa Tic. Mrk. 11', N'Şişli', N'İstanbul', '34384'),
(2, N'Ege Sağlık Ürünleri', '4726091835', 'satis@egesaglik.example.com', N'Ankara Asfaltı 120', N'Bornova', N'İzmir', '35100'),
(3, N'Delta Laboratuvar', '2950817364', 'info@deltalab.example.com', N'Ostim Cad. 64', N'Yenimahalle', N'Ankara', '06374'),
(4, N'Boğaziçi Sarf', '6143280759', 'siparis@bogazicisarf.example.com', N'İmes Sanayi 5', N'Ümraniye', N'İstanbul', '34776'),
(5, N'Cerrahi Destek', '7302695148', NULL, N'Nilüfer Cad. 29', N'Nilüfer', N'Bursa', '16140');

INSERT INTO SupplierPhone (Phone, SupplierID) VALUES
('+902125550401', 1), ('+902325550402', 2), ('+903125550403', 3), ('+902165550404', 4), ('+902245550405', 5);

-- items 1, 2 and 7 have two suppliers, so that the suppliers can be ranked
INSERT INTO SupplierItem (SupplierID, ItemID, UnitPrice, LeadTimeDays) VALUES
(1, 1, 118.00, 3), (4, 1, 125.00, 1),
(1, 2, 4.50, 2), (3, 2, 4.20, 5),
(1, 7, 5.20, 3), (2, 7, 4.80, 7),
(3, 4, 24.00, 7), (2, 5, 0.28, 7), (5, 8, 82.00, 10);

SET IDENTITY_INSERT PurchaseOrder ON;
INSERT INTO PurchaseOrder (PurchaseOrderID, OrderDate, ExpectedDate, Status, SupplierID, DeliveryBranchID, PlacedByStaffID) VALUES
(1, '2026-10-05', '2026-10-08', 'received', 1, 1, 6),
(2, '2026-11-02', '2026-11-09', 'received', 3, 1, 6), -- delivered late
(3, '2026-11-23', '2026-11-30', 'partially_received', 2, 2, 6),
(4, '2026-12-14', '2026-12-21', 'sent', 2, 1, 6),
(5, '2026-12-16', NULL, 'draft', 4, 3, 6);
SET IDENTITY_INSERT PurchaseOrder OFF;

INSERT INTO PurchaseOrderLine (PurchaseOrderID, ItemID, OrderedQty, UnitPrice, ReceivedQty, ReceivedAt) VALUES
(1, 2, 300, 4.50, 300, '2026-10-08T11:00:00'),
(1, 7, 50, 5.20, 50, '2026-10-08T11:00:00'),
(2, 4, 50, 24.00, 50, '2026-11-12T14:30:00'),
(3, 5, 1500, 0.28, 1000, '2026-11-30T10:20:00'),
(4, 7, 200, 4.80, NULL, NULL),
(5, 1, 30, 125.00, NULL, NULL);

SET IDENTITY_INSERT StockTransfer ON;
INSERT INTO StockTransfer (TransferID, TransferDate, Status, FromBranchID, ToBranchID, InitiatedByStaffID) VALUES
(1, '2026-10-20', 'received', 1, 2, 6),
(2, '2026-11-05', 'received', 1, 2, 6),
(3, '2026-11-18', 'cancelled', 2, 1, 6),
(4, '2026-12-16', 'shipped', 1, 2, 6),
(5, '2026-12-17', 'requested', 1, 2, 6);
SET IDENTITY_INSERT StockTransfer OFF;

INSERT INTO StockTransferItem (TransferID, ItemID, Quantity) VALUES
(1, 2, 100), (1, 3, 50), (2, 3, 80), (3, 3, 40), (4, 2, 60), (5, 2, 50);
GO
