/* 01_create_database.sql - template (normally no change needed).
   Drops and recreates the database so that every run starts from scratch. */
USE master;
GO
IF DB_ID(N'$(DbName)') IS NOT NULL
BEGIN
    ALTER DATABASE [$(DbName)] SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
    DROP DATABASE [$(DbName)];
END
GO
CREATE DATABASE [$(DbName)];
GO
-- Needed only if one of your procedures uses SET TRANSACTION ISOLATION LEVEL SNAPSHOT:
-- ALTER DATABASE [$(DbName)] SET ALLOW_SNAPSHOT_ISOLATION ON;
-- GO
USE [$(DbName)];
GO
