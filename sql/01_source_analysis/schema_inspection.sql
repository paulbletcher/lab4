-- DE04: Source Schema Inspection
-- Purpose: Understand the structure of the clinical database.
-- All queries in this file are read-only.
 -- Check 1: Identify all tables in the clinical schema.

SELECT table_schema,
       table_name,
       table_type
FROM information_schema.tables
WHERE table_schema = 'clinical'
    AND table_type = 'BASE TABLE'
ORDER BY table_name;

-- Check 2: Inspect columns and their data types.

SELECT table_name,
       ordinal_position,
       column_name,
       data_type,
       is_nullable,
       column_default
FROM information_schema.columns
WHERE table_schema = 'clinical'
ORDER BY table_name,
         ordinal_position;

-- Check 3: Identify primary keys in the clinical schema.

SELECT tc.table_name,
       tc.constraint_name,
       kcu.column_name,
       kcu.ordinal_position
FROM information_schema.table_constraints AS tc
JOIN information_schema.key_column_usage AS kcu ON tc.constraint_catalog = kcu.constraint_catalog
AND tc.constraint_schema = kcu.constraint_schema
AND tc.constraint_name = kcu.constraint_name
AND tc.table_name = kcu.table_name
WHERE tc.constraint_schema = 'clinical'
    AND tc.constraint_type = 'PRIMARY KEY'
ORDER BY tc.table_name,
         kcu.ordinal_position;

-- Check 4: Identify foreign key constraints
-- in the clinical schema.

SELECT tc.table_name,
       kcu.column_name,
       ccu.table_name AS referenced_table,
       ccu.column_name AS referenced_column,
       tc.constraint_name
FROM information_schema.table_constraints AS tc
JOIN information_schema.key_column_usage AS kcu ON tc.constraint_catalog = kcu.constraint_catalog
AND tc.constraint_schema = kcu.constraint_schema
AND tc.constraint_name = kcu.constraint_name
AND tc.table_name = kcu.table_name
JOIN information_schema.constraint_column_usage AS ccu ON tc.constraint_catalog = ccu.constraint_catalog
AND tc.constraint_schema = ccu.constraint_schema
AND tc.constraint_name = ccu.constraint_name
WHERE tc.constraint_schema = 'clinical'
    AND tc.constraint_type = 'FOREIGN KEY'
ORDER BY tc.table_name,
         kcu.column_name;

-- Check 5: Identify UNIQUE and CHECK constraints.

SELECT tc.table_name,
       tc.constraint_name,
       tc.constraint_type,
       cc.check_clause AS check_definition,
       STRING_AGG(kcu.column_name, ', '
                  ORDER BY kcu.ordinal_position) AS constrained_columns
FROM information_schema.table_constraints AS tc
LEFT JOIN information_schema.key_column_usage AS kcu ON tc.constraint_catalog = kcu.constraint_catalog
AND tc.constraint_schema = kcu.constraint_schema
AND tc.constraint_name = kcu.constraint_name
AND tc.table_name = kcu.table_name
LEFT JOIN information_schema.check_constraints AS cc ON tc.constraint_catalog = cc.constraint_catalog
AND tc.constraint_schema = cc.constraint_schema
AND tc.constraint_name = cc.constraint_name
WHERE tc.constraint_schema = 'clinical'
    AND tc.constraint_type IN ('UNIQUE',
                               'CHECK')
GROUP BY tc.table_name,
         tc.constraint_name,
         tc.constraint_type,
         cc.check_clause
ORDER BY tc.table_name,
         tc.constraint_type;

-- Check 6: Inspect existing indexes in the clinical schema.

SELECT schemaname,
       tablename,
       indexname,
       indexdef
FROM pg_indexes
WHERE schemaname = 'clinical'
ORDER BY tablename,
         indexname;