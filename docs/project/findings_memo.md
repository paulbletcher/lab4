### Specialty Activity — Factor 4 vs Factor 12

The Specialty Activity query demonstrated a change in PostgreSQL's execution strategy as dataset size increased.

At factor 4, PostgreSQL used sequential scans, a Left Hash Join, one disk-backed external merge sort and sorted aggregation.

At factor 12, PostgreSQL introduced parallel processing with two workers and a Gather Merge operation. The encounter scan and hash join were distributed across three participating processes, while final aggregation remained serial.

The main observations were:

1. PostgreSQL changed its execution strategy as the dataset grew.
2. Sorting remained a significant performance operation and continued to spill to temporary storage.
3. The combined reported sort space increased from 26,104 kB to 78,328 kB.
4. The estimated number of reporting groups remained 315,360, while the actual number remained 864.
5. Input volume increased threefold, while instrumented execution time increased approximately 4.22 times.

The findings show that parallel query execution does not automatically guarantee proportional performance improvements as data volume increases.

Further investigation is required before determining whether the parallel strategy is beneficial compared with alternative execution strategies at the same dataset size.

No query or database optimization was performed during this analysis.
