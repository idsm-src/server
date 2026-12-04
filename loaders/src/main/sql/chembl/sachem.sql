-- the Sachem index of the structures, which follows the changes of the table by itself
create index molecule_molfiles__molfile__sachem on chembl.molecule_molfiles using sachem (molfile) include (molecule)
    with (threads = 16, segments = 16, buffer_size = 1024);

-- a search is answered from the index alone while the visibility map vouches for the whole table, so a vacuum must
-- not leave the pages with removed rows out of the map by skipping the indexes, and the map is filled at once
alter table chembl.molecule_molfiles set (vacuum_index_cleanup = on);
vacuum (analyze) chembl.molecule_molfiles;

-- the searches of the compounds by the operators of the indexes take the dataset in, once the schema idsm has them: a
-- database moving to the indexes of the access method gets them only when all its indexes are built
do $$
begin
    if to_regprocedure('idsm.define_sachem_scan_functions()') is not null then
        perform idsm.define_sachem_scan_functions();
    end if;
end
$$;
