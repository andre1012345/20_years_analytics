#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
Job finale B2 - REDUCER: arricchimento dei cluster socio-contestuali.

Riceve (ordinato per cluster_id):
    cluster_id <TAB> sex <TAB> site_name <TAB> count

Per ogni cluster calcola:
  - casi totali (Sigma Count)
  - COMPOSIZIONE DI GENERE: casi maschili vs femminili (% M / % F)
      -> risponde alla domanda "e' un problema di genere?"
  - tumori principali complessivi
  - tumore dominante SEPARATAMENTE per maschi e per femmine

sex: 0=Male, 1=Female
"""

import sys


def flush(cid, tot, n_prof, male_cases, female_cases, site_all, site_m, site_f):
    if cid is None:
        return
    print("=" * 66)
    print("CLUSTER {}".format(cid))
    print("  casi totali (Sigma Count) : {}".format(tot))
    print("  profili assegnati         : {}".format(n_prof))

    # composizione di genere
    pm = 100.0 * male_cases / tot if tot else 0.0
    pf = 100.0 * female_cases / tot if tot else 0.0
    print("  composizione di genere    : {:.1f}% M   {:.1f}% F".format(pm, pf))

    # tumori principali complessivi
    top = sorted(site_all.items(), key=lambda kv: kv[1], reverse=True)
    print("  tumori principali (tutti):")
    for site, cnt in top[:4]:
        p = 100.0 * cnt / tot if tot else 0.0
        print("      {:<38} {:>10}  ({:4.1f}%)".format(site, cnt, p))

    # tumore dominante per sesso
    if site_m:
        sm = sorted(site_m.items(), key=lambda kv: kv[1], reverse=True)[0]
        print("  tumore dominante maschi   : {} ({} casi)".format(sm[0], sm[1]))
    if site_f:
        sf = sorted(site_f.items(), key=lambda kv: kv[1], reverse=True)[0]
        print("  tumore dominante femmine  : {} ({} casi)".format(sf[0], sf[1]))


def main():
    cur = None
    tot = 0
    n_prof = 0
    male_cases = 0
    female_cases = 0
    site_all = {}
    site_m = {}
    site_f = {}

    for line in sys.stdin:
        line = line.rstrip("\n").rstrip("\r")
        if not line:
            continue
        parts = line.split("\t")
        if len(parts) != 4:
            continue
        cid, sex, site, cnt = parts
        try:
            cnt = int(cnt)
            sex = int(sex)
        except ValueError:
            continue

        if cid != cur:
            flush(cur, tot, n_prof, male_cases, female_cases, site_all, site_m, site_f)
            cur = cid
            tot = 0
            n_prof = 0
            male_cases = 0
            female_cases = 0
            site_all = {}
            site_m = {}
            site_f = {}

        tot += cnt
        n_prof += 1
        site_all[site] = site_all.get(site, 0) + cnt
        if sex == 0:
            male_cases += cnt
            site_m[site] = site_m.get(site, 0) + cnt
        else:
            female_cases += cnt
            site_f[site] = site_f.get(site, 0) + cnt

    flush(cur, tot, n_prof, male_cases, female_cases, site_all, site_m, site_f)


if __name__ == "__main__":
    main()
