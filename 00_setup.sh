#!/usr/bin/env bash
# ============================================================
# 00_setup.sh - Prepare the cluster for a demo run.
# Run from the HOST (not inside the container).
# Copies the Python scripts into the master, checks HDFS,
# and generates centroids.txt from the current K-Means run.
# ============================================================
set -e

MASTER=master
SRC=/mnt/c/big_data/src

echo ">> [1/4] Checking cluster and HDFS safe mode..."
docker exec $MASTER hadoop dfsadmin -safemode get

echo ">> [2/4] Copying Python scripts into the master container..."
docker cp $SRC/mapper.py                        $MASTER:/root/mapper.py
docker cp $SRC/normalize4.py                     $MASTER:/root/normalize4.py
docker cp $SRC/assign_mapper4.py                 $MASTER:/root/assign_mapper4.py
docker cp $SRC/aggregate_reducer4_final_en.py    $MASTER:/root/aggregate_reducer4_final_en.py

echo ">> [3/4] Verifying scripts are the generic version (read centroids.txt)..."
docker exec $MASTER grep -q centroids.txt /root/assign_mapper4.py \
  && echo "   mapper  OK" || { echo "   ERROR: mapper is not the generic version"; exit 1; }
docker exec $MASTER grep -q centroids.txt /root/aggregate_reducer4_final_en.py \
  && echo "   reducer OK" || { echo "   ERROR: reducer is not the generic version"; exit 1; }

echo ">> [4/4] Generating centroids.txt from the current K-Means result..."
docker exec $MASTER bash -c \
  'mahout clusterdump -i /seer/kmeans-B2/clusters-2-final -dm org.apache.mahout.common.distance.ManhattanDistanceMeasure 2>/dev/null | grep "VL-" > /root/centroids.txt'
echo "   centroids.txt content:"
docker exec $MASTER cat /root/centroids.txt

echo ""
echo ">> Setup complete. The cluster is ready."
