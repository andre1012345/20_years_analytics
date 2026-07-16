#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
Job finale - REDUCER: AGGREGAZIONE per cluster (Strada 1).

Riceve da stdin le righe emesse dal mapper, ORDINATE per chiave (cluster_id):
    cluster_id <TAB> site_name <TAB> count

Per ogni cluster calcola:
  - casi totali          = somma dei Count            (carico epidemiologico)
  - numero di profili    = righe assegnate al cluster
  - casi per tumore      = somma Count per Site       (tumori dominanti)
ed emette un riepilogo leggibile con i 5 tumori principali di ciascun cluster.

Nota: Hadoop Streaming garantisce che tutte le righe con la stessa chiave
arrivino consecutive e ordinate, quindi si aggrega "a finestra" sul cambio
di cluster_id (pattern reducer classico).
"""

import sys


def flush(cluster_id, total_count, n_profiles, site_counts):
    if cluster_id is None:
        return
    # tumori ordinati per casi decrescenti
    top = sorted(site_counts.items(), key=lambda kv: kv[1], reverse=True)
    print("=" * 60)
    print("CLUSTER {}".format(cluster_id))
    print("  casi totali (Sigma Count) : {}".format(total_count))
    print("  profili assegnati         : {}".format(n_profiles))
    print("  tumori principali (per numero di casi):")
    for site, cnt in top[:5]:
        pct = 100.0 * cnt / total_count if total_count else 0.0
        print("      {:<38} {:>10}  ({:4.1f}%)".format(site, cnt, pct))


def main():
    cur_id = None
    total_count = 0
    n_profiles = 0
    site_counts = {}

    for line in sys.stdin:
        line = line.rstrip("\n").rstrip("\r")
        if not line:
            continue
        parts = line.split("\t")
        if len(parts) != 3:
            continue
        cid, site, cnt = parts
        try:
            cnt = int(cnt)
        except ValueError:
            continue

        if cid != cur_id:
            # cambio cluster: scarica il precedente
            flush(cur_id, total_count, n_profiles, site_counts)
            cur_id = cid
            total_count = 0
            n_profiles = 0
            site_counts = {}

        total_count += cnt
        n_profiles += 1
        site_counts[site] = site_counts.get(site, 0) + cnt

    # ultimo cluster
    flush(cur_id, total_count, n_profiles, site_counts)


if __name__ == "__main__":
    main()
