How the ERD is drawn: the boxes are placed on a grid (`layout.json`, which
assigns each table a column and row), and the right-angle connector lines are
routed automatically between the boxes.

To redraw the ERD after a schema change:
1. Run `psql -d <db> -f meta.sql`. This exports the table columns and foreign keys
   to cols.csv and fks.csv. It writes to /tmp/erd/, so change the two file paths
   in meta.sql first if you want them somewhere else.
2. Run `python3 grid_erd.py cols.csv fks.csv erd.svg layout.json`.
   If you added a table, give it a free [column, row] cell in layout.json first.
3. Convert the SVG to PNG or PDF with cairosvg (`pip install cairosvg`), or open it in a browser.

`uniq.csv` lists the columns that have a single-column UNIQUE constraint. These
are shown as AK, the same way Lucidchart marks them. To regenerate it, run:
`psql -d <db> -At -F, -c "select c.conrelid::regclass, a.attname from pg_constraint c join pg_attribute a on a.attrelid=c.conrelid and a.attnum=c.conkey[1] where c.contype='u' and array_length(c.conkey,1)=1 and c.connamespace='public'::regnamespace" > uniq.csv`
