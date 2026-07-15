#!/bin/bash
# Usage: entrypoint.sh [master|worker]   (default: worker)
set -e
ROLE="${1:-worker}"

# sshd is needed on EVERY node: the master ssh's into workers to launch
# their DataNode/TaskTracker, so workers must accept ssh before the master runs.
mkdir -p /run/sshd
/usr/sbin/sshd

if [ "$ROLE" = "worker" ]; then
  echo "[worker] $(hostname) up, sshd running. Master will start my daemons."
  exec tail -f /dev/null
fi

# ---------- master ----------
echo "[master] waiting for workers' sshd..."
for w in $(cat "${HADOOP_CONF_DIR}/slaves"); do
  until nc -z "$w" 22 2>/dev/null; do
    echo "[master]   ...waiting for $w:22"; sleep 2
  done
  echo "[master]   $w reachable"
done

# Format the NameNode exactly once (first boot only)
if [ ! -d /opt/hadoop-data/tmp/dfs/name ]; then
  echo "[master] formatting NameNode..."
  echo "Y" | "${HADOOP_HOME}/bin/hadoop" namenode -format
fi

# start-dfs.sh:   NameNode here + ssh into each slave -> DataNode
# start-mapred.sh: JobTracker here + ssh into each slave -> TaskTracker
"${HADOOP_HOME}/bin/start-dfs.sh"
"${HADOOP_HOME}/bin/start-mapred.sh"
"${HADOOP_HOME}/bin/hadoop" dfsadmin -safemode wait >/dev/null 2>&1 || true

echo "============================================================"
echo " Distributed Hadoop 1.2.1 + Mahout 0.9 cluster is up."
echo "   NameNode UI : http://localhost:50070   (Live Nodes = 3)"
echo "   JobTracker  : http://localhost:50030"
echo "   Run Mahout  : docker exec -it master mahout kmeans ..."
echo "============================================================"

exec tail -F ${HADOOP_HOME}/logs/*.log 2>/dev/null || tail -f /dev/null
