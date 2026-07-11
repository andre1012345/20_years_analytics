#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
Job 1 - MAPPER (map-only) per Hadoop Streaming.

Legge raw.csv riga per riga da stdin, applica i filtri e codifica le feature,
ed emette su stdout un vettore di 25 numeri separati da spazio (una riga = un
punto), nel formato che il tool Mahout InputDriver sa convertire in
SequenceFile<Text, VectorWritable>.

Layout del vettore emesso (25 dimensioni, in quest'ordine):
  [0..18]  Site   -> one-hot sui 19 sistemi (whitelist)
  [19]     Sex    -> 0=Male, 1=Female
  [20]     Income -> ordinale 0..15 (reddito crescente)
  [21]     Rural  -> ordinale 0..4  (urbano -> rurale, schema FINE a 5 livelli)
  [22]     Age    -> ordinale 0..19 (eta' crescente)
  [23]     Year   -> ordinale 0..23 (2000->0 ... 2023->23)
  [24]     Count  -> numero di casi (feature grezza; la normalizzazione e' nel Job 2)

FILTRI (una riga sopravvive solo se li passa TUTTI):
  - Site nella whitelist dei 19 sistemi   (esclude foglie, contenitori intermedi, "All Sites")
  - Year != "2000-2023"                   (tiene i singoli anni)
  - Sex  != "Male and female"             (tiene Male / Female separati)
  - Income, Rural, Age validi             (esclude i valori Unknown/missing)
  - Rural in schema FINE                  (esclude anche i 2 livelli grossolani metro/nonmetro)
  - Count > 0                             (esclude le combinazioni mai avvenute)
"""

import os
import sys
import csv
import os

# ----------------------------------------------------------------------------
# Dizionari di lookup (piccoli, tenuti in memoria su ogni worker)
# ----------------------------------------------------------------------------

# Whitelist dei 19 sistemi di primo livello (nessuna sovrapposizione padre/figlio)
SITE_WHITELIST = [
    "Oral Cavity and Pharynx",
    "Digestive System",
    "Respiratory System",
    "Bones and Joints",
    "Soft Tissue including Heart",
    "Skin excluding Basal and Squamous",
    "Breast",
    "Female Genital System",
    "Male Genital System",
    "Urinary System",
    "Eye and Orbit",
    "Brain and Other Nervous System",
    "Endocrine System",
    "Lymphoma",
    "Myeloma",
    "Leukemia",
    "Mesothelioma",
    "Kaposi Sarcoma",
    "Miscellaneous",
]
SITE_INDEX = {name: i for i, name in enumerate(SITE_WHITELIST)}
N_SITES = len(SITE_WHITELIST)  # 19

# Income -> ordinale 0..15 (reddito crescente); l'Unknown NON e' in mappa -> filtrato
INCOME_ORDER = {
    "< $40,000": 0,
    "$40,000 - $44,999": 1,
    "$45,000 - $49,999": 2,
    "$50,000 - $54,999": 3,
    "$55,000 - $59,999": 4,
    "$60,000 - $64,999": 5,
    "$65,000 - $69,999": 6,
    "$70,000 - $74,999": 7,
    "$75,000 - $79,999": 8,
    "$80,000 - $84,999": 9,
    "$85,000 - $89,999": 10,
    "$90,000 - $94,999": 11,
    "$95,000 - $99,999": 12,
    "$100,000 - $109,999": 13,
    "$110,000 - $119,999": 14,
    "$120,000+": 15,
}

# Rural-Urban -> ordinale 0..4, schema FINE (urbano -> rurale).
# I 2 livelli grossolani ("Metropolitan Counties" / "Nonmetropolitan Counties")
# e i 2 Unknown NON sono in mappa -> vengono filtrati automaticamente.
RURAL_ORDER = {
    "Counties in metropolitan areas ge 1 million pop": 0,
    "Counties in metropolitan areas of 250,000 to 1 million pop": 1,
    "Counties in metropolitan areas of lt 250 thousand pop": 2,
    "Nonmetropolitan counties adjacent to a metropolitan area": 3,
    "Nonmetropolitan counties not adjacent to a metropolitan area": 4,
}

# Age -> ordinale 0..19 (eta' crescente); "Unknown" NON e' in mappa -> filtrato
AGE_ORDER = {
    "00 years": 0, "01-04 years": 1, "05-09 years": 2, "10-14 years": 3,
    "15-19 years": 4, "20-24 years": 5, "25-29 years": 6, "30-34 years": 7,
    "35-39 years": 8, "40-44 years": 9, "45-49 years": 10, "50-54 years": 11,
    "55-59 years": 12, "60-64 years": 13, "65-69 years": 14, "70-74 years": 15,
    "75-79 years": 16, "80-84 years": 17, "85-89 years": 18, "90+ years": 19,
}

# Sex -> binaria; "Male and female" NON e' in mappa -> filtrato
SEX_CODE = {"Male": 0, "Female": 1}

HEADER_FIRST_FIELD = "Site recode ICD-O-3/WHO 2008"


def parse_line(line):
    """
    Ritorna i 7 campi puliti di una riga CSV, oppure None se va scartata.
    Gestisce le virgolette e le virgole interne (es. "Large Intestine, NOS",
    "$110,000 - $119,999") tramite il modulo csv.
    Difensivo: se Hadoop Streaming antepone la chiave byte-offset ("12345\\t...")
    la rimuove; se la riga e' l'header, ritorna None.
    """
    line = line.rstrip("\n").rstrip("\r")
    if not line:
        return None

    # Rimuove un eventuale prefisso "offset\t" (alcune configurazioni di streaming)
    if "\t" in line:
        head, _sep, rest = line.partition("\t")
        if head.isdigit():
            line = rest

    try:
        row = next(csv.reader([line]))
    except Exception:
        return None

    if len(row) != 7:
        return None
    if row[0] == HEADER_FIRST_FIELD:  # salta l'header ovunque compaia
        return None
    return row


def main():
    out = sys.stdout
    for line in sys.stdin:
        row = parse_line(line)
        if row is None:
            continue

        site, year, income, rural, age, sex, count = row

        # ---------------- FILTRI (in AND) ----------------
        if site not in SITE_INDEX:      # Site fuori whitelist
            continue
        if year == "2000-2023":         # aggregato temporale
            continue
        if sex not in SEX_CODE:         # "Male and female" -> fuori
            continue
        if income not in INCOME_ORDER:  # Unknown reddito
            continue
        if rural not in RURAL_ORDER:    # Unknown area + 2 livelli grossolani
            continue
        if age not in AGE_ORDER:        # Unknown eta'
            continue

        try:
            c = int(count)
        except ValueError:
            continue
        if c <= 0:                      # combinazione mai avvenuta
            continue

        try:
            yr = int(year) - 2000       # 2000->0 ... 2023->23
        except ValueError:
            continue
        if yr < 0 or yr > 23:           # anno inatteso -> scarto per sicurezza
            continue

        # ---------------- CODIFICA ----------------
        onehot = [0] * N_SITES
        onehot[SITE_INDEX[site]] = 1

        features = onehot + [
            SEX_CODE[sex],
            INCOME_ORDER[income],
            RURAL_ORDER[rural],
            AGE_ORDER[age],
            yr,
            c,
        ]

        out.write(" ".join(str(v) for v in features) + "\n")


if __name__ == "__main__":
    try:
        main()
    except BrokenPipeError:
        # Il consumatore a valle (es. `| head`) ha chiuso la pipe mentre il
        # mapper stava ancora scrivendo. E' innocuo: reindirizzo stdout a
        # /dev/null cosi' il flush finale di Python non solleva un secondo
        # BrokenPipeError, ed esco pulito. Utile per non sporcare i log del
        # cluster con traceback spurii.
        devnull = os.open(os.devnull, os.O_WRONLY)
        os.dup2(devnull, sys.stdout.fileno())
        sys.exit(0)