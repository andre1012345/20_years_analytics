# SEER Oncology Clustering — Hadoop 1.2.1 + Mahout 0.9 (Docker)

Distributed K-Means clustering of US SEER cancer registry records, run on a
4-node Hadoop/Mahout cluster in Docker. Records are grouped by socio-geographic
context (income, rurality, age, year of diagnosis) with sex, cancer site, and
case count deliberately excluded from the clustering vector, then re-attached
to each resulting cluster afterward to explain who's actually in it. Results
are visualized in a live HTML dashboard.

## Architecture

- **1 master + 3 workers**, built from the same image (`Dockerfile`), on one
  bridge network (`docker-compose.yml`).
- **Named Docker volumes** persist HDFS data across `docker compose down` (a
  plain `down` keeps your data; `down -v` wipes it).
- **`./src` is bind-mounted read-only** into `master:/opt/scripts`. Job
  scripts are edited on the host and picked up immediately by the container —
  no rebuild, no `docker cp`.
- **Ports** (host → container): NameNode UI `19870→50070`, JobTracker UI
  `19030→50030`, HDFS RPC `19000→9000`.

## Prerequisites

- Docker Desktop / Docker Engine + Compose.
- On Windows: WSL2, and run everything from a WSL shell (the scripts assume a
  POSIX shell, `/dev/tcp`, `docker`, and `python3` on the host PATH).
- Python 3 on the host, for the demo dashboard's `http.server`.
- `data/raw.csv` — the raw SEER extract (~3 GB). Not tracked in git (see
  `.gitignore`); you need your own copy.

## One-time cluster setup

```bash
docker compose up -d
```

`raw.csv` needs to exist on HDFS at `/seer/raw.csv` before anything else can
run. No script automates this load step — do it once, manually:

```bash
docker cp data/raw.csv master:/tmp/raw.csv
docker exec master hadoop dfs -mkdir -p /seer
docker exec master hadoop dfs -put /tmp/raw.csv /seer/raw.csv
docker exec master rm /tmp/raw.csv
```

Because HDFS data lives in named volumes, this is only needed once per
volume set — it survives `docker compose down` / `up` and container restarts.

## Pipeline stages

| # | Stage | Script (in `src/`) | Input | Output |
|---|-------|---------------------|-------|--------|
| 1 | Ingest (filter + encode) | `mapper.py` | `/seer/raw.csv` | `/seer/clean` |
| 2 | Normalize to clustering vector | `normalize4.py` | `/seer/clean` | `/seer/vectors-text-B2` |
| 3 | Convert to SequenceFile | Mahout `InputDriver` | `/seer/vectors-text-B2` | `/seer/vectors-seq-B2` |
| 4 | Canopy (estimate K, initial centroids) | Mahout `canopy` | `/seer/vectors-seq-B2` | `/seer/canopy-B2` |
| 5 | K-Means (Manhattan distance) | Mahout `kmeans` | `/seer/vectors-seq-B2` + canopy | `/seer/kmeans-B2` |
| 6 | Re-attachment (site, sex, case count) | `assign_mapper4.py` + `aggregate_reducer4_final_en.py` | `/seer/clean` + centroids | `/seer/profiles-B2` |

The clustering vector (stage 2) is deliberately **4-dimensional: income,
rurality, age, year** — sex, cancer site, and case count are excluded on
purpose, so clusters reflect socio-demographic context rather than being
dominated by sex (see `src/normalize4.py`'s docstring, and the earlier
experiment writeup in `results/expB2_socio-context/README.md`). Those
excluded fields are re-attached in stage 6 to answer questions like "what's
the gender split in this cluster?" or "which cancer sites dominate?".

Centroids are never hardcoded: `assign_mapper4.py` reads them at runtime from
a `centroids.txt` file produced by Mahout's `clusterdump`, so re-attachment
works against whichever K-Means run just finished.

## Scripts (entry points you run from the host)

| Script | Purpose | Typical use |
|--------|---------|-------------|
| **`run_pipeline.sh`** | Full rebuild: all 6 stages, from `raw.csv` to `profiles-B2`. ~10 min. Cleans previous B2 outputs first (never touches `raw.csv`). Every job gets an explicit `mapred.job.name` for readable names in the JobTracker UI. **Reuses an existing `/seer/canopy-B2` by default** instead of regenerating it (see Determinism below); pass `--regen-canopy` to force a fresh Canopy run. | Run once after setup, or whenever `src/*.py` logic changes and you need a clean rebuild. Not meant to be run live in front of an audience. |
| **`demo.sh`** | Live demo: re-runs **only** K-Means (stage 5) live with timing and a clean/filtered console output, dynamically detects the converged `clusters-N-final`, re-runs re-attachment (stage 6), exports the result to `./dashboard/profiles_B2_en.txt`, and opens the dashboard. Backs up `/seer/kmeans-B2` first and restores it automatically if K-Means fails. Requires stages 1-4 to already exist on HDFS — if they don't, it tells you to run `run_pipeline.sh` first and exits (it will not silently rebuild the whole pipeline). | The script to run during a live presentation. |
| `entrypoint.sh` | Docker `ENTRYPOINT`, baked into the image. Starts sshd, formats the NameNode on first boot, starts DFS/MapReduce daemons. Runs **inside** the containers, never invoked directly from the host. | Not run manually — documented here for completeness. |

## Determinism

Across runs, the *number* of clusters (and their profiles) could vary — traced
down to Canopy (stage 4): it's a single-pass, order-sensitive algorithm, and its
MapReduce job merges canopies from ~46 parallel mappers in a reduce step whose
input order isn't guaranteed stable run to run. Confirmed by live test:
re-running `mahout canopy` twice on the *same* `vectors-seq-B2` with the *same*
`t1`/`t2` produced 8 clusters both times, but with different centroids each
time — and neither matched the previously-live canopy (9 clusters). K-Means
itself was confirmed fully deterministic (two runs against a fixed canopy
produced byte-identical output).

Fix in place: `run_pipeline.sh` no longer regenerates `/seer/canopy-B2` if it
already exists (pass `--regen-canopy` to force it), so `demo.sh` — which never
touches Canopy itself — always starts K-Means from the same frozen centroids. A
recovery snapshot of the current official canopy and its input vectors is also
kept on HDFS at `/seer/canopy-B2.frozen` and `/seer/vectors-seq-B2.frozen`; if
`/seer/canopy-B2` is ever accidentally regenerated or corrupted, restore it with:

```bash
docker exec master hadoop dfs -rmr /seer/canopy-B2 /seer/vectors-seq-B2
docker exec master hadoop dfs -cp /seer/canopy-B2.frozen /seer/canopy-B2
docker exec master hadoop dfs -cp /seer/vectors-seq-B2.frozen /seer/vectors-seq-B2
```

Both `run_pipeline.sh` and `demo.sh` are self-contained (no `source`-ing of
other scripts) and safe to re-run: HDFS outputs are overwritten, `raw.csv`
and `/seer/clean` are never touched by `demo.sh`.

## Dashboard

`dashboard/oncology_dashboard_data_driven.html` is a static, self-contained
dashboard that auto-fetches `./profiles_B2_en.txt` (relative path, same
directory) over HTTP and renders the cluster profiles as charts. If the
auto-fetch fails, it falls back to manual drag-and-drop upload of that same
file.

`demo.sh` starts a `python3 -m http.server 8000` in the repo root (reused if
already running — checked via `/dev/tcp`, no duplicate servers) and opens the
dashboard at `http://localhost:8000/dashboard/oncology_dashboard_data_driven.html`
(tries `wslview`, then `explorer.exe`, then `xdg-open`, falling back to just
printing the URL).

**Do not delete `dashboard/oncology_dashboard_data_driven.html`** — it's the
application itself, not a generated artifact; nothing recreates it.
`dashboard/profiles_B2_en.txt` *is* regenerated by every `demo.sh` run (and
gitignored, since it's a generated artifact, not source), but deleting it will
break the dashboard's auto-load until the next run.

## Repo layout

```
Dockerfile, docker-compose.yml   cluster image + topology
entrypoint.sh                    container boot script (master/worker roles)
src/                             MapReduce job scripts, bind-mounted into master:/opt/scripts
data/                            raw.csv (gitignored, not tracked)
run_pipeline.sh, demo.sh         host-side entry points (see above)
dashboard/                       the dashboard HTML + its latest profiles_B2_en.txt export (gitignored)
results/                         saved results from earlier experiments (e.g. expB2_socio-context), kept for reference
archive/                         earlier/superseded scripts and experiments, not used by the current pipeline
```

## Useful checks

```bash
docker exec master hadoop dfsadmin -safemode get     # HDFS safe mode
docker exec master hadoop dfs -ls /seer               # pipeline outputs
docker exec master hadoop dfs -cat /seer/profiles-B2/part-00000
```

JobTracker UI: http://localhost:19030 — useful to watch job progress live or
screenshot named jobs. `run_pipeline.sh` sets an explicit `mapred.job.name`
on all 6 stages (Hadoop-streaming jobs only support this — the Mahout-native
`InputDriver`/`canopy`/`kmeans` drivers use their own commons-cli parser and
reject `-D`, so they fall back to their built-in descriptive names, e.g.
"KMeans Driver running over input: ..."). `demo.sh` reuses the original,
unnamed job logic as-is.
