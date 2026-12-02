-- the Sachem index of the structures, which follows the changes of the table by itself
create index compound_structures__smiles__sachem on wikidata.compound_structures using sachem (smiles) include (compound)
    with (threads = 16, segments = 16, buffer_size = 1024);

-- a search is answered from the index alone while the visibility map vouches for the whole table, so a vacuum must
-- not leave the pages with removed rows out of the map by skipping the indexes, and the map is filled at once
alter table wikidata.compound_structures set (vacuum_index_cleanup = on);
vacuum (analyze) wikidata.compound_structures;
