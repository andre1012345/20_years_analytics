#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
Job finale B2 - MAPPER: ri-assegnazione ai cluster socio-contestuali (4 dim).

Legge /seer/clean (25 val), ricostruisce il vettore 4-dim normalizzato
[income, rural, age, year], lo assegna al centroide K-Means piu' vicino
(Manhattan), ed emette per l'arricchimento:
    cluster_id <TAB> sex <TAB> site_name <TAB> count

Il reducer aggreghera' per cluster: casi totali, composizione per SESSO
(-> "e' un problema di genere?"), tumori dominanti.

Centroidi finali K-Means B2 (clusters-2-final), tutti con n>0.
"""

import sys
import os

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

# Centroidi finali a 4 dim: (cluster_id, [income, rural, age, year])
CENTROIDS = [
    (0, [0.694, 0.696, 0.487, 0.587]),
    (1, [0.275, 0.837, 0.679, 0.717]),
    (2, [0.530, 0.091, 0.802, 0.645]),
    (3, [0.360, 0.615, 0.829, 0.225]),
    (4, [0.689, 0.103, 0.527, 0.257]),
    (5, [0.479, 0.199, 0.283, 0.704]),
    (6, [0.569, 0.416, 0.688, 0.892]),
    (7, [0.321, 0.756, 0.389, 0.226]),
]


def manhattan(a, b):
    return sum(abs(a[i] - b[i]) for i in range(len(a)))


def main():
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
        for cid, c in CENTROIDS:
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
