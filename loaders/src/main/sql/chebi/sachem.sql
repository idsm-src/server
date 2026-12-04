-- the Sachem index of the structures, which follows the changes of the table by itself
create index class_molfiles__molfile__sachem on chebi.class_molfiles using sachem (molfile) include (class)
    with (threads = 8, segments = 8, buffer_size = 256);

-- a search is answered from the index alone while the visibility map vouches for the whole table, so a vacuum must
-- not leave the pages with removed rows out of the map by skipping the indexes, and the map is filled at once
alter table chebi.class_molfiles set (vacuum_index_cleanup = on);
vacuum (analyze) chebi.class_molfiles;

-- the searches of the compounds by the operators of the indexes take the dataset in, once the schema idsm has them: a
-- database moving to the indexes of the access method gets them only when all its indexes are built
do $$
begin
    if to_regprocedure('idsm.define_sachem_scan_functions()') is not null then
        perform idsm.define_sachem_scan_functions();
    end if;
end
$$;
