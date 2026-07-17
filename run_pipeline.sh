#!/usr/bin/env bash
# ============================================================
# run_pipeline.sh - Run the FULL pipeline from raw.csv.
# Run from the HOST. Use for a full rebuild (~10 min).
# NOT recommended live: pre-run it, then use run_reattach.sh live.
# Scripts are read from /opt/scripts (bind-mounted ./src, see docker-compose.yml).
#
# Every job is given an explicit mapred.job.name so the JobTracker
# UI (http://localhost:19030) shows readable names instead of the
# generic "streaming"/class-name defaults - useful for slide screenshots.
#
# Determinism: Canopy (stage 4) is order-sensitive across its parallel
# mappers, so re-running it on unchanged input can still change the
# cluster count/composition (see README's Determinism section). By
# default this script REUSES an existing /seer/canopy-B2 instead of
# regenerating it, so demo.sh always starts K-Means from the same
# frozen centroids. Pass --regen-canopy to force a fresh Canopy run
# (e.g. after changing t1/t2 or normalize4.py's vector layout).
# ============================================================
set -e

REGEN_CANOPY=false
for arg in "$@"; do
  case "$arg" in
    --regen-canopy) REGEN_CANOPY=true ;;
    *) echo "Unknown argument: $arg (only --regen-canopy is supported)" >&2; exit 1 ;;
  esac
done

MASTER=master
SCRIPTS=/opt/scripts
STREAM=/opt/hadoop/contrib/streaming/hadoop-streaming-1.2.1.jar
DM=org.apache.mahout.common.distance.ManhattanDistanceMeasure

echo ">> Cleaning previous B2 outputs (keeping raw.csv, keeping canopy-B2 unless --regen-canopy)..."
CLEAN_TARGETS="/seer/clean /seer/vectors-text-B2 /seer/vectors-seq-B2 /seer/kmeans-B2 /seer/profiles-B2"
if [ "$REGEN_CANOPY" = true ]; then
  CLEAN_TARGETS="$CLEAN_TARGETS /seer/canopy-B2"
fi
docker exec $MASTER hadoop dfs -rmr $CLEAN_TARGETS 2>/dev/null || true

echo ">> [1/6] Preprocessing (filter + encode) -> /seer/clean"
docker exec $MASTER bash -c "cd /root && hadoop jar $STREAM -D mapred.reduce.tasks=0 -D mapred.job.name=01-Ingest-RawToClean -input /seer/raw.csv -output /seer/clean -mapper 'python3 mapper.py' -file $SCRIPTS/mapper.py"

echo ">> [2/6] Normalization -> /seer/vectors-text-B2"
docker exec $MASTER bash -c "cd /root && hadoop jar $STREAM -D mapred.reduce.tasks=0 -D mapred.job.name=02-Normalize-CleanToVectors -input /seer/clean -output /seer/vectors-text-B2 -mapper 'python3 normalize4.py' -file $SCRIPTS/normalize4.py"

echo ">> [3/6] Convert to SequenceFile -> /seer/vectors-seq-B2"
docker exec $MASTER mahout org.apache.mahout.clustering.conversion.InputDriver -i /seer/vectors-text-B2 -o /seer/vectors-seq-B2 -v org.apache.mahout.math.RandomAccessSparseVector

echo ">> [4/6] Canopy (estimate K, initial centroids) -> /seer/canopy-B2"
if [ "$REGEN_CANOPY" = false ] && docker exec $MASTER hadoop dfs -test -e /seer/canopy-B2/clusters-0-final 2>/dev/null; then
  echo "   Existing /seer/canopy-B2/clusters-0-final found -> reusing it (pass --regen-canopy to force regeneration)."
else
  docker exec $MASTER mahout canopy -i /seer/vectors-seq-B2 -o /seer/canopy-B2 -dm $DM -t1 1.3 -t2 0.75 -ow
fi

echo ">> [5/6] K-Means -> /seer/kmeans-B2"
docker exec $MASTER mahout kmeans -i /seer/vectors-seq-B2 -c /seer/canopy-B2/clusters-0-final -o /seer/kmeans-B2 -dm $DM -x 6 -cl -ow

echo ">> [6/6] Re-attachment (site, sex, count) -> /seer/profiles-B2"
docker exec $MASTER bash -c \
  'mahout clusterdump -i /seer/kmeans-B2/clusters-2-final -dm '"$DM"' 2>/dev/null | grep "VL-" > /root/centroids.txt'
docker exec $MASTER bash -c "cd /root && hadoop jar $STREAM -D mapred.reduce.tasks=1 -D mapred.job.name=06-Reattach-Profiles -input /seer/clean -output /seer/profiles-B2 -mapper 'python3 assign_mapper4.py' -reducer 'python3 aggregate_reducer4_final_en.py' -file $SCRIPTS/assign_mapper4.py -file $SCRIPTS/aggregate_reducer4_final_en.py -file centroids.txt"

echo ""
echo ">> Pipeline complete. Result:"
echo "=================================================================="
docker exec $MASTER hadoop dfs -cat /seer/profiles-B2/part-00000
echo ""
echo ">> JobTracker UI (named jobs, for screenshots): http://localhost:19030"
