-- the Sachem index of the structures, which follows the changes of the table by itself
create index compound_molfiles__molfile__sachem on pubchem.compound_molfiles using sachem (molfile) include (compound)
    with (threads = 64, segments = 64, buffer_size = 8192);

-- a search is answered from the index alone while the visibility map vouches for the whole table, so a vacuum must
-- not leave the pages with removed rows out of the map by skipping the indexes, and the map is filled at once
alter table pubchem.compound_molfiles set (vacuum_index_cleanup = on);
vacuum (analyze) pubchem.compound_molfiles;

-- the searches of the compounds by the operators of the indexes take the dataset in, once the schema idsm has them: a
-- database moving to the indexes of the access method gets them only when all its indexes are built
do $$
begin
    if to_regprocedure('idsm.define_sachem_scan_functions()') is not null then
        perform idsm.define_sachem_scan_functions();
    end if;
end
$$;
