#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
Final job B2 - REDUCER: full explanation of each cluster.

Receives (sorted by cluster_id):   cluster_id <TAB> sex <TAB> site_name <TAB> count

For each cluster it prints:
  - PROFILE in REAL values (de-normalized centroid):
        income ($), area (category name), age (years), year
  - LOAD: total cases (sum of Count)
  - GENDER by CASES: % male / % female (not by profile: by real cases)
  - CANCER SITES: % within the cluster (oncological composition)
  - dominant site for males and for females

sex: 0 = Male, 1 = Female
"""

import sys

# --- Final K-Means B2 centroids (clusters-2-final): [income, rural, age, year] ---
CENTROIDS = {
    "0": [0.694, 0.696, 0.487, 0.587],
    "1": [0.275, 0.837, 0.679, 0.717],
    "2": [0.530, 0.091, 0.802, 0.645],
    "3": [0.360, 0.615, 0.829, 0.225],
    "4": [0.689, 0.103, 0.527, 0.257],
    "5": [0.479, 0.199, 0.283, 0.704],
    "6": [0.569, 0.416, 0.688, 0.892],
    "7": [0.321, 0.756, 0.389, 0.226],
}

# --- Inverse maps (index -> real label) ---
INCOME_BANDS = [
    "< $40,000", "$40-45k", "$45-50k", "$50-55k", "$55-60k", "$60-65k",
    "$65-70k", "$70-75k", "$75-80k", "$80-85k", "$85-90k", "$90-95k",
    "$95-100k", "$100-110k", "$110-120k", "$120k+",
]
RURAL_LABELS = [
    "metro area >=1M pop.",
    "metro area 250k-1M pop.",
    "metro area <250k pop.",
    "non-metro, adjacent to a metro area",
    "non-metro, not adjacent",
]
AGE_BANDS = [
    "<1 yr", "1-4 yrs", "5-9 yrs", "10-14 yrs", "15-19 yrs",
    "20-24 yrs", "25-29 yrs", "30-34 yrs", "35-39 yrs", "40-44 yrs",
    "45-49 yrs", "50-54 yrs", "55-59 yrs", "60-64 yrs", "65-69 yrs",
    "70-74 yrs", "75-79 yrs", "80-84 yrs", "85-89 yrs", "90+ yrs",
]


def clamp(i, lo, hi):
    return max(lo, min(hi, i))


def profile_str(cid):
    """De-normalize the cluster centroid into a readable profile."""
    if cid not in CENTROIDS:
        return "(profile unavailable)"
    inc, rur, age, yr = CENTROIDS[cid]
    i_inc = clamp(int(round(inc * 15)), 0, 15)
    i_rur = clamp(int(round(rur * 4)), 0, 4)
    i_age = clamp(int(round(age * 19)), 0, 19)
    year = 2000 + int(round(yr * 23))
    return ("mean income {} | area: {} | mean age {} | mean year {}"
            .format(INCOME_BANDS[i_inc], RURAL_LABELS[i_rur],
                    AGE_BANDS[i_age], year))


def flush(cid, tot, n_prof, mcase, fcase, site_all, site_m, site_f):
    if cid is None:
        return
    print("=" * 70)
    print("CLUSTER {}".format(cid))
    print("  PROFILE: {}".format(profile_str(cid)))
    print("  LOAD   : {} cases  ({} demographic profiles)".format(tot, n_prof))

    pm = 100.0 * mcase / tot if tot else 0.0
    pf = 100.0 * fcase / tot if tot else 0.0
    print("  GENDER (by cases): {:.1f}% male ({})  /  {:.1f}% female ({})"
          .format(pm, mcase, pf, fcase))

    print("  CANCER SITES (% of cluster):")
    for site, cnt in sorted(site_all.items(), key=lambda kv: kv[1], reverse=True)[:5]:
        p = 100.0 * cnt / tot if tot else 0.0
        print("      {:<38} {:>5.1f}%".format(site, p))

    if site_m:
        sm = sorted(site_m.items(), key=lambda kv: kv[1], reverse=True)[0]
        print("  dominant (male)  : {}".format(sm[0]))
    if site_f:
        sf = sorted(site_f.items(), key=lambda kv: kv[1], reverse=True)[0]
        print("  dominant (female): {}".format(sf[0]))


def main():
    cur = None
    tot = n_prof = mcase = fcase = 0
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
            flush(cur, tot, n_prof, mcase, fcase, site_all, site_m, site_f)
            cur = cid
            tot = n_prof = mcase = fcase = 0
            site_all = {}
            site_m = {}
            site_f = {}

        tot += cnt
        n_prof += 1
        site_all[site] = site_all.get(site, 0) + cnt
        if sex == 0:
            mcase += cnt
            site_m[site] = site_m.get(site, 0) + cnt
        else:
            fcase += cnt
            site_f[site] = site_f.get(site, 0) + cnt

    flush(cur, tot, n_prof, mcase, fcase, site_all, site_m, site_f)


if __name__ == "__main__":
    main()
