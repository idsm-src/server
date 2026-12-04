-- The Sachem index of the structures of a dataset: an index of the access method of Sachem on the table of the
-- structures, named by the rule of the indexes of the database. The functions below take the names of the datasets
-- and search these indexes; another name is taken for the name of an index itself.
create function idsm.sachem_index(varchar) returns varchar language sql as
$$
  select case $1
    when 'pubchem' then 'pubchem.compound_molfiles__molfile__sachem'
    when 'chembl' then 'chembl.molecule_molfiles__molfile__sachem'
    when 'chebi' then 'chebi.class_molfiles__molfile__sachem'
    when 'wikidata' then 'wikidata.compound_structures__smiles__sachem'
    when 'molmedb' then 'molmedb.substances__canonical_smiles__sachem'
    when 'pdb' then 'pdb.compounds__molfile__sachem'
    when 'mona' then 'mona.compound_structures__structure__sachem'
    when 'isdb' then 'isdb.compounds__smiles__sachem'
    when 'drugbank' then 'drugbank.compounds__molfile__sachem'
    else $1
  end;
$$
immutable parallel safe strict;


create function idsm.substructure_search_stub(varchar, varchar, sachem.search_mode = 'SUBSTRUCTURE', sachem.charge_mode = 'DEFAULT_AS_ANY', sachem.isotope_mode = 'IGNORE', sachem.radical_mode = 'DEFAULT_AS_ANY', sachem.stereo_mode = 'IGNORE', sachem.aromaticity_mode = 'AUTO', sachem.tautomer_mode = 'IGNORE', varchar = 'UNSPECIFIED', numeric = -1, boolean = false, numeric = 0) returns table (compound int, score float8) language sql as
$$
  select compound, score::float8 from sachem.substructure_search(idsm.sachem_index($1), $2, $3, $4, $5, $6, $7, $8, $9, $11::int, $12, $13::int);
$$
immutable parallel safe strict;


create function idsm.similarity_search_stub(varchar, varchar, float8 = 0.85, numeric = 1, sachem.aromaticity_mode = 'AUTO', sachem.tautomer_mode = 'IGNORE', varchar = 'UNSPECIFIED', numeric = -1, boolean = false) returns table (compound int, score float8) language sql as
$$
  select compound, score::float8 from sachem.similarity_search(idsm.sachem_index($1), $2, $3::float4, $4::int, $5, $6, $8::int, $9);
$$
immutable parallel safe strict;


create function idsm.similarity_stub(varchar, varchar, numeric = 1, sachem.aromaticity_mode = 'AUTO') returns float8 language sql as
$$
  select sachem.similarity($1, $2, $3::int, $4);
$$
immutable parallel safe strict;


create function idsm.substructure_search_multi(varchar[], varchar, sachem.search_mode = 'SUBSTRUCTURE', sachem.charge_mode = 'DEFAULT_AS_ANY', sachem.isotope_mode = 'IGNORE', sachem.radical_mode = 'DEFAULT_AS_ANY', sachem.stereo_mode = 'IGNORE', sachem.aromaticity_mode = 'AUTO', sachem.tautomer_mode = 'IGNORE', varchar = 'UNSPECifIED', numeric = -1, boolean = false, numeric = 0) returns setof record language plpgsql as
$$
  declare
    col varchar;
    index varchar;
    query varchar;
  begin
    query = '';

    foreach index in array $1
    loop
        if query != '' then
          query = query || ' union all ';
        end if;

        query = query || 'select score::float8';

        foreach col in array $1
        loop
          if col = index then
              query = query || ', compound as ' || index;
          else
              query = query || ', NULL::integer';
          end if;
        end loop;

        query = query || '  from sachem.substructure_search(' || quote_literal(idsm.sachem_index(index)) || ', $1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11)';
    end loop;

    return query execute query using $2, $3, $4, $5, $6, $7, $8, $9, $11::int, $12, $13::int;
  end
$$
immutable parallel safe strict;


create function idsm.similarity_search_multi(varchar[], varchar, float8 = 0.85, numeric = 1, sachem.aromaticity_mode = 'AUTO', sachem.tautomer_mode = 'IGNORE', varchar = 'UNSPECIFIED', numeric = -1, boolean = false) returns setof record language plpgsql as
$$
  declare
    col varchar;
    index varchar;
    query varchar;
  begin
    query = '';

    foreach index in array $1
    loop
        if query != '' then
          query = query || ' union all ';
        end if;

        query = query || 'select score::float8';

        foreach col in array $1
        loop
          if col = index then
              query = query || ', compound as ' || index;
          else
              query = query || ', NULL::integer';
          end if;
        end loop;

        query = query || '  from sachem.similarity_search(' || quote_literal(idsm.sachem_index(index)) || ', $1, $2, $3, $4, $5, $6, $7)';
    end loop;

    if $8 != -1 then
      query = 'select * from (' || query || ') tab order by score desc limit $6';
    elsif $9 = true then
      query = 'select * from (' || query || ') tab order by score desc';
    end if;

    return query execute query using $2, $3::float4, $4::int, $5, $6, $8::int, $9;
  end
$$
immutable parallel safe strict;


create function idsm.substructure_search_all(varchar, sachem.search_mode = 'SUBSTRUCTURE', sachem.charge_mode = 'DEFAULT_AS_ANY', sachem.isotope_mode = 'IGNORE', sachem.radical_mode = 'DEFAULT_AS_ANY', sachem.stereo_mode = 'IGNORE', sachem.aromaticity_mode = 'AUTO', sachem.tautomer_mode = 'IGNORE', varchar = 'UNSPECIFIED', numeric = -1, boolean = false, numeric = 0) returns table (score float8, pubchem integer, chembl integer, chebi integer, wikidata integer, molmedb integer, pdb integer, mona integer, isdb integer, drugbank integer) as
$$
  select * from idsm.substructure_search_multi('{"pubchem","chembl","chebi","wikidata","molmedb","pdb","mona","isdb","drugbank"}'::varchar[], $1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12)
    as (score float8, pubchem integer, chembl integer, chebi integer, wikidata integer, molmedb integer, pdb integer, mona integer, isdb integer, drugbank integer);
$$
language sql immutable strict;


create function idsm.similarity_search_all(varchar, float8 = 0.85, numeric = 1, sachem.aromaticity_mode = 'AUTO', sachem.tautomer_mode = 'IGNORE', varchar = 'UNSPECIFIED', numeric = -1, boolean = false)returns table (score float8, pubchem integer, chembl integer, chebi integer, wikidata integer, molmedb integer, pdb integer, mona integer, isdb integer, drugbank integer) as
$$
  select * from idsm.similarity_search_multi('{"pubchem","chembl","chebi","wikidata","molmedb","pdb","mona","isdb","drugbank"}'::varchar[], $1, $2, $3, $4, $5, $6, $7, $8)
    as (score float8, pubchem integer, chembl integer, chebi integer, wikidata integer, molmedb integer, pdb integer, mona integer, isdb integer, drugbank integer);
$$
language sql immutable strict;


create function idsm.substructure_search_all(varchar[], varchar, sachem.search_mode = 'SUBSTRUCTURE', sachem.charge_mode = 'DEFAULT_AS_ANY', sachem.isotope_mode = 'IGNORE', sachem.radical_mode = 'DEFAULT_AS_ANY', sachem.stereo_mode = 'IGNORE', sachem.aromaticity_mode = 'AUTO', sachem.tautomer_mode = 'IGNORE', varchar = 'UNSPECIFIED', numeric = -1, boolean = false, numeric = 0) returns table (score float8, pubchem integer, chembl integer, chebi integer, wikidata integer, molmedb integer, pdb integer, mona integer, isdb integer, drugbank integer) language plpgsql as
$$
  declare
    indexes varchar[] = '{"pubchem","chembl","chebi","wikidata","molmedb","pdb","mona","isdb","drugbank"}';
    col varchar;
    index varchar;
    query varchar;
  begin
    query = '';

    foreach index in array $1
    loop
        if query != '' then
          query = query || ' union all ';
        end if;

        query = query || 'select score::float8';

        foreach col in array indexes
        loop
          if col = index then
              query = query || ', compound as ' || index;
          else
              query = query || ', NULL::integer';
          end if;
        end loop;

        query = query || '  from sachem.substructure_search(' || quote_literal(idsm.sachem_index(index)) || ', $1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11)';
    end loop;

    if query = '' then
      return;
    end if;

    return query execute query using $2, $3, $4, $5, $6, $7, $8, $9, $11::int, $12, $13::int;
  end
$$
immutable parallel safe strict;


create function idsm.similarity_search_all(varchar[], varchar, float8 = 0.85, numeric = 1, sachem.aromaticity_mode = 'AUTO', sachem.tautomer_mode = 'IGNORE', varchar = 'UNSPECIFIED', numeric = -1, boolean = false) returns table (score float8, pubchem integer, chembl integer, chebi integer, wikidata integer, molmedb integer, pdb integer, mona integer, isdb integer, drugbank integer) language plpgsql as
$$
  declare
    indexes varchar[] = '{"pubchem","chembl","chebi","wikidata","molmedb","pdb","mona","isdb","drugbank"}';
    col varchar;
    index varchar;
    query varchar;
  begin
    query = '';

    foreach index in array $1
    loop
        if query != '' then
          query = query || ' union all ';
        end if;

        query = query || 'select score::float8';

        foreach col in array indexes
        loop
          if col = index then
              query = query || ', compound as ' || index;
          else
              query = query || ', NULL::integer';
          end if;
        end loop;

        query = query || '  from sachem.similarity_search(' || quote_literal(idsm.sachem_index(index)) || ', $1, $2, $3, $4, $5, $6, $7)';
    end loop;

    if query = '' then
      return;
    end if;

    if $8 != -1 then
      query = 'select * from (' || query || ') tab order by score desc limit $6';
    elsif $9 = true then
      query = 'select * from (' || query || ') tab order by score desc';
    end if;

    return query execute query using $2, $3::float4, $4::int, $5, $6, $8::int, $9;
  end
$$
immutable parallel safe strict;


-- The searches that give the compounds alone, without their scores, are asked of the tables of the structures by the
-- operators of the indexes of Sachem. The functions that do so (idsm.substructure_scan_stub, idsm.similarity_scan_stub,
-- idsm.substructure_scan_all and idsm.similarity_scan_all) are SQL functions that are not strict, so that the planner
-- takes their queries for parts of the statement that calls them: it estimates the conditions by the indexes, scans
-- the indexes with the other conditions of the statement, and stops a scan that is read for its first rows only. A
-- branch that the arguments of a call rule out is not planned at all. A search for the best compounds (topn) or a
-- sorted one needs the scores, and a name that is no name of a dataset is the name of an index itself, so those are
-- left to the functions above.
--
-- A function names the tables of the structures in its body, which the planner parses whole, even the branches that
-- it leaves out, so the functions can name only the tables that exist, and a database need not hold every dataset:
-- the function below makes them with the tables that the database has when it is called. This script calls it, and so
-- does the script of the Sachem index of every dataset (src/main/sql/<dataset>/sachem.sql), so that the searches take
-- a dataset in once it has its index.
create function idsm.define_sachem_scan_functions() returns void language plpgsql as
$definition$
  declare
    -- the datasets, by the order of the columns of the functions over all of them, with their tables of the structures
    datasets constant varchar[] := array['pubchem', 'chembl', 'chebi', 'wikidata', 'molmedb', 'pdb', 'mona', 'isdb', 'drugbank'];
    tables constant varchar[] := array['pubchem.compound_molfiles', 'chembl.molecule_molfiles', 'chebi.class_molfiles', 'wikidata.compound_structures', 'molmedb.substances', 'pdb.compounds', 'mona.compound_structures', 'isdb.compounds', 'drugbank.compounds'];
    ids constant varchar[] := array['compound', 'molecule', 'class', 'compound', 'id', 'id', 'compound', 'id', 'id'];
    structures constant varchar[] := array['molfile', 'molfile', 'molfile', 'smiles', 'canonical_smiles', 'molfile', 'structure', 'smiles', 'molfile'];

    substructure constant varchar := 'operator(sachem.@>) sachem.substructure_query($2, $3, $4, $5, $6, $7, $8, $9, $13::bigint)';
    similarity constant varchar := 'operator(sachem.%) sachem.similarity_query($2, $3::float4, $4::int, $5, $6)';

    present varchar[] := array[]::varchar[];
    substructure_stub varchar := '';
    similarity_stub varchar := '';
    substructure_all varchar := '';
    similarity_all varchar := '';
    columns varchar;
    fallback varchar := '';
  begin
    for i in 1 .. cardinality(datasets) loop
      if to_regclass(tables[i]) is null then
        continue;
      end if;

      present := present || datasets[i];

      -- the columns of a function over all the datasets: the score, and the compounds of this dataset in their column
      columns := 'null::float8';

      for j in 1 .. cardinality(datasets) loop
        columns := columns || ', ' || case when j = i then ids[i] else 'null::integer' end;
      end loop;

      substructure_stub := substructure_stub || '  select ' || ids[i] || ', null::float8 from ' || tables[i] || E'\n' ||
          '    where $1 = ' || quote_literal(datasets[i]) || ' and $11 = -1 and not $12 and ' || structures[i] || ' ' ||
          substructure || E'\n  union all\n';

      similarity_stub := similarity_stub || '  select ' || ids[i] || ', null::float8 from ' || tables[i] || E'\n' ||
          '    where $1 = ' || quote_literal(datasets[i]) || ' and $8 = -1 and not $9 and ' || structures[i] || ' ' ||
          similarity || E'\n  union all\n';

      substructure_all := substructure_all || '  select ' || columns || ' from ' || tables[i] || E'\n' ||
          '    where ' || quote_literal(datasets[i]) || ' = any($1) and $11 = -1 and not $12 and ' || structures[i] || ' ' ||
          substructure || E'\n  union all\n';

      similarity_all := similarity_all || '  select ' || columns || ' from ' || tables[i] || E'\n' ||
          '    where ' || quote_literal(datasets[i]) || ' = any($1) and $8 = -1 and not $9 and ' || structures[i] || ' ' ||
          similarity || E'\n  union all\n';
    end loop;

    -- a name of a dataset whose table is not there is taken for the name of an index, as any other name is
    if cardinality(present) > 0 then
      select ' or $1 not in (' || string_agg(quote_literal(name), ', ') || ')' into fallback from unnest(present) as name;
    end if;

    execute 'create or replace function idsm.substructure_scan_stub(varchar, varchar, sachem.search_mode = ''SUBSTRUCTURE'', sachem.charge_mode = ''DEFAULT_AS_ANY'', sachem.isotope_mode = ''IGNORE'', sachem.radical_mode = ''DEFAULT_AS_ANY'', sachem.stereo_mode = ''IGNORE'', sachem.aromaticity_mode = ''AUTO'', sachem.tautomer_mode = ''IGNORE'', varchar = ''UNSPECIFIED'', numeric = -1, boolean = false, numeric = 0) returns table (compound int, score float8) language sql as $body$' || E'\n' ||
        substructure_stub ||
        '  select compound, score from idsm.substructure_search_stub($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13)' || E'\n' ||
        '    where $11 <> -1 or $12' || fallback || E';\n$body$ stable parallel restricted';

    execute 'create or replace function idsm.similarity_scan_stub(varchar, varchar, float8 = 0.85, numeric = 1, sachem.aromaticity_mode = ''AUTO'', sachem.tautomer_mode = ''IGNORE'', varchar = ''UNSPECIFIED'', numeric = -1, boolean = false) returns table (compound int, score float8) language sql as $body$' || E'\n' ||
        similarity_stub ||
        '  select compound, score from idsm.similarity_search_stub($1, $2, $3, $4, $5, $6, $7, $8, $9)' || E'\n' ||
        '    where $8 <> -1 or $9' || fallback || E';\n$body$ stable parallel restricted';

    execute 'create or replace function idsm.substructure_scan_all(varchar[], varchar, sachem.search_mode = ''SUBSTRUCTURE'', sachem.charge_mode = ''DEFAULT_AS_ANY'', sachem.isotope_mode = ''IGNORE'', sachem.radical_mode = ''DEFAULT_AS_ANY'', sachem.stereo_mode = ''IGNORE'', sachem.aromaticity_mode = ''AUTO'', sachem.tautomer_mode = ''IGNORE'', varchar = ''UNSPECIFIED'', numeric = -1, boolean = false, numeric = 0) returns table (score float8, pubchem integer, chembl integer, chebi integer, wikidata integer, molmedb integer, pdb integer, mona integer, isdb integer, drugbank integer) language sql as $body$' || E'\n' ||
        substructure_all ||
        '  select * from idsm.substructure_search_all($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13)' || E'\n' ||
        E'    where $11 <> -1 or $12;\n$body$ stable parallel restricted';

    execute 'create or replace function idsm.similarity_scan_all(varchar[], varchar, float8 = 0.85, numeric = 1, sachem.aromaticity_mode = ''AUTO'', sachem.tautomer_mode = ''IGNORE'', varchar = ''UNSPECIFIED'', numeric = -1, boolean = false) returns table (score float8, pubchem integer, chembl integer, chebi integer, wikidata integer, molmedb integer, pdb integer, mona integer, isdb integer, drugbank integer) language sql as $body$' || E'\n' ||
        similarity_all ||
        '  select * from idsm.similarity_search_all($1, $2, $3, $4, $5, $6, $7, $8, $9)' || E'\n' ||
        E'    where $8 <> -1 or $9;\n$body$ stable parallel restricted';
  end
$definition$;

select idsm.define_sachem_scan_functions();
