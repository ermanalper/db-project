/* 99_summary.sql - CSE3055 PS3 - USE AS GIVEN (do not modify).
   Prints object counts and row counts used by the graders. */
SET NOCOUNT ON;
PRINT '=== SUMMARY: object counts ===';
SELECT
  (SELECT COUNT(*) FROM sys.tables WHERE is_ms_shipped = 0)                                   AS Tables,
  (SELECT COUNT(*) FROM sys.views  WHERE is_ms_shipped = 0)                                   AS Views,
  (SELECT COUNT(*) FROM sys.triggers WHERE parent_class = 1 AND is_ms_shipped = 0)            AS Triggers,
  (SELECT COUNT(*) FROM sys.triggers t JOIN sys.objects o ON o.object_id = t.object_id
     WHERE t.parent_class = 1 AND OBJECTPROPERTY(t.object_id,'ExecIsInsteadOfTrigger') = 1)   AS InsteadOfTriggers,
  (SELECT COUNT(*) FROM sys.procedures WHERE is_ms_shipped = 0)                               AS Procedures,
  (SELECT COUNT(*) FROM sys.objects WHERE type = 'FN')                                        AS ScalarFunctions,
  (SELECT COUNT(*) FROM sys.objects WHERE type IN ('IF','TF'))                                AS TableFunctions;
SELECT
  (SELECT COUNT(*) FROM sys.key_constraints WHERE type = 'PK')                                AS PrimaryKeys,
  (SELECT COUNT(*) FROM sys.key_constraints kc
     WHERE kc.type = 'PK' AND (SELECT COUNT(*) FROM sys.index_columns ic
       WHERE ic.object_id = kc.parent_object_id AND ic.index_id = kc.unique_index_id AND ic.key_ordinal > 0) > 1) AS CompositePKs,
  (SELECT COUNT(*) FROM sys.key_constraints WHERE type = 'UQ')                                AS UniqueConstraints,
  (SELECT COUNT(*) FROM sys.foreign_keys)                                                     AS ForeignKeys,
  (SELECT COUNT(*) FROM sys.check_constraints)                                                AS CheckConstraints,
  (SELECT COUNT(*) FROM sys.default_constraints)                                              AS DefaultConstraints,
  (SELECT COUNT(*) FROM sys.identity_columns ic JOIN sys.tables t ON t.object_id = ic.object_id) AS IdentityColumns,
  (SELECT COUNT(*) FROM sys.computed_columns)                                                 AS ComputedColumns,
  (SELECT COUNT(*) FROM sys.computed_columns WHERE is_persisted = 1)                          AS PersistedComputed;
SELECT
  (SELECT COUNT(*) FROM sys.indexes i JOIN sys.objects o ON o.object_id = i.object_id
     WHERE i.type = 2 AND i.is_primary_key = 0 AND i.is_unique_constraint = 0 AND o.is_ms_shipped = 0) AS NonClusteredIndexes,
  (SELECT COUNT(*) FROM sys.indexes i JOIN sys.objects o ON o.object_id = i.object_id
     WHERE i.type = 2 AND i.has_filter = 1 AND o.is_ms_shipped = 0)                           AS FilteredIndexes,
  (SELECT COUNT(DISTINCT CAST(ic.object_id AS bigint) * 1000 + ic.index_id)
     FROM sys.index_columns ic JOIN sys.objects o ON o.object_id = ic.object_id
     WHERE ic.is_included_column = 1 AND o.is_ms_shipped = 0)                                 AS CoveringIndexes,
  (SELECT COUNT(*) FROM sys.indexes i JOIN sys.views v ON v.object_id = i.object_id)          AS IndexedViewIndexes,
  (SELECT COUNT(*) FROM sys.database_principals WHERE type = 'R' AND is_fixed_role = 0 AND name <> 'public') AS Roles,
  ( (SELECT COUNT(*) FROM sys.key_constraints WHERE is_system_named = 1)
  + (SELECT COUNT(*) FROM sys.foreign_keys WHERE is_system_named = 1)
  + (SELECT COUNT(*) FROM sys.check_constraints WHERE is_system_named = 1)
  + (SELECT COUNT(*) FROM sys.default_constraints WHERE is_system_named = 1) )                AS UnnamedConstraints;
PRINT '=== SUMMARY: rows per table ===';
SELECT s.name + '.' + t.name AS TableName, SUM(p.rows) AS [Rows]
FROM sys.tables t
JOIN sys.schemas s ON s.schema_id = t.schema_id
JOIN sys.partitions p ON p.object_id = t.object_id AND p.index_id IN (0,1)
WHERE t.is_ms_shipped = 0
GROUP BY s.name, t.name
ORDER BY TableName;
SELECT SUM(p.rows) AS TotalRows
FROM sys.tables t JOIN sys.partitions p ON p.object_id = t.object_id AND p.index_id IN (0,1)
WHERE t.is_ms_shipped = 0;
PRINT '=== SUMMARY: end ===';
GO
