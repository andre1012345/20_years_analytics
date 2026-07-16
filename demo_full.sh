#!/usr/bin/env bash
# ============================================================
# demo_full.sh - Full LIVE demo: K-Means -> re-attachment ->
# dashboard, one command, host-side.
#
# Phase 1 (steps 1-4): sources demo_kmeans.sh verbatim - same
# K-Means run, same banners, same backup/restore fallback.
# Phase 2 (steps 5-7): regenerates centroids.txt from the SAME
# kmeans-B2 run that just finished (dynamic clusters-N-final,
# not hardcoded), re-runs the re-attachment job exactly as
# run_reattach.sh does, exports the result to a local file the
# dashboard fetches over HTTP, then serves + opens it.
#
# Never touches raw.csv or /seer/clean. Idempotent: re-attach
# output and the exported file are overwritten each run; the
# HTTP server is reused if already running, never duplicated.
# ============================================================
set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

REATTACH_OUT=/seer/profiles-B2
CENTROIDS_REMOTE=/root/centroids.txt
EXPORT_FILE="$SCRIPT_DIR/profiles_B2_en.txt"
DASHBOARD_FILE=oncology_dashboard_data_driven.html
HTTP_PORT=8000

# ------------------------------------------------------------
# Phase 1: K-Means (unchanged logic, unchanged file)
# ------------------------------------------------------------
source "$SCRIPT_DIR/demo_kmeans.sh"

# Replace demo_kmeans.sh's trap: from here on, a failure is no
# longer a K-Means failure, so there's nothing to restore.
trap 'echo; echo "!!! demo_full.sh FAILED (after K-Means completed)."' ERR

# ------------------------------------------------------------
banner "STEP 5/7: Regenerating centroids.txt from the current K-Means run"
# ------------------------------------------------------------
docker exec $MASTER bash -c \
  "mahout clusterdump -i $KMEANS_OUT/$LATEST_FINAL -dm $DM 2>/dev/null | grep 'VL-' > $CENTROIDS_REMOTE"
echo ">> centroids.txt regenerated from $KMEANS_OUT/$LATEST_FINAL"

# ------------------------------------------------------------
banner "STEP 6/7: Running the re-attachment job -> $REATTACH_OUT"
# ------------------------------------------------------------
docker exec $MASTER hadoop dfs -rmr $REATTACH_OUT 2>/dev/null || true
run_filtered bash -c "cd /root && hadoop jar $STREAM \
  -D mapred.reduce.tasks=1 \
  -input /seer/clean -output $REATTACH_OUT \
  -mapper 'python3 assign_mapper4.py' \
  -reducer 'python3 aggregate_reducer4_final_en.py' \
  -file $SCRIPTS/assign_mapper4.py -file $SCRIPTS/aggregate_reducer4_final_en.py -file $CENTROIDS_REMOTE"

# ------------------------------------------------------------
banner "STEP 7/7: Exporting results + launching dashboard"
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
echo ">> Full demo complete."
