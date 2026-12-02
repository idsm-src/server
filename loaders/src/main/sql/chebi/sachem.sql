-- the Sachem index of the structures, which follows the changes of the table by itself
create index class_molfiles__molfile__sachem on chebi.class_molfiles using sachem (molfile) include (class)
    with (threads = 8, segments = 8, buffer_size = 256);

-- a search is answered from the index alone while the visibility map vouches for the whole table, so a vacuum must
-- not leave the pages with removed rows out of the map by skipping the indexes, and the map is filled at once
alter table chebi.class_molfiles set (vacuum_index_cleanup = on);
vacuum (analyze) chebi.class_molfiles;
