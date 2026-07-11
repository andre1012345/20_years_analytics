#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
Job 2 (variante B2) - MAPPER: NORMALIZZAZIONE a 4 dimensioni.

Legge /seer/clean (25 valori: 19 one-hot Site + Sex,Income,Rural,Age,Year + Count)
ed emette il VETTORE per il clustering: 4 valori normalizzati in [0,1]
    Income, Rural, Age, Year
cioe' SOLO le dimensioni socio-geografico-temporali (il CONTESTO).

B2: rispetto alla Strada A si esclude dal vettore ANCHE il Sesso. Motivo: nel
clustering completo il sesso dominava la separazione (mammella vs prostata),
mascherando i pattern socioeconomici piu' fini. Escludendolo, i cluster
raggruppano CONTESTI di popolazione a prescindere dal genere.

Sesso, Site e Count restano in /seer/clean (fonte di verita') e vengono
RIAGGANCIATI dopo il clustering, per rispondere a domande di arricchimento:
    - composizione per SESSO di ogni cluster  -> "e' un problema di genere?"
    - tumori dominanti (dal Site)
    - casi totali (dal Count)                 -> carico epidemiologico

Normalizzazione min-max con massimi noti:
    Income (0-15)/15   Rural (0-4)/4   Age (0-19)/19   Year (0-23)/23
"""

import sys
import os

INCOME_MAX = 15.0
RURAL_MAX = 4.0
AGE_MAX = 19.0
YEAR_MAX = 23.0

N_FIELDS_IN = 25    # 19 one-hot + sex + income + rural + age + year + count


def fmt(x):
    if x == int(x):
        return str(int(x))
    return "{:.6f}".format(x).rstrip("0").rstrip(".")


def main():
    for line in sys.stdin:
        line = line.rstrip("\n").rstrip("\r")
        if not line:
            continue
        parts = line.split()
        if len(parts) != N_FIELDS_IN:
            continue
        try:
            vals = [float(v) for v in parts]
        except ValueError:
            continue

        # Esclusi: one-hot Site (0..18), Sex (19), Count (24).
        income = vals[20] / INCOME_MAX
        rural = vals[21] / RURAL_MAX
        age = vals[22] / AGE_MAX
        year = vals[23] / YEAR_MAX

        out_vec = [income, rural, age, year]  # 4 valori
        sys.stdout.write(" ".join(fmt(v) for v in out_vec) + "\n")


if __name__ == "__main__":
    try:
        main()
    except BrokenPipeError:
        devnull = os.open(os.devnull, os.O_WRONLY)
        os.dup2(devnull, sys.stdout.fileno())
        sys.exit(0)
