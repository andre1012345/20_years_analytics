#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
Stima della distribuzione delle distanze di MANHATTAN tra i vettori,
per scegliere in modo ragionato le soglie t1 / t2 di Canopy.

Legge da stdin i vettori-testo (24 valori normalizzati per riga, come in
/seer/vectors-text), ne tiene un campione casuale in memoria, calcola le
distanze di Manhattan su un numero di coppie casuali, e stampa i percentili.

USO (in locale, su un campione dei part files gia' scaricati, oppure via cat):
    hadoop dfs -cat /seer/vectors-text/part-00000 | python3 canopy_distance_probe.py
oppure con piu' file:
    cat vectors_sample.txt | python3 canopy_distance_probe.py

Parametri (variabili d'ambiente opzionali):
    SAMPLE_N   quanti vettori tenere in memoria      (default 4000)
    PAIRS_N    quante coppie casuali misurare         (default 200000)
    SEED       seme random per riproducibilita'       (default 42)

Come leggere l'output:
    - t2 (raggio interno) ~ intorno ai percentili BASSI (p5-p25): distanza
      sotto cui due profili sono "quasi lo stesso cluster".
    - t1 (raggio esterno) ~ intorno alla MEDIANA o poco sopra (p40-p60).
    Regola pratica: t2 < t1, con t1 circa 1.5-2x t2.
"""

import sys
import os
import random


def manhattan(a, b):
    s = 0.0
    for i in range(len(a)):
        d = a[i] - b[i]
        s += d if d >= 0 else -d
    return s


def main():
    sample_n = int(os.environ.get("SAMPLE_N", "4000"))
    pairs_n = int(os.environ.get("PAIRS_N", "200000"))
    seed = int(os.environ.get("SEED", "42"))
    random.seed(seed)

    # Reservoir sampling: tiene SAMPLE_N vettori senza caricare tutto in RAM
    reservoir = []
    n_seen = 0
    for line in sys.stdin:
        line = line.strip()
        if not line:
            continue
        try:
            vec = [float(x) for x in line.split()]
        except ValueError:
            continue
        n_seen += 1
        if len(reservoir) < sample_n:
            reservoir.append(vec)
        else:
            j = random.randint(0, n_seen - 1)
            if j < sample_n:
                reservoir[j] = vec

    m = len(reservoir)
    if m < 2:
        sys.stderr.write("Campione troppo piccolo: {} vettori\n".format(m))
        sys.exit(1)

    # Distanze su coppie casuali
    dists = []
    for _ in range(pairs_n):
        i = random.randint(0, m - 1)
        j = random.randint(0, m - 1)
        if i == j:
            continue
        dists.append(manhattan(reservoir[i], reservoir[j]))

    dists.sort()
    n = len(dists)

    def pct(p):
        idx = int(p / 100.0 * (n - 1))
        return dists[idx]

    mean = sum(dists) / n

    print("=" * 52)
    print(" DISTRIBUZIONE DISTANZE DI MANHATTAN")
    print("=" * 52)
    print(" vettori nel campione : {}".format(m))
    print(" righe totali lette   : {}".format(n_seen))
    print(" coppie misurate      : {}".format(n))
    print("-" * 52)
    print(" min      : {:.4f}".format(dists[0]))
    print(" p5       : {:.4f}".format(pct(5)))
    print(" p10      : {:.4f}".format(pct(10)))
    print(" p25      : {:.4f}".format(pct(25)))
    print(" mediana  : {:.4f}".format(pct(50)))
    print(" media    : {:.4f}".format(mean))
    print(" p75      : {:.4f}".format(pct(75)))
    print(" p90      : {:.4f}".format(pct(90)))
    print(" max      : {:.4f}".format(dists[-1]))
    print("-" * 52)
    print(" SUGGERIMENTO soglie Canopy (punto di partenza):")
    print("   t2 (interno) ~ {:.3f}   (intorno a p10-p25)".format(pct(15)))
    print("   t1 (esterno) ~ {:.3f}   (intorno alla mediana)".format(pct(50)))
    print("=" * 52)


if __name__ == "__main__":
    try:
        main()
    except BrokenPipeError:
        devnull = os.open(os.devnull, os.O_WRONLY)
        os.dup2(devnull, sys.stdout.fileno())
        sys.exit(0)
