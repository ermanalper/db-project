/* =====================================================================
   CSE3055 Term Project - Step #3 - ENTRY POINT (use as given)
   Only change the two :setvar lines below (database name, folder).

   Run from inside the sql folder:
     sqlcmd -S localhost -E -C -f 65001 -W -s "|" -i 00_run_all.sql -o ../results/run_all_output.txt
   macOS / Docker:  replace -E by  -U sa -P <password>
   SSMS: Query > SQLCMD Mode, and set SqlDir to the full path of this folder,
         e.g.  :setvar SqlDir "C:\Users\me\150120123_PS3\sql"
   ===================================================================== */
:setvar DbName "CSE3055_150123002"
:setvar SqlDir "."

SET NOCOUNT OFF;
PRINT '##### CSE3055 PS3 run started: ' + CONVERT(varchar(19), SYSDATETIME(), 120)
    + ' | server ' + @@SERVERNAME + ' | ' + CAST(SERVERPROPERTY('ProductVersion') AS varchar(30));
GO
PRINT '##### 01_create_database';
:r $(SqlDir)/01_create_database.sql
PRINT '##### 02_tables';
:r $(SqlDir)/02_tables.sql
PRINT '##### 03_data';
:r $(SqlDir)/03_data.sql
-- If you split the data file, list every part here in load order, e.g.
-- :r $(SqlDir)/03b_data_orders.sql
PRINT '##### 04_functions';
:r $(SqlDir)/04_functions.sql
PRINT '##### 05_views';
:r $(SqlDir)/05_views.sql
PRINT '##### 06_procedures';
:r $(SqlDir)/06_procedures.sql
PRINT '##### 07_triggers';
:r $(SqlDir)/07_triggers.sql
PRINT '##### 08_indexes';
:r $(SqlDir)/08_indexes.sql
PRINT '##### 09_security';
:r $(SqlDir)/09_security.sql
PRINT '##### 10_tests';
:r $(SqlDir)/10_tests.sql
PRINT '##### 99_summary';
:r $(SqlDir)/99_summary.sql
PRINT '##### CSE3055 PS3 run finished: ' + CONVERT(varchar(19), SYSDATETIME(), 120);
GO
