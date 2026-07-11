#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
Job 2 - MAPPER (map-only) per Hadoop Streaming: NORMALIZZAZIONE (Strada A).

Legge da stdin l'output del Job 1 (/seer/clean): 25 valori per riga
    [0..18] one-hot Site (19)   [19] Sex   [20] Income   [21] Rural
    [22] Age   [23] Year   [24] Count
ed emette il VETTORE per il clustering: 5 valori normalizzati in [0,1]
    Sex, Income, Rural, Age, Year
cioe' SOLO le dimensioni demografico-geografico-temporali.

STRADA A: il Site (one-hot) e il Count vengono ESCLUSI dal vettore. Motivo:
i cluster devono raggruppare TIPI di popolazione (il "chi"), non il tipo di
tumore ne' la frequenza. Con 19 dimensioni one-hot il Site dominava la
distanza di Manhattan (+2.0 fisso tra siti diversi) e deformava lo spazio,
producendo cluster indistinti. Escludendolo, lo spazio e' omogeneo (5 dim,
tutte in [0,1]) e i profili demografici emergono puliti.

Site e Count restano in /seer/clean (fonte di verita' intatta) e verranno
RIAGGANCIATI ai cluster in un job successivo, per caratterizzare ogni profilo:
    - quali tumori lo compongono (dal Site)
    - quanti casi concentra    (dal Count = carico epidemiologico)

Normalizzazione min-max con MASSIMI NOTI a priori:
    - Sex          : gia' in {0,1}          -> invariato
    - Income (0-15): / 15
    - Rural  (0-4) : /  4
    - Age    (0-19): / 19
    - Year   (0-23): / 23
"""

import sys
import os

# Massimi noti delle feature ordinali (per la normalizzazione min-max)
INCOME_MAX = 15.0   # livelli 0..15
RURAL_MAX = 4.0     # livelli 0..4  (schema FINE a 5 livelli)
AGE_MAX = 19.0      # livelli 0..19
YEAR_MAX = 23.0     # 2000->0 ... 2023->23

N_SITES = 19        # colonne one-hot
N_FIELDS_IN = 25    # colonne attese in input (24 feature + count)


def fmt(x):
    """Formatta un numero: intero senza decimali, float arrotondato a 6 cifre."""
    if x == int(x):
        return str(int(x))
    return "{:.6f}".format(x).rstrip("0").rstrip(".")


def main():
    for line in sys.stdin:
        line = line.rstrip("\n").rstrip("\r")
        if not line:
            continue

        parts = line.split()
        if len(parts) != N_FIELDS_IN:   # riga malformata -> scarta
            continue

        try:
            vals = [float(v) for v in parts]
        except ValueError:
            continue

        # STRADA A: si scartano le 19 colonne one-hot del Site (vals[0:19])
        # e il Count (vals[24]). Restano solo le 5 dimensioni demografiche.
        sex = vals[19]                  # invariato (gia' in {0,1})
        income = vals[20] / INCOME_MAX
        rural = vals[21] / RURAL_MAX
        age = vals[22] / AGE_MAX
        year = vals[23] / YEAR_MAX

        out_vec = [sex, income, rural, age, year]  # 5 valori
        sys.stdout.write(" ".join(fmt(v) for v in out_vec) + "\n")


if __name__ == "__main__":
    try:
        main()
    except BrokenPipeError:
        devnull = os.open(os.devnull, os.O_WRONLY)
        os.dup2(devnull, sys.stdout.fileno())
        sys.exit(0)