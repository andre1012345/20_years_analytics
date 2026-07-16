#!/usr/bin/env bash
# ============================================================
# demo_kmeans.sh - LIVE demo: Mahout K-Means (Manhattan distance)
# on the SEER B2 (socio-context) pipeline.
# Run from the HOST. Target: ~15 min live presentation.
#
# Focus: run K-Means itself live, timed, with big on-screen
# banners and filtered (low-noise) Hadoop/Mahout output.
# Regenerates ONLY missing K-Means inputs (normalize ->
# InputDriver -> canopy); never touches raw.csv or /seer/clean.
# Idempotent: /seer/kmeans-B2 is backed up before the run and
# restored automatically if K-Means itself fails, so there is
# always a result to fall back to.
# ============================================================
set -e

MASTER=master
SCRIPTS=/opt/scripts
STREAM=/opt/hadoop/contrib/streaming/hadoop-streaming-1.2.1.jar
DM=org.apache.mahout.common.distance.ManhattanDistanceMeasure
T1=1.3
T2=0.75
MAX_ITER=6

VECTORS_TEXT=/seer/vectors-text-B2
VECTORS_SEQ=/seer/vectors-seq-B2
CANOPY=/seer/canopy-B2
CANOPY_CLUSTERS=$CANOPY/clusters-0-final
KMEANS_OUT=/seer/kmeans-B2
KMEANS_BACKUP=/seer/kmeans-B2.prev
KMEANS_BACKUP_MADE=false

banner() {
  echo ""
  echo "============================================================"
  echo " $1"
  echo "============================================================"
}

hdfs_exists() {
  docker exec $MASTER hadoop dfs -test -e "$1" 2>/dev/null
}

# Runs "$@" through docker exec, filtered to key progress lines for
# the audience (job start/progress/completion, iteration boundaries,
# errors) while suppressing Hadoop/Mahout's verbose INFO/counter
# spam. Uses PIPESTATUS so a grep-with-no-matches never masks a
# real command failure.
run_filtered() {
  docker exec $MASTER "$@" 2>&1 \
    | grep -iE --line-buffered 'map [0-9]+% *reduce|running job:|job complete:|clustering data|running clustering|program took|error|exception|failed'
  return ${PIPESTATUS[0]}
}

restore_kmeans_backup() {
  if [ "$KMEANS_BACKUP_MADE" = true ]; then
    echo "!!! Restoring last known-good $KMEANS_OUT from backup..."
    docker exec $MASTER hadoop dfs -rmr $KMEANS_OUT >/dev/null 2>&1 || true
    docker exec $MASTER hadoop dfs -mv $KMEANS_BACKUP $KMEANS_OUT
    echo "!!! FALLBACK: $KMEANS_OUT now holds the pre-computed result again."
    echo "!!! Show it with: ./show_results.sh"
    echo "!!!          or: docker exec $MASTER mahout clusterdump -i $KMEANS_OUT/<clusters-N-final> -dm $DM"
  fi
}

trap 'echo; echo "!!! demo_kmeans.sh FAILED."; restore_kmeans_backup' ERR

# ------------------------------------------------------------
banner "STEP 1/4: Pre-flight checks"
# ------------------------------------------------------------

echo ">> Checking master container is running..."
if ! docker exec $MASTER true 2>/dev/null; then
  echo "ERROR: the '$MASTER' container is not running. Start the cluster first: docker compose up -d" >&2
  exit 1
fi

echo ">> Checking HDFS safe mode..."
docker exec $MASTER hadoop dfsadmin -safemode wait >/dev/null 2>&1 || true
docker exec $MASTER hadoop dfsadmin -safemode get

echo ">> Checking K-Means inputs on HDFS..."
NEED_NORMALIZE=false
NEED_INPUTDRIVER=false
NEED_CANOPY=false

if ! hdfs_exists $VECTORS_TEXT; then
  echo "   $VECTORS_TEXT missing -> will regenerate (normalize)"
  NEED_NORMALIZE=true
  NEED_INPUTDRIVER=true
fi
if ! hdfs_exists $VECTORS_SEQ; then
  echo "   $VECTORS_SEQ missing -> will regenerate (InputDriver)"
  NEED_INPUTDRIVER=true
fi
if ! hdfs_exists $CANOPY_CLUSTERS; then
  echo "   $CANOPY_CLUSTERS missing -> will regenerate (canopy)"
  NEED_CANOPY=true
fi

if [ "$NEED_NORMALIZE" = false ] && [ "$NEED_INPUTDRIVER" = false ] && [ "$NEED_CANOPY" = false ]; then
  echo "   All K-Means inputs present -> skipping straight to K-Means."
fi

if [ "$NEED_NORMALIZE" = true ]; then
  banner "Regenerating input: Normalization -> $VECTORS_TEXT"
  docker exec $MASTER hadoop dfs -rmr $VECTORS_TEXT 2>/dev/null || true
  run_filtered bash -c "cd /root && hadoop jar $STREAM -D mapred.reduce.tasks=0 -input /seer/clean -output $VECTORS_TEXT -mapper 'python3 normalize4.py' -file $SCRIPTS/normalize4.py"
fi

if [ "$NEED_INPUTDRIVER" = true ]; then
  banner "Regenerating input: SequenceFile conversion -> $VECTORS_SEQ"
  docker exec $MASTER hadoop dfs -rmr $VECTORS_SEQ 2>/dev/null || true
  run_filtered mahout org.apache.mahout.clustering.conversion.InputDriver \
    -i $VECTORS_TEXT -o $VECTORS_SEQ -v org.apache.mahout.math.RandomAccessSparseVector
fi

if [ "$NEED_CANOPY" = true ]; then
  banner "Regenerating input: Canopy (initial centroids) -> $CANOPY"
  docker exec $MASTER hadoop dfs -rmr $CANOPY 2>/dev/null || true
  run_filtered mahout canopy -i $VECTORS_SEQ -o $CANOPY -dm $DM -t1 $T1 -t2 $T2 -ow
fi

# ------------------------------------------------------------
banner "STEP 2/4: Preparing K-Means output (idempotent)"
# ------------------------------------------------------------

if hdfs_exists $KMEANS_OUT; then
  echo ">> Existing $KMEANS_OUT found -> backing it up to $KMEANS_BACKUP for safety..."
  hdfs_exists $KMEANS_BACKUP && docker exec $MASTER hadoop dfs -rmr $KMEANS_BACKUP >/dev/null 2>&1
  docker exec $MASTER hadoop dfs -mv $KMEANS_OUT $KMEANS_BACKUP
  KMEANS_BACKUP_MADE=true
else
  echo ">> No existing $KMEANS_OUT -> nothing to back up."
fi

# ------------------------------------------------------------
banner "STEP 3/4: Running K-Means with Mahout (Manhattan distance)"
# ------------------------------------------------------------

echo ">> Input:      $VECTORS_SEQ"
echo ">> Init from:  $CANOPY_CLUSTERS  (canopy output)"
echo ">> Output:     $KMEANS_OUT"
echo ">> Distance:   Manhattan"
echo ">> Max iter:   $MAX_ITER"
echo ""

START_TS=$(date +%s)
run_filtered mahout kmeans -i $VECTORS_SEQ -c $CANOPY_CLUSTERS -o $KMEANS_OUT -dm $DM -x $MAX_ITER -cl -ow
END_TS=$(date +%s)
ELAPSED=$((END_TS - START_TS))

echo ""
echo ">> K-Means finished in ${ELAPSED}s."

# Run succeeded: the backed-up old result is no longer needed as a
# fallback. Clearing the flag also means a later failure (e.g. in
# the display step below) will NOT overwrite this fresh, valid
# result with the old one.
if [ "$KMEANS_BACKUP_MADE" = true ]; then
  docker exec $MASTER hadoop dfs -rmr $KMEANS_BACKUP >/dev/null 2>&1 || true
  KMEANS_BACKUP_MADE=false
fi

# ------------------------------------------------------------
banner "STEP 4/4: Resulting cluster centroids"
# ------------------------------------------------------------

LATEST_FINAL=$(docker exec $MASTER hadoop dfs -ls $KMEANS_OUT 2>/dev/null \
  | grep -oE 'clusters-[0-9]+-final' | sort -t- -k2,2n | tail -1)

if [ -z "$LATEST_FINAL" ]; then
  echo "ERROR: no clusters-N-final directory found under $KMEANS_OUT" >&2
  exit 1
fi

ITERATIONS=$(echo "$LATEST_FINAL" | grep -oE '[0-9]+')

DUMP=$(docker exec $MASTER bash -c "mahout clusterdump -i $KMEANS_OUT/$LATEST_FINAL -dm $DM 2>/dev/null" | grep '^VL-' || true)

if [ -z "$DUMP" ]; then
  echo "ERROR: clusterdump produced no centroids for $KMEANS_OUT/$LATEST_FINAL" >&2
  exit 1
fi

N_CLUSTERS=$(echo "$DUMP" | wc -l)

echo "Centroids (income, rural, age, year - all normalized 0-1):"
echo "$DUMP"
echo ""
echo "------------------------------------------------------------"
echo " Clusters found : $N_CLUSTERS"
echo " Iterations run : $ITERATIONS (max allowed: $MAX_ITER)"
echo " K-Means time   : ${ELAPSED}s"
echo "------------------------------------------------------------"

echo ""
echo ">> Demo complete."
