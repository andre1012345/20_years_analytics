#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
Job finale - MAPPER: RI-ASSEGNAZIONE ai cluster (Strada 1).

Legge /seer/clean (25 valori: 19 one-hot Site + Sex,Income,Rural,Age,Year + Count),
per ogni profilo:
  1. recupera il Site (dall'one-hot) e il Count
  2. ricostruisce il vettore a 5 dim normalizzato (come normalize.py)
  3. calcola la distanza di Manhattan dai 6 centroidi FINALI di K-Means
  4. assegna al centroide piu' vicino
ed emette:   cluster_id <TAB> site_name <TAB> count

Il reducer aggreghera' per cluster: somma dei Count (carico) e conteggio per Site.

I 6 centroidi finali sono quelli prodotti da K-Means (clusters-3-final), con gli
zeri omessi da Mahout gia' reintegrati. VL-0 e VL-4 (n=0, collassati) sono esclusi.
"""

import sys
import os

# --- Whitelist Site (stesso ordine del mapper originale) -> nome leggibile ---
SITE_WHITELIST = [
    "Oral Cavity and Pharynx", "Digestive System", "Respiratory System",
    "Bones and Joints", "Soft Tissue including Heart",
    "Skin excluding Basal and Squamous", "Breast", "Female Genital System",
    "Male Genital System", "Urinary System", "Eye and Orbit",
    "Brain and Other Nervous System", "Endocrine System", "Lymphoma",
    "Myeloma", "Leukemia", "Mesothelioma", "Kaposi Sarcoma", "Miscellaneous",
]
N_SITES = 19

# Massimi per la normalizzazione (identici a normalize.py)
INCOME_MAX = 15.0
RURAL_MAX = 4.0
AGE_MAX = 19.0
YEAR_MAX = 23.0

# --- Centroidi finali K-Means: (cluster_id, [sex, income, rural, age, year]) ---
# zeri omessi da Mahout reintegrati; VL-0 e VL-4 esclusi perche' vuoti (n=0)
CENTROIDS = [
    (1, [1.0, 0.309, 0.720, 0.633, 0.341]),
    (2, [1.0, 0.663, 0.103, 0.563, 0.371]),
    (3, [0.0, 0.562, 0.247, 0.592, 0.238]),
    (5, [0.0, 0.331, 0.717, 0.674, 0.588]),
    (6, [0.0, 0.650, 0.113, 0.511, 0.755]),
    (7, [1.0, 0.468, 0.441, 0.628, 0.827]),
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

        # Site dall'one-hot (indice della colonna a 1)
        site_idx = -1
        for i in range(N_SITES):
            if vals[i] == 1.0:
                site_idx = i
                break
        if site_idx < 0:
            continue
        site_name = SITE_WHITELIST[site_idx]

        count = int(vals[24])

        # Vettore 5-dim normalizzato (come normalize.py)
        vec = [
            vals[19],               # sex
            vals[20] / INCOME_MAX,  # income
            vals[21] / RURAL_MAX,   # rural
            vals[22] / AGE_MAX,     # age
            vals[23] / YEAR_MAX,    # year
        ]

        # Centroide piu' vicino (Manhattan)
        best_id = None
        best_d = None
        for cid, c in CENTROIDS:
            d = manhattan(vec, c)
            if best_d is None or d < best_d:
                best_d = d
                best_id = cid

        # key = cluster_id ; value = site_name <TAB> count
        sys.stdout.write("{}\t{}\t{}\n".format(best_id, site_name, count))


if __name__ == "__main__":
    try:
        main()
    except BrokenPipeError:
        devnull = os.open(os.devnull, os.O_WRONLY)
        os.dup2(devnull, sys.stdout.fileno())
        sys.exit(0)
