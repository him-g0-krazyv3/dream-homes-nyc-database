-- Lucidchart ERD import query (PostgreSQL), adjusted for this project:
-- a UNIQUE constraint that spans several columns (e.g. UNIQUE (street_address,
-- unit_number, zip_code)) is NOT flagged on each column, because Lucidchart
-- would show each column as unique on its own. Single-column UNIQUEs are kept.
WITH cols AS (
  SELECT 'postgresql' AS dbms, t.table_catalog, t.table_schema, t.table_name,
         c.column_name, c.ordinal_position, c.data_type, c.character_maximum_length,
         CASE WHEN n.constraint_type = 'UNIQUE'
               AND (SELECT COUNT(*) FROM information_schema.key_column_usage u
                    WHERE u.constraint_schema = k.constraint_schema
                      AND u.constraint_name   = k.constraint_name) > 1
              THEN NULL ELSE n.constraint_type END AS constraint_type,
         k2.table_schema AS ref_schema, k2.table_name AS ref_table, k2.column_name AS ref_column
  FROM information_schema.tables t
  NATURAL LEFT JOIN information_schema.columns c
  LEFT JOIN (information_schema.key_column_usage k
             NATURAL JOIN information_schema.table_constraints n
             NATURAL LEFT JOIN information_schema.referential_constraints r)
    ON c.table_catalog = k.table_catalog AND c.table_schema = k.table_schema
   AND c.table_name = k.table_name AND c.column_name = k.column_name
  LEFT JOIN information_schema.key_column_usage k2
    ON k.position_in_unique_constraint = k2.ordinal_position
   AND r.unique_constraint_catalog = k2.constraint_catalog
   AND r.unique_constraint_schema = k2.constraint_schema
   AND r.unique_constraint_name = k2.constraint_name
  WHERE t.table_type = 'BASE TABLE'
    AND t.table_schema NOT IN ('information_schema', 'pg_catalog')
)
SELECT DISTINCT * FROM cols c
WHERE c.constraint_type IS NOT NULL
   OR NOT EXISTS (SELECT 1 FROM cols c2
                  WHERE c2.table_name = c.table_name AND c2.column_name = c.column_name
                    AND c2.constraint_type IS NOT NULL)
ORDER BY table_name, ordinal_position, constraint_type;
