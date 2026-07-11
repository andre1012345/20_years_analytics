# Esperimento A - Clustering demografico completo

## Vettore di clustering (5 dim)
sex, income, rural, age, year  (normalizzati 0-1, sito e count esclusi)

## Pipeline
raw.csv (24.579.450 righe)
  -> mapper.py (filtro 19 sistemi + no aggregati + no Count=0 + no Unknown)
  -> /seer/clean (608.747 profili, 25 col con sito+count)
  -> normalize.py (5 dim normalizzate)
  -> /seer/vectors-text -> InputDriver -> /seer/vectors-seq

## Clustering
- Distanza: Manhattan
- Canopy: t1=1.8, t2=1.0 -> 8 canopy
- K-Means: -x 6, convergenza reale in 3 iterazioni
- Risultato: 6 cluster con punti (VL-0, VL-4 collassati a n=0)

## Riaggancio
assign_mapper.py + aggregate_reducer.py -> /seer/profiles

## Finding principale
I cluster si separano PRIMARIAMENTE per sesso:
- cluster femminili (1,2,7): Breast ~29-33%
- cluster maschili (3,5,6): Male Genital/prostata ~24-29%
Le altre dimensioni (età, reddito, ruralità) differenziano poco.
Cluster con carico maggiore: VL-2 (donne urbane ricche), 6.2M casi.
