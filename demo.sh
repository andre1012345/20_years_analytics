#!/usr/bin/env bash
# ============================================================
# demo.sh - LIVE demo: Mahout K-Means (Manhattan distance) on the
# SEER B2 (socio-context) pipeline, then re-attachment and dashboard.
# Run from the HOST, from the repo root.
#
# Scope: runs ONLY the K-Means clustering stage live (the part meant
# to be watched), then re-attaches profiles to the fresh clusters and
# opens the dashboard with the new data. Requires K-Means inputs
# (vectors-seq-B2, canopy-B2) to already exist on HDFS - if they
# don't, this script tells you to run run_pipeline.sh first and
# exits; it does NOT regenerate the full pipeline itself.
#
# Safety: /seer/kmeans-B2 is backed up before the K-Means run and
# restored automatically if K-Means fails, so there is always a
# result to fall back to. Never touches raw.csv or /seer/clean.
# Idempotent: re-attach output and the exported file are overwritten
# each run; the HTTP server is reused if already running, never
# duplicated.
#
# Self-contained: does not source or call any other .sh script.
# ============================================================
set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

MASTER=master
SCRIPTS=/opt/scripts
STREAM=/opt/hadoop/contrib/streaming/hadoop-streaming-1.2.1.jar
DM=org.apache.mahout.common.distance.ManhattanDistanceMeasure
MAX_ITER=6

VECTORS_SEQ=/seer/vectors-seq-B2
CANOPY_CLUSTERS=/seer/canopy-B2/clusters-0-final
KMEANS_OUT=/seer/kmeans-B2
KMEANS_BACKUP=/seer/kmeans-B2.prev
KMEANS_BACKUP_MADE=false

REATTACH_OUT=/seer/profiles-B2
CENTROIDS_REMOTE=/root/centroids.txt
EXPORT_FILE="$SCRIPT_DIR/dashboard/profiles_B2_en.txt"
DASHBOARD_FILE=dashboard/oncology_dashboard_data_driven.html
HTTP_PORT=8000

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
    echo "!!!          show it with: docker exec $MASTER mahout clusterdump -i $KMEANS_OUT/<clusters-N-final> -dm $DM"
  fi
}

trap 'echo; echo "!!! demo.sh FAILED."; restore_kmeans_backup' ERR

# ------------------------------------------------------------
banner "STEP 1/6: Pre-flight checks"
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
MISSING=false
if ! hdfs_exists $VECTORS_SEQ; then
  echo "   MISSING: $VECTORS_SEQ"
  MISSING=true
fi
if ! hdfs_exists $CANOPY_CLUSTERS; then
  echo "   MISSING: $CANOPY_CLUSTERS"
  MISSING=true
fi

if [ "$MISSING" = true ]; then
  echo "ERROR: K-Means inputs are not ready on HDFS." >&2
  echo "Run ./run_pipeline.sh first to build them (ingest -> normalize -> vectors -> canopy), then re-run demo.sh." >&2
  exit 1
fi
echo "   All K-Means inputs present."

# ------------------------------------------------------------
banner "STEP 2/6: Preparing K-Means output (idempotent)"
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
banner "STEP 3/6: Running K-Means with Mahout (Manhattan distance)"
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
# the steps below) will NOT overwrite this fresh, valid result with
# the old one.
if [ "$KMEANS_BACKUP_MADE" = true ]; then
  docker exec $MASTER hadoop dfs -rmr $KMEANS_BACKUP >/dev/null 2>&1 || true
  KMEANS_BACKUP_MADE=false
fi

# From here on, a failure is no longer a K-Means failure, so there
# is nothing left to restore.
trap 'echo; echo "!!! demo.sh FAILED (after K-Means completed)."' ERR

# ------------------------------------------------------------
banner "STEP 4/6: Resulting cluster centroids"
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

# ------------------------------------------------------------
banner "STEP 5/6: Re-attachment job -> $REATTACH_OUT"
# ------------------------------------------------------------

echo ">> Regenerating centroids.txt from $KMEANS_OUT/$LATEST_FINAL..."
docker exec $MASTER bash -c \
  "mahout clusterdump -i $KMEANS_OUT/$LATEST_FINAL -dm $DM 2>/dev/null | grep 'VL-' > $CENTROIDS_REMOTE"

docker exec $MASTER hadoop dfs -rmr $REATTACH_OUT 2>/dev/null || true
run_filtered bash -c "cd /root && hadoop jar $STREAM \
  -D mapred.reduce.tasks=1 \
  -input /seer/clean -output $REATTACH_OUT \
  -mapper 'python3 assign_mapper4.py' \
  -reducer 'python3 aggregate_reducer4_final_en.py' \
  -file $SCRIPTS/assign_mapper4.py -file $SCRIPTS/aggregate_reducer4_final_en.py -file $CENTROIDS_REMOTE"

# ------------------------------------------------------------
banner "STEP 6/6: Exporting results + launching dashboard"
# ------------------------------------------------------------

echo ">> Exporting $REATTACH_OUT/part-00000 -> $EXPORT_FILE"
docker exec $MASTER hadoop dfs -cat $REATTACH_OUT/part-00000 > "$EXPORT_FILE"

if [ ! -s "$EXPORT_FILE" ]; then
  echo "ERROR: exported $EXPORT_FILE is empty." >&2
  exit 1
fi
echo ">> Exported $(wc -l < "$EXPORT_FILE") lines."

port_in_use() {
  (exec 3<>/dev/tcp/127.0.0.1/$HTTP_PORT) 2>/dev/null
  local rc=$?
  exec 3>&- 2>/dev/null; exec 3<&- 2>/dev/null
  return $rc
}

# pgrep is the precise check (matches our server specifically) but
# isn't guaranteed on every WSL install; port_in_use is a fallback
# that works regardless (at the cost of also matching an unrelated
# process that happens to already hold this port).
if pgrep -f "http.server $HTTP_PORT" >/dev/null 2>&1 || port_in_use; then
  echo ">> HTTP server already running on port $HTTP_PORT -> reusing it."
else
  echo ">> Starting HTTP server on port $HTTP_PORT (serving $SCRIPT_DIR)..."
  ( cd "$SCRIPT_DIR" && nohup python3 -m http.server $HTTP_PORT >/tmp/demo_http_server.log 2>&1 & )
  for i in 1 2 3 4 5; do
    (exec 3<>/dev/tcp/127.0.0.1/$HTTP_PORT) 2>/dev/null && { exec 3>&- 2>/dev/null; break; }
    sleep 1
  done
fi

URL="http://localhost:$HTTP_PORT/$DASHBOARD_FILE"
echo ""
echo ">> Dashboard URL: $URL"
if command -v wslview >/dev/null 2>&1; then
  wslview "$URL" || true
elif command -v explorer.exe >/dev/null 2>&1; then
  explorer.exe "$URL" || true
elif command -v xdg-open >/dev/null 2>&1; then
  xdg-open "$URL" || true
else
  echo ">> No browser launcher found (tried wslview, explorer.exe, xdg-open). Open the URL above manually."
fi

echo ""
echo ">> Demo complete."
