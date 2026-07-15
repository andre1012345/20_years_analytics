#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
Final job B2 - MAPPER: re-assignment to the socio-contextual clusters (4 dim).

Reads /seer/clean (25 values), rebuilds the normalized 4-dim vector
[income, rural, age, year], assigns it to the nearest K-Means centroid
(Manhattan), and emits for the enrichment step:
    cluster_id <TAB> sex <TAB> site_name <TAB> count

Centroids are NOT hard-coded: they are loaded at startup from a text file
'centroids.txt' produced by Mahout's clusterdump, so the mapper works for
ANY K-Means run. The file is shipped to the job with -file centroids.txt and
is therefore available in the task working directory.

Expected line format in centroids.txt (clusterdump output), e.g.:
    VL-0{n=118310 c=[0.287, 0.794, 0.618, 0.266] r=[...]}
"""

import sys
import os
import re

SITE_WHITELIST = [
    "Oral Cavity and Pharynx", "Digestive System", "Respiratory System",
    "Bones and Joints", "Soft Tissue including Heart",
    "Skin excluding Basal and Squamous", "Breast", "Female Genital System",
    "Male Genital System", "Urinary System", "Eye and Orbit",
    "Brain and Other Nervous System", "Endocrine System", "Lymphoma",
    "Myeloma", "Leukemia", "Mesothelioma", "Kaposi Sarcoma", "Miscellaneous",
]
N_SITES = 19

INCOME_MAX = 15.0
RURAL_MAX = 4.0
AGE_MAX = 19.0
YEAR_MAX = 23.0

CENTROIDS_FILE = "centroids.txt"

# Matches lines like:  VL-0{n=... c=[0.287, 0.794, 0.618, 0.266] r=[...]}
_LINE_RE = re.compile(r'VL-(\d+)\{[^}]*?c=\[([^\]]+)\]')


def load_centroids(path):
    """Parse clusterdump output into [(cluster_id, [c0,c1,c2,c3]), ...]."""
    centroids = []
    with open(path) as f:
        for line in f:
            m = _LINE_RE.search(line)
            if not m:
                continue
            cid = int(m.group(1))
            coords = [float(x) for x in m.group(2).split(",")]
            centroids.append((cid, coords))
    return centroids


def manhattan(a, b):
    return sum(abs(a[i] - b[i]) for i in range(len(a)))


def main():
    # Load centroids once, from the file shipped with the job.
    if not os.path.exists(CENTROIDS_FILE):
        sys.stderr.write("ERROR: {} not found in task dir\n".format(CENTROIDS_FILE))
        sys.exit(1)
    centroids = load_centroids(CENTROIDS_FILE)
    if not centroids:
        sys.stderr.write("ERROR: no centroids parsed from {}\n".format(CENTROIDS_FILE))
        sys.exit(1)

    for line in sys.stdin:
        line = line.rstrip("\n").rstrip("\r")
        if not line:
            continue
        parts = line.split()
        if len(parts) != 25:
            continue
        try:
            vals = [float(v) for v in parts]
        except ValueError:
            continue

        site_idx = -1
        for i in range(N_SITES):
            if vals[i] == 1.0:
                site_idx = i
                break
        if site_idx < 0:
            continue
        site_name = SITE_WHITELIST[site_idx]

        sex = int(vals[19])   # 0=Male, 1=Female
        count = int(vals[24])

        vec = [
            vals[20] / INCOME_MAX,
            vals[21] / RURAL_MAX,
            vals[22] / AGE_MAX,
            vals[23] / YEAR_MAX,
        ]

        best_id = None
        best_d = None
        for cid, c in centroids:
            d = manhattan(vec, c)
            if best_d is None or d < best_d:
                best_d = d
                best_id = cid

        sys.stdout.write("{}\t{}\t{}\t{}\n".format(best_id, sex, site_name, count))


if __name__ == "__main__":
    try:
        main()
    except BrokenPipeError:
        devnull = os.open(os.devnull, os.O_WRONLY)
        os.dup2(devnull, sys.stdout.fileno())
        sys.exit(0)