/* 02_tables.sql
   CREATE TABLE statements with ALL constraints named (PK_, FK_, UQ_, CK_, DF_). Create parent tables first; add circular FKs with ALTER TABLE at the end of this file.
   The current database is already $(DbName) (set by 01_create_database.sql). Do not add USE statements. */

SET QUOTED_IDENTIFIER ON;
GO

CREATE TABLE Patient(
	PatientID int IDENTITY(1,1) NOT NULL,
	IdentityNo varchar(11) NOT NULL,
	FirstName nvarchar(50) NOT NULL,
	LastName nvarchar(50) NOT NULL,
	BirthDate date NOT NULL,
	Sex varchar(1) NOT NULL, -- F or M
	Email varchar(40) NULL,
	Street nvarchar(100) NOT NULL,
	District nvarchar(50) NOT NULL,
	City nvarchar(50) NOT NULL,
	PostalCode varchar(20) NOT NULL,
	BloodType varchar(3) NULL, -- e.g. 0+, AB-
	RegisteredAt datetime2 NOT NULL CONSTRAINT DF_Patient_RegisteredAt DEFAULT SYSDATETIME(),
	CONSTRAINT CK_Patient_EmailFormat CHECK(Email LIKE '%_@_%._%'),
	CONSTRAINT PK_Patient PRIMARY KEY (PatientID),
	CONSTRAINT CK_Patient_BirthDateNotInFuture CHECK (BirthDate <= CAST(GETDATE() AS date)),
	CONSTRAINT UQ_Patient_IdentityNo UNIQUE (IdentityNo),
	CONSTRAINT CK_Patient_BloodTYPE CHECK ((BloodType IS NULL) OR BloodType IN ('0+', '0-', 'A-', 'A+', 'B+', 'B-', 'AB+', 'AB-'))
);

CREATE TABLE Branch(
	BranchID int NOT NULL,
	Name nvarchar(50) NOT NULL,
	Street nvarchar(100) NOT NULL,
	District nvarchar(50) NOT NULL,
	City nvarchar(50) NOT NULL,
	PostalCode varchar(20) NOT NULL,
	Phone varchar(20) NOT NULL,
	ManagerStartDate date NULL,
	ManagerStaffID int NULL, -- alter table after Staff to add as a FK
--	CONSTRAINT UQ_Branch_ManagerStaffID UNIQUE (ManagerStaffID), this is deleted because unique only allows 1 NULL entry in the whole table
	CONSTRAINT PK_Branch PRIMARY KEY (BranchID)
);
CREATE UNIQUE INDEX UQ_Branch_ManagerStaffID
ON Branch(ManagerStaffID)
WHERE ManagerStaffID IS NOT NULL;

CREATE TABLE Staff(
	StaffID int IDENTITY(1,1) NOT NULL,
	IdentityNo varchar(11) NOT NULL,
	FirstName nvarchar(50) NOT NULL,
	LastName nvarchar(50) NOT NULL,
	StaffType nvarchar(30) NOT NULL,
	Specialty nvarchar(30) NULL,
	Title nvarchar(10) NOT NULL,
	Email varchar(40) NOT NULL,
	HireDate date NOT NULL,
	IsActive bit NOT NULL CONSTRAINT
	DF_Staff_IsActive DEFAULT 1,
	BranchID int NOT NULL,
	CONSTRAINT PK_Staff PRIMARY KEY (StaffID),
	CONSTRAINT CK_Staff_EmailFormat CHECK(Email LIKE '%_@_%._%'),
	CONSTRAINT FK_Staff_Branch_BranchID FOREIGN KEY (BranchID) REFERENCES Branch(BranchID) ON DELETE NO ACTION ON UPDATE NO ACTION,
	CONSTRAINT UQ_Staff_IdentityNo UNIQUE (IdentityNo),
	CONSTRAINT CK_Staff_Title CHECK (Title IN (N'Dr.', N'Uzm. Dr.', N'Doç. Dr.', N'Prof. Dr.', N''))
);
-- alter Branch to add FK to Staff
ALTER TABLE Branch
ADD CONSTRAINT FK_Branch_Staff_ManagerStaffID
FOREIGN KEY (ManagerStaffID)
REFERENCES Staff(StaffID) ON DELETE NO ACTION ON UPDATE NO ACTION;

CREATE TABLE Room(
	RoomNo varchar(20) NOT NULL,
	BranchID int NOT NULL,
	RoomType varchar(20) NOT NULL,
	Floor int NOT NULL,
	CONSTRAINT PK_Room PRIMARY KEY (BranchID, RoomNo),
	CONSTRAINT FK_Room_Branch_BranchID FOREIGN KEY (BranchID)
		REFERENCES Branch(BranchID)
		ON DELETE CASCADE
		ON UPDATE NO ACTION,
	CONSTRAINT CK_Room_RoomType CHECK (RoomType IN ( 'consultation', 'ultrasound', 'ecg', 'intervention', 'laboratory', 'storage'))
);

CREATE TABLE DoctorSchedule(
	ScheduleID int NOT NULL,
	WeekDay int NOT NULL,
	StartTime time NOT NULL,
	EndTime time NOT NULL,
	SlotMinutes int NOT NULL,
	ValidFrom date NOT NULL,
	ValidTo date NULL,
	StaffID int NOT NULL,
	BranchID int NOT NULL,
	CONSTRAINT CK_DoctorSchedule_SlotTime CHECK (SlotMinutes IN (10, 15, 20, 30)),
	CONSTRAINT CK_DoctorSchedule_EndTime CHECK (EndTime > StartTime),
	CONSTRAINT CK_DoctorSchedule_WeekDay CHECK (1 <= WeekDay AND WeekDay <= 7),
	CONSTRAINT PK_DoctorSchedule PRIMARY KEY (ScheduleID),
	CONSTRAINT FK_DoctorSchedule_Staff_StaffID FOREIGN KEY (StaffID) REFERENCES Staff(StaffID) ON DELETE NO ACTION ON UPDATE NO ACTION,
	CONSTRAINT FK_DoctorSchedule_Branch_BranchID FOREIGN KEY (BranchID) REFERENCES Branch(BranchID) ON DELETE NO ACTION ON UPDATE NO ACTION,
	CONSTRAINT CK_DoctorSchedule_ValidDates CHECK (ValidTo IS NULL OR ValidTo >= ValidFrom)
);

CREATE TABLE Appointment(
	AppointmentID int IDENTITY(1,1) NOT NULL,
	AppointmentStart datetime2 NOT NULL,
	Status varchar(20) NOT NULL CONSTRAINT
	DF_Appointment_Status DEFAULT 'scheduled',
	BookedAt datetime2 NOT NULL,
	Channel varchar(20) NOT NULL,
	CheckedInAt datetime2 NULL,
	CancelledAt datetime2 NULL,
	CancelReason varchar(20) NULL,
	PatientID int NOT NULL,
	ScheduleID int NOT NULL,
	RegisteredByStaffID int NULL,
	RescheduledFromID int NULL, -- later alter table to add self-FK 
	WaitingDays AS DATEDIFF(day, BookedAt, AppointmentStart),
	--CONSTRAINT UQ_Appointment_RescheduledFromID UNIQUE (RescheduledFromID),  this is deleted because unique only allows 1 NULL entry in the whole table
	CONSTRAINT FK_Appointment_Staff_RegisteredByStaffID FOREIGN KEY (RegisteredByStaffID) REFERENCES Staff(StaffID) ON DELETE NO ACTION ON UPDATE NO ACTION,
	CONSTRAINT FK_Appointment_DoctorSchedule_ScheduleID FOREIGN KEY (ScheduleID) REFERENCES DoctorSchedule(ScheduleID) ON DELETE NO ACTION ON UPDATE NO ACTION,
	CONSTRAINT FK_Appointment_Patient_PatientID FOREIGN KEY (PatientID) REFERENCES Patient(PatientID) ON DELETE NO ACTION ON UPDATE NO ACTION,
	CONSTRAINT CK_Appointment_ValidCancelReason CHECK (CancelReason IN ('patient_request', 'clinic_request', 'rescheduled')),
	CONSTRAINT CK_Appointment_CancelReasonNullUnlessCanceleld CHECK ((Status = 'cancelled' AND CancelReason IS NOT NULL) OR (Status != 'cancelled' AND CancelReason IS NULL)), -- pq' + p'q -> XOR 
	CONSTRAINT CK_Appointment_CancellNullUnlessCancelled CHECK ((Status = 'cancelled' AND CancelledAt IS NOT NULL) OR (Status != 'cancelled' AND CancelledAt IS NULL)), -- pq' + p'q -> XOR
	CONSTRAINT CK_Appointment_Status CHECK (Status IN ('scheduled', 'completed', 'cancelled', 'no_show')),
	CONSTRAINT CK_Appointment_Channel CHECK (Channel IN ('online', 'reception', 'phone')),
	CONSTRAINT PK_Appointment PRIMARY KEY (AppointmentID)
);
CREATE UNIQUE INDEX UQ_Appointment_RescheduledFromID
ON Appointment(RescheduledFromID)
WHERE RescheduledFromID IS NOT NULL;

ALTER TABLE Appointment
ADD CONSTRAINT FK_Appointment_Appointment_RescheduledFromID 
FOREIGN KEY (RescheduledFromID)
REFERENCES Appointment(AppointmentID) ON DELETE NO ACTION ON UPDATE NO ACTION; 

CREATE TABLE Examination(
	ExaminationID int IDENTITY(1,1) NOT NULL,
	StartedAt datetime2 NOT NULL,
	Complaint nvarchar(400) NOT NULL,
	Findings nvarchar(400) NULL,
	DoctorNotes nvarchar(400) NULL,
	AppointmentID int NOT NULL,
	CONSTRAINT FK_Examination_Appointment_AppointmentID FOREIGN KEY (AppointmentID) REFERENCES Appointment(AppointmentID) ON DELETE NO ACTION ON UPDATE NO ACTION,
	CONSTRAINT UQ_Examination_AppointmentID UNIQUE (AppointmentID),
	CONSTRAINT PK_Examination PRIMARY KEY (ExaminationID)
);
CREATE TABLE [Service]( 
	ServiceID int NOT NULL,
	Name nvarchar(50) NOT NULL, -- this is defined unique in PS2_report, but not in the relational db diagram
	Category varchar(20) NOT NULL,
	CurrentPrice decimal(10, 2) NOT NULL,
	IsActive bit NOT NULL CONSTRAINT DF_Service_IsActive DEFAULT 1,
	CONSTRAINT CK_Service_PositivePrice CHECK(CurrentPrice >= 0),
	CONSTRAINT CK_Service_ValidCategory CHECK(Category IN ('consultation', 'lab_test', 'procedure')),
	CONSTRAINT PK_Service PRIMARY KEY (ServiceID)
);
CREATE TABLE Device( 
	DeviceID int NOT NULL,
	SerialNo nvarchar(50) NOT NULL,
	DeviceType varchar(10) NOT NULL,
	Model nvarchar(50) NOT NULL,
	Manufacturer nvarchar(50) NOT NULL,
	PurchaseDate date NOT NULL,
	WarrantyEnd date NULL,
	Status varchar(30) NOT NULL, 
	BranchID int NULL,
	RoomNo varchar(20) NULL,
	CONSTRAINT CK_Device_RoomBothOrNone CHECK ((BranchID IS NULL AND RoomNo IS NULL) OR (BranchID IS NOT NULL AND RoomNo IS NOT NULL)),
	CONSTRAINT FK_Device_Room_BranchID_RoomNo FOREIGN KEY (BranchID, RoomNo) REFERENCES Room(BranchID, RoomNo) ON DELETE SET NULL ON UPDATE NO ACTION,
	CONSTRAINT CK_Device_ValidStatus CHECK(Status IN ('active', 'under_maintenance', 'faulty', 'retired')),
	CONSTRAINT CK_Device_ValidEndDate CHECK(WarrantyEnd IS NULL OR WarrantyEnd >= PurchaseDate),
	CONSTRAINT CK_Device_ValidDeviceType CHECK(DeviceType IN ('ultrasound', 'ecg', 'analyzer', 'centrifuge', 'other')),
	CONSTRAINT UQ_Device_SerialNo UNIQUE (SerialNo),
	CONSTRAINT PK_Device PRIMARY KEY (DeviceID)
);

-- subtype of Service
CREATE TABLE LabTest(
	ServiceID int NOT NULL,
	SampleType varchar(10) NOT NULL,
	Unit nvarchar(10) NOT NULL, --unit of the result e.g. mg/dL
	RefMin decimal(21, 7) NULL,
	RefMax decimal(21, 7) NULL,
	CONSTRAINT CK_LabTest_ValidMinMax CHECK((RefMin IS NULL AND RefMax IS NULL) OR (RefMax IS NOT NULL AND RefMin IS NOT NULL AND RefMin < RefMax)),
	CONSTRAINT CK_LabTest_SampleTypes CHECK(SampleType IN ('blood', 'urine', 'swab', 'other')),
	CONSTRAINT PK_LabTest PRIMARY KEY (ServiceID),
	CONSTRAINT FK_LabTest_Service_ServiceID FOREIGN KEY (ServiceID) REFERENCES Service(ServiceID) ON DELETE CASCADE ON UPDATE NO ACTION
);

-- subtype of Service
CREATE TABLE ProcedureType(
	ServiceID int NOT NULL,
	DurationMinutes int NOT NULL,
	RequiredRoomType varchar(20) NOT NULL,
	CONSTRAINT CK_ProcedureType_ValidRoomType CHECK (RequiredRoomType IN ('consultation', 'ultrasound', 'ecg', 'intervention', 'laboratory', 'storage')),
	CONSTRAINT CK_ProcedureType_PosDurationMin CHECK(DurationMinutes > 0),
	CONSTRAINT  PK_ProcedureType PRIMARY KEY (ServiceID),
	CONSTRAINT FK_ProcedureType_Service_ServiceID FOREIGN KEY (ServiceID) REFERENCES Service(ServiceID) ON DELETE CASCADE ON UPDATE NO ACTION
);

CREATE TABLE [Procedure](
	ProcedureID int IDENTITY(1,1) NOT NULL,
	ScheduledStart datetime2 NOT NULL,
	ScheduledEnd datetime2 NOT NULL,
	Status varchar(20) NOT NULL CONSTRAINT
	DF_Procedure_Status DEFAULT 'scheduled',
	PerformedAt datetime2 NULL,
	Notes nvarchar(400) NULL,
	ServiceID int NOT NULL,
	ExaminationID int NOT NULL,
	BranchID int NOT NULL,
	RoomNo varchar(20) NOT NULL,
	DeviceID int NOT NULL,
	PerformedByStaffID int NOT NULL,
	CONSTRAINT FK_Procedure_Staff_PerformedByStaffID FOREIGN KEY (PerformedByStaffID) REFERENCES Staff(StaffID) ON DELETE NO ACTION ON UPDATE NO ACTION,
	CONSTRAINT FK_Procedure_Device_DeviceID FOREIGN KEY (DeviceID) REFERENCES Device(DeviceID) ON DELETE NO ACTION ON UPDATE NO ACTION,
	CONSTRAINT FK_Procedure_Room_BranchID_RoomNo FOREIGN KEY (BranchID, RoomNo) REFERENCES Room(BranchID, RoomNo) ON DELETE NO ACTION ON UPDATE NO ACTION,
	CONSTRAINT FK_Procedure_Examination_ExaminationID FOREIGN KEY (ExaminationID) REFERENCES Examination(ExaminationID) ON DELETE NO ACTION ON UPDATE NO ACTION,
	CONSTRAINT FK_Procedure_ProcedureType_ServiceID FOREIGN KEY (ServiceID) REFERENCES ProcedureType(ServiceID) ON DELETE NO ACTION ON UPDATE NO ACTION,
	CONSTRAINT CK_Procedure_ValidPerformedAt CHECK ((PerformedAt IS NULL AND Status != 'performed') OR (PerformedAt IS NOT NULL AND Status = 'performed')),
	CONSTRAINT CK_Procedure_ValidStatus CHECK (Status IN ('scheduled', 'performed', 'cancelled')),
	CONSTRAINT CK_Procedure_ValidDates CHECK (ScheduledEnd > ScheduledStart),
	CONSTRAINT PK_Procedure PRIMARY KEY (ProcedureID)
);

CREATE TABLE InsuranceCompany(
	CompanyID int NOT NULL,
	Name nvarchar(50) NOT NULL,
	Type varchar(10) NOT NULL,
	CONSTRAINT CK_InsuranceCompany_ValidType CHECK(Type IN ('public', 'private')),
	CONSTRAINT UQ_InsuranceCompany_Name UNIQUE (Name),
	CONSTRAINT PK_InsuranceCompany PRIMARY KEY (CompanyID)
);

CREATE TABLE Invoice(
	InvoiceID int IDENTITY(1,1) NOT NULL,
	IssuedAt datetime2 NOT NULL,
	ClaimStatus varchar(20) NULL,
	ClaimSubmittedAt datetime2 NULL,
	InsurerPaidAmount decimal(10,2) NULL,
	ExaminationID int NOT NULL,
	CompanyID int NULL,
	PreparedByStaffID int NOT NULL,
	CONSTRAINT FK_Invoice_Staff_PreparedByStaffID FOREIGN KEY (PreparedByStaffID) REFERENCES Staff(StaffID) ON DELETE NO ACTION ON UPDATE NO ACTION,
	CONSTRAINT FK_Invoice_InsuranceCompany_CompanyID FOREIGN KEY (CompanyID) REFERENCES InsuranceCompany(CompanyID) ON DELETE NO ACTION ON UPDATE NO ACTION,
	CONSTRAINT FK_Invoice_Examination_ExaminationID FOREIGN KEY (ExaminationID) REFERENCES Examination(ExaminationID) ON DELETE NO ACTION ON UPDATE NO ACTION,
	CONSTRAINT UQ_Invoice_ExaminationID UNIQUE (ExaminationID),
	CONSTRAINT CK_Invoice_PositiveAmount CHECK(InsurerPaidAmount IS NULL OR InsurerPaidAmount >= 0),
	CONSTRAINT CK_Invoice_ValidStatus CHECK(ClaimStatus IN ('not_submitted', 'submitted', 'paid', 'partially_paid', 'rejected')),
	CONSTRAINT CK_Invoice_ClaimOnlyWithInsurer CHECK ((CompanyID IS NULL AND ClaimStatus IS NULL) OR (CompanyID IS NOT NULL AND ClaimStatus IS NOT NULL)),
	CONSTRAINT CK_Invoice_ClaimAfterIssue CHECK (ClaimSubmittedAt IS NULL OR ClaimSubmittedAt >= IssuedAt),
	CONSTRAINT PK_Invoice PRIMARY KEY (InvoiceID)
);

CREATE TABLE Item(
	ItemID int NOT NULL,
	Name nvarchar(50) NOT NULL,
	Category varchar(20) NOT NULL,
	Unit nvarchar(10) NOT NULL,
	UnitCost decimal(10,2) NOT NULL,
	CONSTRAINT CK_Item_PosCost CHECK(UnitCost >= 0),
	CONSTRAINT CK_Item_ValidUnit CHECK(Unit IN ('piece', 'box', 'ml')),
	CONSTRAINT CK_Item_Valid_Category CHECK(Category IN ('glove', 'syringe', 'test_kit', 'gel', 'dressing', 'other')),
	CONSTRAINT UQ_Item_Name UNIQUE (Name),
	CONSTRAINT PK_Item PRIMARY KEY (ItemID)
);

CREATE TABLE Supplier(
	SupplierID int NOT NULL,
	Name nvarchar(100) NOT NULL,
	TaxNo varchar(10) NOT NULL,
	Email varchar(50) NULL,
	Street nvarchar(100) NOT NULL,
	District nvarchar(50) NOT NULL,
	City nvarchar(50) NOT NULL,
	PostalCode varchar(10) NOT NULL,
	CONSTRAINT CK_Supplier_EmailFormat CHECK(Email LIKE '%_@_%._%'),
	CONSTRAINT CK_Supplier_ValidTaxNo CHECK (TaxNo NOT LIKE '%[^0-9]%' AND LEN(TaxNo) = 10),
	CONSTRAINT UQ_Supplier_TaxNo UNIQUE (TaxNo),
	CONSTRAINT PK_Supplier PRIMARY KEY (SupplierID)
);

CREATE TABLE PurchaseOrder(
	PurchaseOrderID int IDENTITY(1,1) NOT NULL,
	OrderDate date NOT NULL,
	ExpectedDate date NULL,
	Status varchar(30) NOT NULL CONSTRAINT DF_PurchaseOrder_Status DEFAULT 'draft',
	SupplierID int NOT NULL,
	DeliveryBranchID int NOT NULL,
	PlacedByStaffID int NOT NULL,
	CONSTRAINT FK_PurchaseOrder_Staff_PlacedByStaffID FOREIGN KEY (PlacedByStaffID) REFERENCES Staff(StaffID) ON DELETE NO ACTION ON UPDATE NO ACTION,
	CONSTRAINT FK_PurchaseOrder_Branch_DeliveryBranchID FOREIGN KEY (DeliveryBranchID) REFERENCES Branch(BranchID) ON DELETE NO ACTION ON UPDATE NO ACTION,
	CONSTRAINT FK_PurchaseOrder_Supplier_SupplierID FOREIGN KEY (SupplierID) REFERENCES Supplier(SupplierID) ON DELETE NO ACTION ON UPDATE NO ACTION,
	CONSTRAINT CK_PurchaseOrder_ValidStatus CHECK(Status IN ('draft', 'sent', 'partially_received', 'received', 'cancelled')),
	CONSTRAINT CK_PurchaseOrder_ExpectedAfterOrder CHECK(ExpectedDate >= OrderDate),
	CONSTRAINT PK_PurchaseOrder PRIMARY KEY (PurchaseOrderID)
);

CREATE TABLE PatientPhone(
	Phone varchar(13) NOT NULL,
	PatientID int NOT NULL,
	CONSTRAINT PK_PatientPhone PRIMARY KEY (Phone, PatientID),
	CONSTRAINT FK_PatientPhone_Patient_PatientID FOREIGN KEY (PatientID) REFERENCES Patient(PatientID) ON DELETE CASCADE ON UPDATE NO ACTION,
	CONSTRAINT CK_PatientPhone_ValidPhone CHECK (Phone LIKE '+90[0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9]')
);

CREATE TABLE PatientAllergy(
	Allergy nvarchar(20) NOT NULL,
	PatientID int NOT NULL,
	CONSTRAINT FK_PatientAllergy_Patient_PatientID FOREIGN KEY (PatientID) REFERENCES Patient(PatientID) ON DELETE CASCADE ON UPDATE NO ACTION,
	CONSTRAINT PK_PatientAllergy PRIMARY KEY (Allergy, PatientID)
);

CREATE TABLE PatientChronicCondition(
	DiagnosisCode varchar(5) NOT NULL,
	PatientID int NOT NULL,
	CONSTRAINT PK_PatientChronicCondition PRIMARY KEY (PatientID, DiagnosisCode),
	CONSTRAINT FK_PatientChronicCondition_Patient_PatientID FOREIGN KEY (PatientID) REFERENCES Patient(PatientID) ON DELETE CASCADE ON UPDATE NO ACTION
);

CREATE TABLE StaffPhone(
	Phone varchar(13) NOT NULL,
	StaffID int NOT NULL,
	CONSTRAINT PK_StaffPhone PRIMARY KEY (Phone, StaffID),
	CONSTRAINT FK_StaffPhone_Staff_StaffID FOREIGN KEY (StaffID) REFERENCES Staff(StaffID) ON DELETE CASCADE ON UPDATE NO ACTION,
	CONSTRAINT CK_StaffPhone_ValidPhone CHECK (Phone LIKE '+90[0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9]')
);

CREATE TABLE StaffLeave(
	StartDate date NOT NULL,
	StaffID int NOT NULL,
	EndDate date NOT NULL,
	Reason varchar(10) NULL,
	CONSTRAINT CK_StaffLeave_ValidReason CHECK (Reason IN ('annual', 'sick', 'congress', 'other')),
	CONSTRAINT CK_StaffLeave_EndAfterStart CHECK(EndDate >= StartDate),
	CONSTRAINT PK_StaffLeave PRIMARY KEY (StartDate, StaffID),
	CONSTRAINT FK_StaffLeave_Staff_StaffID FOREIGN KEY (StaffID) REFERENCES Staff(StaffID) ON DELETE CASCADE ON UPDATE NO ACTION
);

CREATE TABLE SupplierPhone(
	Phone varchar(13) NOT NULL,
	SupplierID int NOT NULL,
	CONSTRAINT PK_SupplierPhone PRIMARY KEY (Phone, SupplierID),
	CONSTRAINT FK_SupplierPhone_Supplier_SupplierID FOREIGN KEY (SupplierID) REFERENCES Supplier(SupplierID) ON DELETE CASCADE ON UPDATE NO ACTION,
	CONSTRAINT CK_SupplierPhone_ValidPhone CHECK (Phone LIKE '+90[0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9]')
);

CREATE TABLE DeviceMaintenance(
	MaintenanceType varchar(20) NOT NULL,
	ScheduledDate date NOT NULL,
	DeviceID int NOT NULL,
	CompletedDate date NULL,
	Description nvarchar(400) NULL,
	CONSTRAINT CK_DeviceMaintenance_ValidType CHECK (MaintenanceType IN ('preventive', 'calibration', 'fault_repair')),
	CONSTRAINT PK_DeviceMaintenance PRIMARY KEY (MaintenanceType, ScheduledDate, DeviceID),
	CONSTRAINT FK_DeviceMaintenance_Device_DeviceID FOREIGN KEY (DeviceID) REFERENCES Device(DeviceID) ON DELETE CASCADE ON UPDATE NO ACTION
);

CREATE TABLE ExaminationDiagnosis(
	DiagnosisCode varchar(5) NOT NULL,
	ExaminationID int NOT NULL,
	IsPrimary bit NOT NULL,
	CONSTRAINT PK_ExaminationDiagnosis PRIMARY KEY (DiagnosisCode, ExaminationID),
	CONSTRAINT FK_ExaminationDiagnosis_Examination_ExaminationID FOREIGN KEY (ExaminationID) REFERENCES Examination(ExaminationID) ON DELETE NO ACTION ON UPDATE NO ACTION
);

CREATE TABLE ExaminationPrescription(
	Medication nvarchar(50) NOT NULL,
	ExaminationID int NOT NULL,
	Dose nvarchar(20) NOT NULL,
	Frequency nvarchar(50) NOT NULL,
	DurationDays int NOT NULL,
	CONSTRAINT CK_ExaminationPrescription_PosDurationDays CHECK (DurationDays > 0),
	CONSTRAINT PK_ExaminationPrescription PRIMARY KEY (Medication, ExaminationID),
	CONSTRAINT FK_ExaminationPrescription_Examination_ExaminationID FOREIGN KEY (ExaminationID) REFERENCES Examination(ExaminationID) ON DELETE NO ACTION ON UPDATE NO ACTION
);

CREATE TABLE InvoicePayment(
	PaidAt datetime2 NOT NULL,
	InvoiceID int NOT NULL,
	Amount decimal(10,2) NOT NULL,
	Method varchar(10) NOT NULL,
	CONSTRAINT CK_InvoicePayment_PosAmount CHECK (Amount > 0),
	CONSTRAINT CK_InvoicePayment_ValidMethod CHECK (Method IN ('cash', 'card', 'transfer')),
	CONSTRAINT PK_InvoicePayment PRIMARY KEY (PaidAt, InvoiceID),
	CONSTRAINT FK_InvoicePayment_Invoice_InvoiceID FOREIGN KEY (InvoiceID) REFERENCES Invoice(InvoiceID) ON DELETE NO ACTION ON UPDATE NO ACTION
);


CREATE TABLE InsurancePolicy(
	PatientID int NOT NULL,
	CompanyID int NOT NULL,
	PolicyNo varchar(15) NOT NULL,
	ValidFrom date NOT NULL,
	ValidTo date NOT NULL,
	CONSTRAINT PK_InsurancePolicy PRIMARY KEY (PatientID, CompanyID),
	CONSTRAINT UQ_InsurancePolicy_PolicyNo UNIQUE (PolicyNo),
	CONSTRAINT CK_InsurancePolicy_ValidDates CHECK (ValidTo >= ValidFrom),
	CONSTRAINT FK_InsurancePolicy_InsuranceCompany_CompanyID FOREIGN KEY (CompanyID) REFERENCES InsuranceCompany(CompanyID) ON DELETE NO ACTION ON UPDATE NO ACTION,
	CONSTRAINT FK_InsurancePolicy_Patient_PatientID FOREIGN KEY (PatientID) REFERENCES Patient(PatientID) ON DELETE NO ACTION ON UPDATE NO ACTION
);

CREATE TABLE Coverage(
	CompanyID int NOT NULL,
	ServiceID int NOT NULL,
	CoveragePercent int NOT NULL,
	CONSTRAINT CK_Coverage_ValidPercent CHECK (CoveragePercent >= 0 AND CoveragePercent <= 100),
	CONSTRAINT PK_Coverage PRIMARY KEY (CompanyID, ServiceID),
	CONSTRAINT FK_Coverage_InsuranceCompany_CompanyID FOREIGN KEY (CompanyID) REFERENCES InsuranceCompany(CompanyID) ON DELETE NO ACTION ON UPDATE NO ACTION,
	CONSTRAINT FK_Coverage_Service_ServiceID FOREIGN KEY (ServiceID) REFERENCES [Service](ServiceID) ON DELETE NO ACTION ON UPDATE NO ACTION
);

CREATE TABLE LabRequest(
	ExaminationID int NOT NULL,
	ServiceID int NOT NULL,
	ResultValue decimal(21, 7) NULL, -- empty until the result is entered
	ResultAt datetime2 NULL,
	CONSTRAINT CK_LabRequest_ResultBothOrNone CHECK ((ResultValue IS NULL AND ResultAt IS NULL) OR (ResultValue IS NOT NULL AND ResultAt IS NOT NULL)),
	CONSTRAINT PK_LabRequest PRIMARY KEY (ExaminationID, ServiceID),
	CONSTRAINT FK_LabRequest_Examination_ExaminationID FOREIGN KEY (ExaminationID) REFERENCES Examination(ExaminationID) ON DELETE NO ACTION ON UPDATE NO ACTION,
	CONSTRAINT FK_LabRequest_LabTest_ServiceID FOREIGN KEY (ServiceID) REFERENCES LabTest(ServiceID) ON DELETE NO ACTION ON UPDATE NO ACTION
);

CREATE TABLE InvoiceLine(
	InvoiceID int NOT NULL,
	ServiceID int NOT NULL,
	Quantity int NOT NULL,
	UnitPrice decimal(10,2) NOT NULL, -- price at invoice time
	InsurerShare decimal(10,2) NOT NULL,
	PatientShare AS CAST(Quantity * UnitPrice - InsurerShare AS decimal(10,2)) PERSISTED NOT NULL,
	CONSTRAINT CK_InvoiceLine_PosQuantity CHECK (Quantity > 0),
	CONSTRAINT CK_InvoiceLine_PosPrice CHECK (UnitPrice >= 0),
	CONSTRAINT CK_InvoiceLine_PosShares CHECK (InsurerShare >= 0 AND PatientShare >= 0),
--	CONSTRAINT CK_InvoiceLine_SharesEqualTotal CHECK (InsurerShare + PatientShare = Quantity * UnitPrice),
	CONSTRAINT PK_InvoiceLine PRIMARY KEY (InvoiceID, ServiceID),
	CONSTRAINT FK_InvoiceLine_Invoice_InvoiceID FOREIGN KEY (InvoiceID) REFERENCES Invoice(InvoiceID) ON DELETE NO ACTION ON UPDATE NO ACTION,
	CONSTRAINT FK_InvoiceLine_Service_ServiceID FOREIGN KEY (ServiceID) REFERENCES [Service](ServiceID) ON DELETE NO ACTION ON UPDATE NO ACTION
);

CREATE TABLE ServiceItem(
	ServiceID int NOT NULL,
	ItemID int NOT NULL,
	QuantityPerUse decimal(10,2) NOT NULL,
	CONSTRAINT CK_ServiceItem_PosQuantity CHECK (QuantityPerUse > 0),
	CONSTRAINT PK_ServiceItem PRIMARY KEY (ServiceID, ItemID),
	CONSTRAINT FK_ServiceItem_Service_ServiceID FOREIGN KEY (ServiceID) REFERENCES [Service](ServiceID) ON DELETE NO ACTION ON UPDATE NO ACTION,
	CONSTRAINT FK_ServiceItem_Item_ItemID FOREIGN KEY (ItemID) REFERENCES Item(ItemID) ON DELETE NO ACTION ON UPDATE NO ACTION
);

CREATE TABLE BranchStock(
	BranchID int NOT NULL,
	ItemID int NOT NULL,
	QuantityOnHand decimal(10,2) NOT NULL,
	CriticalLevel decimal(10,2) NOT NULL,
	CONSTRAINT CK_BranchStock_PosQuantity CHECK (QuantityOnHand >= 0),
	CONSTRAINT CK_BranchStock_PosCriticalLevel CHECK (CriticalLevel >= 0),
	CONSTRAINT PK_BranchStock PRIMARY KEY (BranchID, ItemID),
	CONSTRAINT FK_BranchStock_Branch_BranchID FOREIGN KEY (BranchID) REFERENCES Branch(BranchID) ON DELETE NO ACTION ON UPDATE NO ACTION,
	CONSTRAINT FK_BranchStock_Item_ItemID FOREIGN KEY (ItemID) REFERENCES Item(ItemID) ON DELETE NO ACTION ON UPDATE NO ACTION
);

CREATE TABLE SupplierItem(
	SupplierID int NOT NULL,
	ItemID int NOT NULL,
	UnitPrice decimal(10,2) NOT NULL,
	LeadTimeDays int NOT NULL,
	CONSTRAINT CK_SupplierItem_PosPrice CHECK (UnitPrice >= 0),
	CONSTRAINT CK_SupplierItem_PosLeadTime CHECK (LeadTimeDays >= 0),
	CONSTRAINT PK_SupplierItem PRIMARY KEY (SupplierID, ItemID),
	CONSTRAINT FK_SupplierItem_Supplier_SupplierID FOREIGN KEY (SupplierID) REFERENCES Supplier(SupplierID) ON DELETE NO ACTION ON UPDATE NO ACTION,
	CONSTRAINT FK_SupplierItem_Item_ItemID FOREIGN KEY (ItemID) REFERENCES Item(ItemID) ON DELETE NO ACTION ON UPDATE NO ACTION
);

CREATE TABLE PurchaseOrderLine(
	PurchaseOrderID int NOT NULL,
	ItemID int NOT NULL,
	OrderedQty decimal(10,2) NOT NULL,
	UnitPrice decimal(10,2) NOT NULL,
	ReceivedQty decimal(10,2) NULL,
	ReceivedAt datetime2 NULL, -- last delivery
	CONSTRAINT CK_PurchaseOrderLine_PosOrderedQty CHECK (OrderedQty > 0),
	CONSTRAINT CK_PurchaseOrderLine_PosPrice CHECK (UnitPrice >= 0),
	CONSTRAINT CK_PurchaseOrderLine_ValidReceivedQty CHECK (ReceivedQty IS NULL OR (ReceivedQty >= 0 AND ReceivedQty <= OrderedQty)),
	CONSTRAINT PK_PurchaseOrderLine PRIMARY KEY (PurchaseOrderID, ItemID),
	CONSTRAINT FK_PurchaseOrderLine_PurchaseOrder_PurchaseOrderID FOREIGN KEY (PurchaseOrderID) REFERENCES PurchaseOrder(PurchaseOrderID) ON DELETE CASCADE ON UPDATE NO ACTION,
	CONSTRAINT FK_PurchaseOrderLine_Item_ItemID FOREIGN KEY (ItemID) REFERENCES Item(ItemID) ON DELETE NO ACTION ON UPDATE NO ACTION
);

CREATE TABLE StockTransfer(
	TransferID int IDENTITY(1,1) NOT NULL,
	TransferDate date NOT NULL,
	Status varchar(20) NOT NULL,
	FromBranchID int NOT NULL,
	ToBranchID int NOT NULL,
	InitiatedByStaffID int NOT NULL,
	CONSTRAINT CK_StockTransfer_ValidStatus CHECK (Status IN ('requested', 'shipped', 'received', 'cancelled')),
	CONSTRAINT CK_StockTransfer_DifferentBranches CHECK (FromBranchID != ToBranchID),
	CONSTRAINT PK_StockTransfer PRIMARY KEY (TransferID),
	CONSTRAINT FK_StockTransfer_Branch_FromBranchID FOREIGN KEY (FromBranchID) REFERENCES Branch(BranchID) ON DELETE NO ACTION ON UPDATE NO ACTION,
	CONSTRAINT FK_StockTransfer_Branch_ToBranchID FOREIGN KEY (ToBranchID) REFERENCES Branch(BranchID) ON DELETE NO ACTION ON UPDATE NO ACTION,
	CONSTRAINT FK_StockTransfer_Staff_InitiatedByStaffID FOREIGN KEY (InitiatedByStaffID) REFERENCES Staff(StaffID) ON DELETE NO ACTION ON UPDATE NO ACTION
);

CREATE TABLE StockTransferItem(
	TransferID int NOT NULL,
	ItemID int NOT NULL,
	Quantity decimal(10,2) NOT NULL,
	CONSTRAINT CK_StockTransferItem_PosQuantity CHECK (Quantity > 0),
	CONSTRAINT PK_StockTransferItem PRIMARY KEY (TransferID, ItemID),
	CONSTRAINT FK_StockTransferItem_StockTransfer_TransferID FOREIGN KEY (TransferID) REFERENCES StockTransfer(TransferID) ON DELETE CASCADE ON UPDATE NO ACTION,
	CONSTRAINT FK_StockTransferItem_Item_ItemID FOREIGN KEY (ItemID) REFERENCES Item(ItemID) ON DELETE NO ACTION ON UPDATE NO ACTION
);

-- login accounts for the Step #4 web application (passwords are stored only as salted hashes)
CREATE TABLE UserAccount(
	UserID int IDENTITY(1,1) NOT NULL,
	Username varchar(50) NOT NULL,
	PasswordHash varbinary(64) NOT NULL, -- HASHBYTES('SHA2_512', salt + password)
	PasswordSalt varbinary(16) NOT NULL,
	Role varchar(30) NOT NULL,
	StaffID int NULL,
	PatientID int NULL,
	IsActive bit NOT NULL CONSTRAINT DF_UserAccount_IsActive DEFAULT 1,
	CreatedAt datetime2 NOT NULL CONSTRAINT DF_UserAccount_CreatedAt DEFAULT SYSDATETIME(),
	LastLoginAt datetime2 NULL,
	CONSTRAINT PK_UserAccount PRIMARY KEY (UserID),
	CONSTRAINT UQ_UserAccount_Username UNIQUE (Username),
	CONSTRAINT CK_UserAccount_ValidRole CHECK (Role IN ('patient', 'receptionist', 'doctor', 'lab_technician', 'clinic_manager', 'purchasing_officer', 'biomedical_technician')),
	-- a patient account belongs to a patient, every other account to a staff member
	CONSTRAINT CK_UserAccount_Owner CHECK ((Role = 'patient' AND PatientID IS NOT NULL AND StaffID IS NULL) OR (Role <> 'patient' AND StaffID IS NOT NULL AND PatientID IS NULL)),
	CONSTRAINT CK_UserAccount_LoginAfterCreate CHECK (LastLoginAt IS NULL OR LastLoginAt >= CreatedAt),
	CONSTRAINT FK_UserAccount_Staff_StaffID FOREIGN KEY (StaffID) REFERENCES Staff(StaffID) ON DELETE NO ACTION ON UPDATE NO ACTION,
	CONSTRAINT FK_UserAccount_Patient_PatientID FOREIGN KEY (PatientID) REFERENCES Patient(PatientID) ON DELETE CASCADE ON UPDATE NO ACTION
);
-- one account per person (UNIQUE would allow only one NULL, so filtered indexes are used)
CREATE UNIQUE INDEX UQ_UserAccount_StaffID ON UserAccount(StaffID) WHERE StaffID IS NOT NULL;
CREATE UNIQUE INDEX UQ_UserAccount_PatientID ON UserAccount(PatientID) WHERE PatientID IS NOT NULL;

-- filled only by the audit trigger (T1), no FK because log rows must stay after the original row is deleted
CREATE TABLE AuditLog(
	AuditID int IDENTITY(1,1) NOT NULL,
	TableName varchar(50) NOT NULL,
	RecordID varchar(50) NOT NULL, -- PK of the changed row
	Operation varchar(10) NOT NULL,
	OldValue nvarchar(4000) NOT NULL,
	NewValue nvarchar(4000) NULL, -- NULL if the row is deleted
	ChangedAt datetime2 NOT NULL CONSTRAINT DF_AuditLog_ChangedAt DEFAULT SYSDATETIME(),
	ChangedBy nvarchar(128) NOT NULL CONSTRAINT DF_AuditLog_ChangedBy
	DEFAULT ISNULL(CAST(SESSION_CONTEXT(N'AppUser') AS nvarchar(128)), SUSER_SNAME()), -- user of the web application, else the SQL login
	CONSTRAINT CK_AuditLog_ValidOperation CHECK (Operation IN ('UPDATE', 'DELETE')),
	CONSTRAINT CK_AuditLog_NewValueNullIfDelete CHECK ((Operation = 'DELETE' AND NewValue IS NULL) OR (Operation = 'UPDATE' AND NewValue IS NOT NULL)),
	CONSTRAINT PK_AuditLog PRIMARY KEY (AuditID)
);
