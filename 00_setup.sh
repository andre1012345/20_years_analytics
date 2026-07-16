#!/usr/bin/env bash
# ============================================================
# 00_setup.sh - Prepare the cluster for a demo run.
# Run from the HOST (not inside the container).
# Checks HDFS and generates centroids.txt from the current K-Means run.
# Scripts live on ./src, bind-mounted read-only into master at /opt/scripts
# (see docker-compose.yml) - no docker cp needed.
# ============================================================
set -e

MASTER=master
SCRIPTS=/opt/scripts

echo ">> [1/3] Checking cluster and HDFS safe mode..."
docker exec $MASTER hadoop dfsadmin -safemode get

echo ">> [2/3] Verifying scripts are the generic version (read centroids.txt)..."
docker exec $MASTER grep -q centroids.txt $SCRIPTS/assign_mapper4.py \
  && echo "   mapper  OK" || { echo "   ERROR: mapper is not the generic version"; exit 1; }
docker exec $MASTER grep -q centroids.txt $SCRIPTS/aggregate_reducer4_final_en.py \
  && echo "   reducer OK" || { echo "   ERROR: reducer is not the generic version"; exit 1; }

echo ">> [3/3] Generating centroids.txt from the current K-Means result..."
docker exec $MASTER bash -c \
  'mahout clusterdump -i /seer/kmeans-B2/clusters-2-final -dm org.apache.mahout.common.distance.ManhattanDistanceMeasure 2>/dev/null | grep "VL-" > /root/centroids.txt'
echo "   centroids.txt content:"
docker exec $MASTER cat /root/centroids.txt

echo ""
echo ">> Setup complete. The cluster is ready."
