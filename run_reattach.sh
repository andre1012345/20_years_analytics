#!/usr/bin/env bash
# ============================================================
# run_reattach.sh - Run ONLY the final re-attachment job (fast).
# This is the job to run LIVE during the demo (~1 min).
# Run from the HOST. Assumes 00_setup.sh already ran.
# ============================================================
set -e

MASTER=master
SCRIPTS=/opt/scripts
STREAM=/opt/hadoop/contrib/streaming/hadoop-streaming-1.2.1.jar

echo ">> Regenerating centroids.txt from the current K-Means run..."
docker exec $MASTER bash -c \
  'mahout clusterdump -i /seer/kmeans-B2/clusters-2-final -dm org.apache.mahout.common.distance.ManhattanDistanceMeasure 2>/dev/null | grep "VL-" > /root/centroids.txt'

echo ">> Removing previous output (if any)..."
docker exec $MASTER hadoop dfs -rmr /seer/profiles-B2 2>/dev/null || true

echo ">> Running the re-attachment MapReduce job..."
docker exec $MASTER bash -c "cd /root && hadoop jar $STREAM \
  -D mapred.reduce.tasks=1 \
  -input /seer/clean -output /seer/profiles-B2 \
  -mapper 'python3 assign_mapper4.py' \
  -reducer 'python3 aggregate_reducer4_final_en.py' \
  -file $SCRIPTS/assign_mapper4.py -file $SCRIPTS/aggregate_reducer4_final_en.py -file centroids.txt"

echo ""
echo ">> Result table:"
echo "=================================================================="
docker exec $MASTER hadoop dfs -cat /seer/profiles-B2/part-00000
