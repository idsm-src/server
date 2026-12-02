-- the Sachem index of the structures, which follows the changes of the table by itself
create index compounds__molfile__sachem on drugbank.compounds using sachem (molfile) include (id)
    with (threads = 4, segments = 4);

-- a search is answered from the index alone while the visibility map vouches for the whole table, so a vacuum must
-- not leave the pages with removed rows out of the map by skipping the indexes, and the map is filled at once
alter table drugbank.compounds set (vacuum_index_cleanup = on);
vacuum (analyze) drugbank.compounds;
