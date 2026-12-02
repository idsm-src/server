-- the Sachem index of the structures, which follows the changes of the table by itself
create index compound_molfiles__molfile__sachem on pubchem.compound_molfiles using sachem (molfile) include (compound)
    with (threads = 64, segments = 64, buffer_size = 8192);

-- a search is answered from the index alone while the visibility map vouches for the whole table, so a vacuum must
-- not leave the pages with removed rows out of the map by skipping the indexes, and the map is filled at once
alter table pubchem.compound_molfiles set (vacuum_index_cleanup = on);
vacuum (analyze) pubchem.compound_molfiles;
