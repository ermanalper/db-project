/* 07_triggers.sql
   T1-T4. Set-based: always JOIN inserted/deleted, never SELECT @x = col FROM inserted.
   The current database is already $(DbName) (set by 01_create_database.sql). Do not add USE statements. */

-- T4
GO

CREATE OR ALTER TRIGGER tr_IncrementStockOnDelivery
ON PurchaseOrderLine
AFTER UPDATE
AS
BEGIN
	UPDATE bs
	SET bs.QuantityOnHand = bs.QuantityOnHand + ISNULL(i.ReceivedQty, 0) - ISNULL(d.ReceivedQty, 0)
	FROM BranchStock bs
	JOIN Inserted i ON i.ItemID = bs.ItemID
	JOIN Deleted d ON d.PurchaseOrderID = i.PurchaseOrderID AND d.ItemID = i.ItemID
	JOIN PurchaseOrder po ON po.PurchaseOrderID = i.PurchaseOrderID
	WHERE bs.BranchID = po.DeliveryBranchID
END

GO

-- T5
CREATE OR ALTER TRIGGER tr_SoftDeleteStaff
ON Staff
INSTEAD OF DELETE
AS
BEGIN
	UPDATE s 
	SET s.IsActive = 0
	FROM Staff s
	JOIN deleted d on d.StaffID = s.StaffID
END

GO
