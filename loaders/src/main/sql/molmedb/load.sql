-- Synchronizes the schema molmedb with the dump loaded into the schema molmedb_tmp, inside the transaction of
-- load-molmedb.sh. Each table is first filled into a temporary table of the same row type and primary key, so that
-- the values get exactly the stored types and duplicate keys fail, and then merged into the table, which inserts,
-- updates or deletes only the differing rows. The problems of the dump are reported as the other loaders report them:
-- an error, i.e. a part of the dump that the load would leave out, fails the load at the end, so that incomplete data
-- are neither indexed nor committed, a warning is only reported.


--- problems ---

create temporary table pg_temp.problems (id serial, error boolean not null, kind varchar not null, detail varchar) on commit drop;

-- the files of the data directory, which load-molmedb.sh passes
insert into pg_temp.problems(error, kind, detail)
select true, 'no input file', file from regexp_split_to_table(:'missing_files', E'\n') as file where file != '';

insert into pg_temp.problems(error, kind, detail)
select true, 'unknown file', file from regexp_split_to_table(:'unknown_files', E'\n') as file where file != '';

-- the codes that the data are selected by, which a new release may extend
insert into pg_temp.problems(error, kind, detail)
select true, 'unknown type of an identifier', id || ': ' || type
from molmedb_tmp.identifiers
where type not in (1, 4, 5, 6, 7, 8)
order by id;

insert into pg_temp.problems(error, kind, detail)
select true, 'unknown state of an identifier', id || ': ' || state
from molmedb_tmp.identifiers
where state not in (0, 1, 3, 4)
order by id;

insert into pg_temp.problems(error, kind, detail)
select true, 'unknown type or state of a protein identifier', id || ': ' || type || ', ' || state
from molmedb_tmp.protein_identifiers
where type != 1 or state != 2
order by id;

insert into pg_temp.problems(error, kind, detail)
select true, 'unknown model type of a publication', model_id || ': ' || model_type
from molmedb_tmp.model_has_publications
where model_type != 'App\Models\Dataset'
order by model_id;

insert into pg_temp.problems(error, kind, detail)
select true, 'unknown identifier source of a publication', id || ': ' || identifier_source
from molmedb_tmp.publications
where identifier_source not in ('MED', '')
order by id;

-- the interactions are loaded with the publication of their dataset, so an interaction without it would be left out
insert into pg_temp.problems(error, kind, detail)
select true, 'passive interaction without a published dataset', interactions.id::varchar
from molmedb_tmp.interactions_passive as interactions
where not exists (select 1 from molmedb_tmp.datasets as datasets, molmedb_tmp.model_has_publications as model_publications
    where interactions.dataset_id = datasets.id and interactions.dataset_id = model_publications.model_id and model_publications.model_type = 'App\Models\Dataset')
order by interactions.id;

insert into pg_temp.problems(error, kind, detail)
select true, 'fluorescent interaction without a published dataset', interactions.id::varchar
from molmedb_tmp.fluorescent_properties as interactions
where not exists (select 1 from molmedb_tmp.datasets as datasets, molmedb_tmp.model_has_publications as model_publications
    where interactions.dataset_id = datasets.id and interactions.dataset_id = model_publications.model_id and model_publications.model_type = 'App\Models\Dataset')
order by interactions.id;

insert into pg_temp.problems(error, kind, detail)
select true, 'active interaction without a published dataset', interactions.id::varchar
from molmedb_tmp.interactions_active as interactions
where not exists (select 1 from molmedb_tmp.datasets as datasets, molmedb_tmp.model_has_publications as model_publications
    where interactions.dataset_id = datasets.id and interactions.dataset_id = model_publications.model_id and model_publications.model_type = 'App\Models\Dataset')
order by interactions.id;

-- a ChEMBL identifier given as a ChEBI one is left out
insert into pg_temp.problems(error, kind, detail)
select false, 'ignored ChEMBL identifier of the ChEBI type', id || ': ' || value
from molmedb_tmp.identifiers
where type = 6 and value like 'CHEMBL%' and state != 3
order by id;


--- substances ---

create temporary table pg_temp.substances (like molmedb.substances, primary key(id)) on commit drop;

insert into pg_temp.substances
(
    id,
    parent,
    charge,
    ph_start,
    ph_end,
    molecular_weight,
    logp,
    identifier,
    canonical_smiles,
    inchi,
    inchikey
)
select
    id,
    parent_id,
    charge,
    ph_start,
    ph_end,
    molecular_weight,
    logp,
    identifier,
    canonical_smiles,
    inchi,
    inchikey
from molmedb_tmp.structures as structures
where not exists (select 1 from molmedb_tmp.structure_links as links where links.identifier = structures.identifier);

merge into molmedb.substances as t
using pg_temp.substances as s on t.id = s.id
when matched and t is distinct from s then
    update set
        parent = s.parent,
        charge = s.charge,
        ph_start = s.ph_start,
        ph_end = s.ph_end,
        molecular_weight = s.molecular_weight,
        logp = s.logp,
        identifier = s.identifier,
        canonical_smiles = s.canonical_smiles,
        inchi = s.inchi,
        inchikey = s.inchikey
when not matched by target then
    insert values (s.*)
when not matched by source then
    delete;


--- substance_identifiers ---

create temporary table pg_temp.substance_identifiers (like molmedb.substance_identifiers, primary key(substance, type, value)) on commit drop;

insert into pg_temp.substance_identifiers
(
    substance,
    type,
    value
)
select distinct
    identifiers.structure_id,
    type,
    case identifiers.type
        when 6 then 'CHEBI:' || replace(identifiers.value, 'CHEBI:', '')
        when 8 then 'CHEMBL' || replace(upper(identifiers.value), 'CHEMBL', '')
        else trim(identifiers.value)
    end
from molmedb_tmp.identifiers as identifiers
where identifiers.state != 3 and identifiers.type in (1,4,5,6,7,8) and
    not (identifiers.type = 6 and identifiers.value like 'CHEMBL%') and
    not exists (select 1 from molmedb_tmp.structures as structures, molmedb_tmp.structure_links as links
        where identifiers.structure_id = structures.id and links.identifier = structures.identifier);

merge into molmedb.substance_identifiers as t
using pg_temp.substance_identifiers as s on t.substance = s.substance and t.type = s.type and t.value = s.value
when not matched by target then
    insert values (s.*)
when not matched by source then
    delete;


--- substance_links ---

-- the numbers of the linked identifiers; an identifier that is not a number is reported
create temporary table pg_temp.identifier_numbers on commit drop as
select
    identifiers.id,
    identifiers.structure_id,
    identifiers.type,
    identifiers.value,
    case identifiers.type
        when 4 then value
        when 5 then replace(trim(identifiers.value), 'DB', '')
        when 6 then replace(identifiers.value, 'CHEBI:', '')
        when 8 then replace(upper(identifiers.value), 'CHEMBL', '')
    end as number
from molmedb_tmp.identifiers as identifiers
where identifiers.state != 3 and identifiers.type in (4,5,6,8) and
    not (identifiers.type = 5 and identifiers.value like 'DBMET%') and
    not (identifiers.type = 6 and identifiers.value like 'CHEMBL%') and
    not exists (select 1 from molmedb_tmp.structures as structures, molmedb_tmp.structure_links as links
        where identifiers.structure_id = structures.id and links.identifier = structures.identifier);

insert into pg_temp.problems(error, kind, detail)
select true, 'malformed identifier', id || ': ' || value
from pg_temp.identifier_numbers
where not pg_input_is_valid(number, 'integer')
order by id;

create temporary table pg_temp.substance_links (like molmedb.substance_links, primary key(substance, type, value)) on commit drop;

insert into pg_temp.substance_links
(
    substance,
    type,
    value
)
select distinct structure_id, type, number::integer
from pg_temp.identifier_numbers
where pg_input_is_valid(number, 'integer');

merge into molmedb.substance_links as t
using pg_temp.substance_links as s on t.substance = s.substance and t.type = s.type and t.value = s.value
when not matched by target then
    insert values (s.*)
when not matched by source then
    delete;


--- substance_obsolete_identifiers ---

create temporary table pg_temp.substance_obsolete_identifiers (like molmedb.substance_obsolete_identifiers, primary key(identifier)) on commit drop;

insert into pg_temp.substance_obsolete_identifiers
(
    identifier,
    substance
)
select
    identifier,
    structure_id
from molmedb_tmp.structure_links;

merge into molmedb.substance_obsolete_identifiers as t
using pg_temp.substance_obsolete_identifiers as s on t.identifier = s.identifier
when matched and t is distinct from s then
    update set
        substance = s.substance
when not matched by target then
    insert values (s.*)
when not matched by source then
    delete;


--- interactions ---

create temporary table pg_temp.interactions (like molmedb.interactions, primary key(id)) on commit drop;

insert into pg_temp.interactions
(
    id,
    substance,
    membrane,
    method,
    reference,
    model_reference,
    logk,
    logk_accuracy,
    logperm,
    logperm_accuracy,
    x_min,
    x_min_accuracy,
    gpen,
    gpen_accuracy,
    gwat,
    gwat_accuracy,
    temperature,
    ph,
    charge,
    comment
)
select
    interactions.id,
    interactions.structure_id,
    datasets.membrane_id,
    datasets.method_id,
    interactions.publication_id,
    model_publications.publication_id,
    interactions.logk,
    interactions.logk_accuracy,
    interactions.logperm,
    interactions.logperm_accuracy,
    interactions.x_min,
    interactions.x_min_accuracy,
    interactions.gpen,
    interactions.gpen_accuracy,
    interactions.gwat,
    interactions.gwat_accuracy,
    interactions.temperature,
    interactions.ph,
    translate(interactions.charge, '+ ', ''),
    nullif(interactions.note, '')
from molmedb_tmp.interactions_passive as interactions, molmedb_tmp.datasets as datasets, molmedb_tmp.model_has_publications as model_publications
where interactions.dataset_id = datasets.id and interactions.dataset_id = model_publications.model_id and model_publications.model_type = 'App\Models\Dataset';

merge into molmedb.interactions as t
using pg_temp.interactions as s on t.id = s.id
when matched and t is distinct from s then
    update set
        substance = s.substance,
        membrane = s.membrane,
        method = s.method,
        reference = s.reference,
        model_reference = s.model_reference,
        logk = s.logk,
        logk_accuracy = s.logk_accuracy,
        logperm = s.logperm,
        logperm_accuracy = s.logperm_accuracy,
        x_min = s.x_min,
        x_min_accuracy = s.x_min_accuracy,
        gpen = s.gpen,
        gpen_accuracy = s.gpen_accuracy,
        gwat = s.gwat,
        gwat_accuracy = s.gwat_accuracy,
        temperature = s.temperature,
        ph = s.ph,
        charge = s.charge,
        comment = s.comment
when not matched by target then
    insert values (s.*)
when not matched by source then
    delete;


--- fluorescent_interactions ---

create temporary table pg_temp.fluorescent_interactions (like molmedb.fluorescent_interactions, primary key(id)) on commit drop;

insert into pg_temp.fluorescent_interactions
(
    id,
    substance,
    membrane,
    method,
    reference,
    model_reference,
    theta,
    theta_accuracy,
    abs_wl,
    abs_wl_accuracy,
    fluo_wl,
    fluo_wl_accuracy,
    qy,
    qy_accuracy,
    lt,
    lt_accuracy,
    temperature,
    ph,
    charge,
    comment
)
select
    interactions.id,
    interactions.structure_id,
    datasets.membrane_id,
    datasets.method_id,
    interactions.publication_id,
    model_publications.publication_id,
    interactions.theta,
    interactions.theta_accuracy,
    interactions.abs_wl,
    interactions.abs_wl_accuracy,
    interactions.fluo_wl,
    interactions.fluo_wl_accuracy,
    interactions.qy,
    interactions.qy_accuracy,
    interactions.lt,
    interactions.lt_accuracy,
    interactions.temperature,
    interactions.ph,
    translate(interactions.charge, '+ ', ''),
    nullif(interactions.note, '')
from molmedb_tmp.fluorescent_properties as interactions, molmedb_tmp.datasets as datasets, molmedb_tmp.model_has_publications as model_publications
where interactions.dataset_id = datasets.id and interactions.dataset_id = model_publications.model_id and model_publications.model_type = 'App\Models\Dataset';

merge into molmedb.fluorescent_interactions as t
using pg_temp.fluorescent_interactions as s on t.id = s.id
when matched and t is distinct from s then
    update set
        substance = s.substance,
        membrane = s.membrane,
        method = s.method,
        reference = s.reference,
        model_reference = s.model_reference,
        theta = s.theta,
        theta_accuracy = s.theta_accuracy,
        abs_wl = s.abs_wl,
        abs_wl_accuracy = s.abs_wl_accuracy,
        fluo_wl = s.fluo_wl,
        fluo_wl_accuracy = s.fluo_wl_accuracy,
        qy = s.qy,
        qy_accuracy = s.qy_accuracy,
        lt = s.lt,
        lt_accuracy = s.lt_accuracy,
        temperature = s.temperature,
        ph = s.ph,
        charge = s.charge,
        comment = s.comment
when not matched by target then
    insert values (s.*)
when not matched by source then
    delete;


--- membranes ---

create temporary table pg_temp.membranes (like molmedb.membranes, primary key(id)) on commit drop;

insert into pg_temp.membranes
(
    id,
    category,
    parent_category,
    name,
    abbreviation,
    description
)
select
    membranes.id,
    categories.id,
    categories.parent_id,
    trim(membranes.name),
    nullif(membranes.abbreviation, membranes.name),
    nullif(membranes.description, '')
from
    molmedb_tmp.membranes as membranes
    left join (molmedb_tmp.categories as categories join molmedb_tmp.model_has_categories as model_categories
        on categories.type = 1 and model_categories.category_id = categories.id) on model_categories.model_id = membranes.id;

merge into molmedb.membranes as t
using pg_temp.membranes as s on t.id = s.id
when matched and t is distinct from s then
    update set
        category = s.category,
        parent_category = s.parent_category,
        name = s.name,
        abbreviation = s.abbreviation,
        description = s.description
when not matched by target then
    insert values (s.*)
when not matched by source then
    delete;


--- membrane_parts ---

create temporary table pg_temp.membrane_parts (like molmedb.membrane_parts, primary key(membrane, chebi)) on commit drop;

insert into pg_temp.membrane_parts
(
    membrane,
    chebi
)
values
    ( 1, 45240),
    ( 2, 28866),
    ( 2, 16113),
    ( 3, 74669),
    (13, 73001),
    (14, 72999),
    (15, 73001),
    (20, 16113),
    (24, 90027),
    (26, 35255),
    (27, 74669),
    (27, 74986),
    (27, 16113),
    (28, 16113),
    (29, 17578),
    (31, 16113),
    (37, 45296),
    (38, 28817),
    (39, 16113),
    (39, 183652),
    (43, 34083),
    (43, 73001),
    (44, 34083),
    (48, 73001),
    (48, 16113),
    (49, 65211),
    (51, 60568),
    (52, 183653),
    (53, 183654),
    (54, 16188);

merge into molmedb.membrane_parts as t
using pg_temp.membrane_parts as s on t.membrane = s.membrane and t.chebi = s.chebi
when not matched by target then
    insert values (s.*)
when not matched by source then
    delete;


--- methods ---

create temporary table pg_temp.methods (like molmedb.methods, primary key(id)) on commit drop;

insert into pg_temp.methods
(
    id,
    category,
    parent_category,
    name,
    abbreviation,
    description
)
select
    methods.id,
    categories.id,
    categories.parent_id,
    methods.name,
    nullif(methods.abbreviation, methods.name),
    nullif(methods.description, '')
from
    molmedb_tmp.methods as methods
    left join (molmedb_tmp.categories as categories join molmedb_tmp.model_has_categories as model_categories
        on categories.type = 2 and model_categories.category_id = categories.id) on model_categories.model_id = methods.id;

merge into molmedb.methods as t
using pg_temp.methods as s on t.id = s.id
when matched and t is distinct from s then
    update set
        category = s.category,
        parent_category = s.parent_category,
        name = s.name,
        abbreviation = s.abbreviation,
        description = s.description
when not matched by target then
    insert values (s.*)
when not matched by source then
    delete;


--- transporters ---

create temporary table pg_temp.transporters (like molmedb.transporters, primary key(id)) on commit drop;

insert into pg_temp.transporters
(
    id,
    substance,
    protein,
    membrane,
    method,
    reference,
    model_reference,
    category,
    km,
    km_accuracy,
    ec50,
    ec50_accuracy,
    ki,
    ki_accuracy,
    ic50,
    ic50_accuracy,
    temperature,
    ph,
    charge,
    comment
)
select
    interactions.id,
    interactions.structure_id,
    interactions.protein_id,
    datasets.membrane_id,
    datasets.method_id,
    interactions.publication_id,
    model_publications.publication_id,
    interactions.category_id,
    interactions.km,
    interactions.km_accuracy,
    interactions.ec50,
    interactions.ec50_accuracy,
    interactions.ki,
    interactions.ki_accuracy,
    interactions.ic50,
    interactions.ic50_accuracy,
    interactions.temperature,
    interactions.ph,
    translate(interactions.charge, '+ ', ''),
    nullif(interactions.note, '')
from molmedb_tmp.interactions_active as interactions, molmedb_tmp.datasets as datasets, molmedb_tmp.model_has_publications as model_publications
where interactions.dataset_id = datasets.id and interactions.dataset_id = model_publications.model_id and model_publications.model_type = 'App\Models\Dataset';

merge into molmedb.transporters as t
using pg_temp.transporters as s on t.id = s.id
when matched and t is distinct from s then
    update set
        substance = s.substance,
        protein = s.protein,
        membrane = s.membrane,
        method = s.method,
        reference = s.reference,
        model_reference = s.model_reference,
        category = s.category,
        km = s.km,
        km_accuracy = s.km_accuracy,
        ec50 = s.ec50,
        ec50_accuracy = s.ec50_accuracy,
        ki = s.ki,
        ki_accuracy = s.ki_accuracy,
        ic50 = s.ic50,
        ic50_accuracy = s.ic50_accuracy,
        temperature = s.temperature,
        ph = s.ph,
        charge = s.charge,
        comment = s.comment
when not matched by target then
    insert values (s.*)
when not matched by source then
    delete;


--- proteins ---

create temporary table pg_temp.proteins (like molmedb.proteins, primary key(id)) on commit drop;

insert into pg_temp.proteins
(
    id,
    uniprot_id,
    name
)
select
    proteins.id,
    proteins.uniprot_id,
    identifiers.value
from
    molmedb_tmp.proteins as proteins
    left join molmedb_tmp.protein_identifiers as identifiers
        on proteins.id = identifiers.protein_id and identifiers.type = 1 and identifiers.state = 2;

merge into molmedb.proteins as t
using pg_temp.proteins as s on t.id = s.id
when matched and t is distinct from s then
    update set
        uniprot_id = s.uniprot_id,
        name = s.name
when not matched by target then
    insert values (s.*)
when not matched by source then
    delete;


--- references ---

create temporary table pg_temp.references (like molmedb.references, primary key(id)) on commit drop;

insert into pg_temp.references
(
    id,
    doi,
    pmid,
    citation
)
select
    id,
    trim(doi),
    case identifier_source when 'MED' then identifier end,
    citation
from molmedb_tmp.publications
where id not in (22, 1030, 1031, 1875, 1876, 4308);

insert into pg_temp.references
(
    id,
    label,
    homepage
)
values
    (  22, 'MolMeDB',   'https://molmedb.upol.cz/'),
    (1030, 'PubChem',   'https://pubchem.ncbi.nlm.nih.gov/'),
    (1031, 'ChEMBL',    'https://www.ebi.ac.uk/chembl/'),
    (1875, 'IUPHAR',    'https://www.guidetopharmacology.org/'),
    (1876, 'Metrabase', 'http://www-metrabase.ch.cam.ac.uk/'),
    (4308, 'BindingDB', 'https://bindingdb.org/');

merge into molmedb.references as t
using pg_temp.references as s on t.id = s.id
when matched and t is distinct from s then
    update set
        doi = s.doi,
        pmid = s.pmid,
        citation = s.citation,
        label = s.label,
        homepage = s.homepage
when not matched by target then
    insert values (s.*)
when not matched by source then
    delete;


--- reference_substances ---

create temporary table pg_temp.reference_substances (like molmedb.reference_substances, primary key(reference, substance)) on commit drop;

insert into pg_temp.reference_substances
(
    reference,
    substance
)
select interactions.publication_id, interactions.structure_id
from molmedb_tmp.interactions_active as interactions
where publication_id is not null
union
select interactions.publication_id, interactions.structure_id
from molmedb_tmp.interactions_passive as interactions
where publication_id is not null
union
select interactions.publication_id, interactions.structure_id
from molmedb_tmp.fluorescent_properties as interactions
where publication_id is not null
union
select interactions.publication_id, structures.parent_id
from molmedb_tmp.interactions_active as interactions, molmedb_tmp.structures as structures
where interactions.structure_id = structures.id and interactions.publication_id is not null and structures.parent_id is not null
union
select interactions.publication_id, structures.parent_id
from molmedb_tmp.interactions_passive as interactions, molmedb_tmp.structures as structures
where interactions.structure_id = structures.id and interactions.publication_id is not null and structures.parent_id is not null
union
select interactions.publication_id, structures.parent_id
from molmedb_tmp.fluorescent_properties  as interactions, molmedb_tmp.structures as structures
where interactions.structure_id = structures.id and interactions.publication_id is not null and structures.parent_id is not null
union
select model_publications.publication_id, interactions.structure_id
from molmedb_tmp.interactions_active as interactions, molmedb_tmp.model_has_publications as model_publications
where model_publications.model_id = interactions.dataset_id and model_publications.model_type = 'App\Models\Dataset'
union
select model_publications.publication_id, interactions.structure_id
from molmedb_tmp.interactions_passive as interactions, molmedb_tmp.model_has_publications as model_publications
where model_publications.model_id = interactions.dataset_id and model_publications.model_type = 'App\Models\Dataset'
union
select model_publications.publication_id, interactions.structure_id
from molmedb_tmp.fluorescent_properties as interactions, molmedb_tmp.model_has_publications as model_publications
where model_publications.model_id = interactions.dataset_id and model_publications.model_type = 'App\Models\Dataset'
union
select model_publications.publication_id, structures.parent_id
from molmedb_tmp.interactions_active as interactions, molmedb_tmp.structures as structures, molmedb_tmp.model_has_publications as model_publications
where interactions.structure_id = structures. id and model_publications.model_id = interactions.dataset_id and model_publications.model_type = 'App\Models\Dataset' and structures.parent_id is not null
union
select model_publications.publication_id, structures.parent_id
from molmedb_tmp.interactions_passive as interactions, molmedb_tmp.structures as structures, molmedb_tmp.model_has_publications as model_publications
where interactions.structure_id = structures. id and model_publications.model_id = interactions.dataset_id and model_publications.model_type = 'App\Models\Dataset' and structures.parent_id is not null
union
select model_publications.publication_id, structures.parent_id
from molmedb_tmp.fluorescent_properties as interactions, molmedb_tmp.structures as structures, molmedb_tmp.model_has_publications as model_publications
where interactions.structure_id = structures. id and model_publications.model_id = interactions.dataset_id and model_publications.model_type = 'App\Models\Dataset' and structures.parent_id is not null;

merge into molmedb.reference_substances as t
using pg_temp.reference_substances as s on t.reference = s.reference and t.substance = s.substance
when not matched by target then
    insert values (s.*)
when not matched by source then
    delete;


--- reference_membranes ---

create temporary table pg_temp.reference_membranes (like molmedb.reference_membranes, primary key(reference, membrane)) on commit drop;

insert into pg_temp.reference_membranes
(
    reference,
    membrane
)
select interactions.publication_id, datasets.membrane_id
from molmedb_tmp.interactions_passive as interactions, molmedb_tmp.datasets as datasets
where interactions.dataset_id = datasets.id and interactions.publication_id is not null
union
select interactions.publication_id, datasets.membrane_id
from molmedb_tmp.fluorescent_properties as interactions, molmedb_tmp.datasets as datasets
where interactions.dataset_id = datasets.id
union
select model_publications.publication_id, datasets.membrane_id
from molmedb_tmp.datasets as datasets, molmedb_tmp.model_has_publications as model_publications
where model_publications.model_id = datasets.id and model_publications.model_type = 'App\Models\Dataset' and datasets.membrane_id is not null;

merge into molmedb.reference_membranes as t
using pg_temp.reference_membranes as s on t.reference = s.reference and t.membrane = s.membrane
when not matched by target then
    insert values (s.*)
when not matched by source then
    delete;


--- reference_methods ---

create temporary table pg_temp.reference_methods (like molmedb.reference_methods, primary key(reference, method)) on commit drop;

insert into pg_temp.reference_methods
(
    reference,
    method
)
select interactions.publication_id, datasets.method_id
from molmedb_tmp.interactions_passive as interactions, molmedb_tmp.datasets as datasets
where interactions.dataset_id = datasets.id and interactions.publication_id is not null
union
select interactions.publication_id, datasets.method_id
from molmedb_tmp.interactions_active as interactions, molmedb_tmp.datasets as datasets
where interactions.dataset_id = datasets.id  and datasets.method_id is not null
union
select interactions.publication_id, datasets.method_id
from molmedb_tmp.fluorescent_properties as interactions, molmedb_tmp.datasets as datasets
where interactions.dataset_id = datasets.id
union
select model_publications.publication_id, datasets.method_id
from molmedb_tmp.datasets as datasets, molmedb_tmp.model_has_publications as model_publications
where model_publications.model_id = datasets.id and model_publications.model_type = 'App\Models\Dataset' and datasets.method_id is not null;

merge into molmedb.reference_methods as t
using pg_temp.reference_methods as s on t.reference = s.reference and t.method = s.method
when not matched by target then
    insert values (s.*)
when not matched by source then
    delete;


--- reference_proteins ---

create temporary table pg_temp.reference_proteins (like molmedb.reference_proteins, primary key(reference, protein)) on commit drop;

insert into pg_temp.reference_proteins
(
    reference,
    protein
)
select interactions.publication_id, interactions.protein_id
from molmedb_tmp.interactions_active as interactions
union
select model_publications.publication_id, interactions.protein_id
from molmedb_tmp.interactions_active as interactions, molmedb_tmp.model_has_publications as model_publications
where interactions.dataset_id = model_publications.model_id and model_publications.model_type = 'App\Models\Dataset';

merge into molmedb.reference_proteins as t
using pg_temp.reference_proteins as s on t.reference = s.reference and t.protein = s.protein
when not matched by target then
    insert values (s.*)
when not matched by source then
    delete;


--- statistics ---

set local molmedb.version to :'version';

do $$
begin
    if current_setting('molmedb.version') = '' then
        insert into pg_temp.problems(error, kind, detail) values (true, 'unknown version', 'MolMeDB');
    end if;

    -- a database without the tables of the statistics is left as it is, a missing row in it is an error
    if to_regclass('idsm.stats') is not null then
        update idsm.stats set count = (select count(*) from molmedb.substances) where name = 'MolMeDB Substances';

        if not found then
            insert into pg_temp.problems(error, kind, detail) values (true, 'count not set', 'MolMeDB Substances');
        end if;
    end if;

    if to_regclass('idsm.sources') is not null then
        update idsm.sources set version = current_setting('molmedb.version') where name = 'MolMeDB';

        if not found then
            insert into pg_temp.problems(error, kind, detail)
            values (true, 'version not set', 'MolMeDB: ' || current_setting('molmedb.version'));
        end if;
    end if;

    if to_regclass('idsm.version') is not null then
        update idsm.version set date = greatest(date, date_trunc('second', now()));

        if not found then
            insert into pg_temp.problems(error, kind, detail) values (true, 'version date not set', null);
        end if;
    end if;
end
$$;


--- problems ---

-- the first occurrences of each kind, then the numbers of all the kinds, as the other loaders print them
\set QUIET on
\pset tuples_only on
\pset format unaligned
\set QUIET off

with
    counts as (select error, kind, count(*) as count, min(id) as first from pg_temp.problems group by error, kind),
    numbered as (select error, kind, detail, row_number() over (partition by error, kind order by id) as n from pg_temp.problems)
select line from
(
    select 0 as part, counts.first as rank, numbered.n as n,
        '    ' || case when numbered.error then 'error' else 'warning' end || ': ' || numbered.kind || coalesce(': ' || numbered.detail, '') as line
    from numbered join counts using (error, kind)
    where numbered.n <= 10
    union all
    select 0, first, 11, '    ' || case when error then 'error' else 'warning' end || ': ' || kind || ': further occurrences are only counted'
    from counts
    where count > 10
    union all
    select 1, 0, 0, ''
    union all
    select 2, 0, 0, case when exists (select 1 from counts where error) then 'errors:' else 'no errors' end
    union all
    select 3, first, 0, '    ' || kind || ': ' || count from counts where error
    union all
    select 4, 0, 0, case when exists (select 1 from counts where not error) then 'warnings:' else 'no warnings' end
    union all
    select 5, first, 0, '    ' || kind || ': ' || count from counts where not error
    union all
    select 6, 0, 0, ''
) as lines
order by part, rank, n;

-- an error fails the load, so that the incomplete data are neither indexed nor committed
do $$
begin
    if exists (select 1 from pg_temp.problems where error) then
        raise exception 'incomplete data cannot be committed';
    end if;
end
$$;


--- sachem index ---

-- The index of the access method follows the changes of its table by itself: the rows that this load has written get
-- into the index when the load commits, at the latest. Reading what the index says about its molecules puts them
-- there at once, so the structures of this load that the index refuses, or indexes with a warning, are reported here.
-- An index that does not exist yet is left out: molmedb-dbfinish builds it from the whole table after the first load.
select 'sachem index of molmedb.substances not built yet, it is built after the load'
where to_regclass('molmedb.substances__canonical_smiles__sachem') is null;

create temporary table pg_temp.sachem_messages (compound integer, message varchar) on commit drop;

do $$
begin
    if to_regclass('molmedb.substances__canonical_smiles__sachem') is not null then
        insert into pg_temp.sachem_messages
        select messages.compound, messages.message
        from sachem.index_messages('molmedb.substances__canonical_smiles__sachem') as messages,
            molmedb.substances as substances
        where substances.ctid = messages.address and substances.xmin = pg_current_xact_id_if_assigned()::xid;
    end if;
end
$$;

with refused as
(
    select compound, message, row_number() over (order by compound) as n from pg_temp.sachem_messages
)
select line from
(
    select n, '    warning: structure refused by Sachem: ' || compound || ': ' || message as line from refused where n <= 10
    union all
    select 11, '    warning: structure refused by Sachem: further occurrences are only counted' from refused having count(*) > 10
    union all
    select 12, '  sachem.index_messages -> count: ' || count(*) from refused having count(*) > 0
) as lines
order by n;
