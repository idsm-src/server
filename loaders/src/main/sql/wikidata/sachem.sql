-- the Sachem index of the structures, which follows the changes of the table by itself
create index compound_structures__smiles__sachem on wikidata.compound_structures using sachem (smiles) include (compound)
    with (threads = 16, segments = 16, buffer_size = 1024);

-- a search is answered from the index alone while the visibility map vouches for the whole table, so a vacuum must
-- not leave the pages with removed rows out of the map by skipping the indexes, and the map is filled at once
alter table wikidata.compound_structures set (vacuum_index_cleanup = on);
vacuum (analyze) wikidata.compound_structures;

-- the searches of the compounds by the operators of the indexes take the dataset in, once the schema idsm has them: a
-- database moving to the indexes of the access method gets them only when all its indexes are built
do $$
begin
    if to_regprocedure('idsm.define_sachem_scan_functions()') is not null then
        perform idsm.define_sachem_scan_functions();
    end if;
end
$$;
