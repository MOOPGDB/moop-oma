# moop-oma

Runs OMA standalone 2.7.0 for a gene set against a fixed set of 10 reference genomes. The output gives
MOOP its human orthologs (for gene names) and GO terms.

This is part of MOOP. The MOOP pipeline (moop-pipeline) reads the run folders; the scripts are not
useful on their own.

## Requirements

- OMA standalone 2.7.0, and a template run folder (the OMA download plus the reference genomes
  and their precomputed all-against-all).
- A genome datastore: `<organism>/<genome>/<gene set>/` with `protein.aa.fa`, `protein2gene.txt`
  and `metadata.yaml` (with `ncbi-taxon-id`).
- NCBI taxonomy dump (`nodes.dmp`, `names.dmp`).
- moop-pipeline (for `find_reference_genome.pl`).
- Slurm.

## Set up

```bash
cp oma.conf.example oma.conf     # fill in the paths
```

## Run a gene set

```bash
bash setup_oma_runs.sh <organism>/<genome>/<gene set>     # or: -f list.tsv
bash submit_oma_runs.sh <organism>/<genome>/<gene set>    # parts 1 -> 2 -> 3, chained
bash oma_status_check.sh                                  # progress and next step of every run
```

When part 3 is done, in the run folder:

```bash
cd mapGO && ./get_OMA_GO_terms.sh <PREFIX>
```

Step by step: `HOWTO_NEW_SPECIES.md`. Reference set and species trees: `METHODS.md`.
How OMA output becomes gene names: `OMA_SET_AND_NAMING.md`.
