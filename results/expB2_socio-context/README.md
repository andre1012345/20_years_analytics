# Esperimento B2 - Clustering socio-contestuale (sesso escluso)

## Vettore (4 dim): income, rural, age, year  (sesso, sito, count esclusi)
## Clustering: Manhattan, Canopy t1=1.3 t2=0.75, K-Means conv. 3 iter -> numero di cluster variabile (dipende dall'esecuzione di Canopy; vedi sezione Determinism nel README principale)
## Riaggancio: assign_mapper4 + aggregate_reducer4_final -> profili + genere + tumori

## FINDING
1. L'eta' struttura lo squilibrio di genere:
   - giovani (cluster 5, 20-24 anni): 62% femmine (tiroide/mammella precoce)
   - anziani (cluster 3, 75-79 anni): 54% maschi (prostata/polmone)
2. Carico concentrato: cluster 2 (anziani, grandi metropoli) = 7,4M casi
3. In ogni cluster il tumore dominante e' Breast (F) / Male Genital (M).

## Confronto con A
A (sesso incluso) -> cluster = sesso.
B2 (sesso escluso) -> cluster = contesto socio-anagrafico; genere modulato dall'eta'.
