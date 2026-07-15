#!/usr/bin/env bash
# ============================================================
# show_results.sh - Display pre-computed results (read-only).
# Run from the HOST. Use during the demo to show outputs
# already on HDFS without re-running any job.
# ============================================================

MASTER=master
DM=org.apache.mahout.common.distance.ManhattanDistanceMeasure

echo ">> HDFS working directory (/seer):"
docker exec $MASTER hadoop dfs -ls /seer
echo ""

echo ">> Clean dataset size (number of profiles):"
docker exec $MASTER bash -c 'hadoop dfs -cat /seer/clean/part-* | wc -l'
echo ""

echo ">> Final K-Means centroids (income, rural, age, year):"
docker exec $MASTER bash -c "mahout clusterdump -i /seer/kmeans-B2/clusters-2-final -dm $DM 2>/dev/null | grep 'VL-'"
echo ""

echo ">> Final profiles table:"
echo "=================================================================="
docker exec $MASTER hadoop dfs -cat /seer/profiles-B2/part-00000
