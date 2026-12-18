# moop-oma

Runs OMA standalone 2.7.0 for a gene set against a fixed set of 10 reference genomes. The output gives
MOOP its human orthologs (for gene names) and GO terms.

This is part of MOOP. The MOOP pipeline (moop-pipeline) reads the run folders; the scripts are not
useful on their own.

## Where this fits in MOOP

<!-- The same table is in every MOOP tool repo; keep them in step. -->
moop-pipeline builds each gene set (`organism.sqlite` and its files) and ships it to the site with copy2moop.

| Repo | Needs moop-pipeline results | moop-pipeline uses its results | Run it |
|---|---|---|---|
| **moop-oma** (this repo) | **—** | **✓ names (human orthologs) and GO terms** | **before the gene set is built** |
| moop-rosettastone | ✓ gene sets, names, organism.sqlite (MOOP mode) | ✓ crosswalk.sqlite, shipped by copy2moop | after all of an organism's gene sets are built |
| moop-orthofinder | ✓ organism.sqlite and protein.aa.fa of the clade's gene sets | ✓ homologs.sqlite per clade, shipped by copy2moop | after the clade's gene sets are built |
| moop-expression | ✓ the built gene set | ✓ expression bundles, shipped by copy2moop | after the gene set is built |
| moop-orgdb | ✓ features.tsv and the GO files | — (not shipped) | after the gene set is built |

✓ = yes, — = no. moop-oma also calls moop-pipeline's `find_reference_genome.pl` (`MOOP_PIPELINE` in `oma.conf`).

## Requirements

- OMA standalone 2.7.0, and a template run folder (the OMA download plus the reference genomes
  and their precomputed all-against-all), set by `OMA_TEMPLATES` and `DEFAULT_TEMPLATE` in
  oma.conf. It is an export from the OMA browser, not downloaded by any script here; see
  [Building a template](HOWTO_NEW_SPECIES.md#building-a-template).
- A genome datastore: `<organism>/<genome>/<gene set>/` with `protein.aa.fa`, `protein2gene.txt`
  and `metadata.yaml` (with `ncbi-taxon-id`).
- NCBI taxonomy dump (`nodes.dmp`, `names.dmp`).
- moop-pipeline (for `find_reference_genome.pl`).
- Slurm.

## Set up

Settings live in your working folder (the folder that holds the run folders), not in this repo:

```bash
cd /path/to/OMA_v2
cp /path/to/moop-oma/oma.conf.example oma.conf     # fill in the paths
```

Every script takes `-c FILE` (or `--conf FILE`); without it, it reads `./oma.conf` from the folder you run it in.

## Run a gene set

```bash
bash setup_oma_runs.sh <organism>/<genome>/<gene set>     # or: -f list.tsv
bash submit_oma_runs.sh <organism>/<genome>/<gene set>    # parts 1 -> 2 -> 3 -> 4 (GO mapping), chained
bash oma_status_check.sh                                  # progress and next step of every run
```

Part 4 (`oma-part4-mapGO.sh`) maps GO terms when part 3 has finished: `mapGO/<PREFIX>.GO.tsv` and `mapGO/go.tsv`.
To run it by hand (e.g. after a failure), in the run folder: `sbatch oma-part4-mapGO.sh` (or
`cd mapGO && ./get_OMA_GO_terms.sh <PREFIX>`). Its job name is `OMA_MAPGO_JOB_NAME` in oma.conf (default `oma4`).

## Keep the finished runs

```bash
bash submit_archive_oma_runs.sh --all     # Slurm array; or: bash archive_oma_runs.sh <organism>/<genome>/<gene set>
```

Copies each finished run to `OMA_ARCHIVE` (oma.conf): `Output/` (the two per-group FASTA folders packed as `.tar.gz`),
`DB/`, `parameters.drw`, `README.exportedAllAll`, `REFERENCE_GENOME.txt`, `mapGO/` GO files, the job scripts and logs,
and a `README.md` (source folder, OMA version, template, species tree, dates, job ids). The run folder is not changed.

After the MOOP pipeline reads OMA from `OMA_ARCHIVE`, set `PIPELINE_READS_OMA_ARCHIVE=yes` in oma.conf, and
`archive_oma_runs.sh --retire --all` moves each copied run folder to `OMA_V2/archived/<organism>/<genome>/<geneset>`.
`oma_status_check.sh` lists those as ARCHIVED; `setup_oma_runs.sh` will not set them up again.

Step by step: `HOWTO_NEW_SPECIES.md`. Reference set and species trees: `METHODS.md`.
How OMA output becomes gene names: `OMA_SET_AND_NAMING.md`.
