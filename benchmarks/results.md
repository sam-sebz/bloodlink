# Benchmark results

Blood units: 299,792 | PostgreSQL 16.15 (Ubuntu 16.15-0ubuntu0.24.04.1) | median of 7 runs of EXPLAIN ANALYZE

| Query | Before (ms) | After (ms) | Speed-up |
|---|---:|---:|---:|
| Q1 find compatible units for a request (A+ RBC) | 18.95 | 0.09 | 210.6x |
| Q2 donor's last donation (eligibility check) | 6.96 | 0.05 | 142.0x |
| Q3 O- donors in Chennai (emergency outreach) | 3.89 | 0.39 | 9.9x |

## Plans

### Q1 find compatible units for a request (A+ RBC): before
```
Limit  (cost=6733.79..6734.25 rows=4 width=16) (actual time=17.511..18.913 rows=4 loops=1)
  Buffers: shared hit=3396
  ->  Gather Merge  (cost=6733.79..6876.60 rows=1224 width=16) (actual time=17.510..18.911 rows=4 loops=1)
        Workers Planned: 2
        Workers Launched: 2
        Buffers: shared hit=3396
        ->  Sort  (cost=5733.76..5735.29 rows=612 width=16) (actual time=14.097..14.099 rows=3 loops=3)
              Sort Key: u.expires_at
              Sort Method: top-N heapsort  Memory: 25kB
              Buffers: shared hit=3396
              Worker 0:  Sort Method: top-N heapsort  Memory: 25kB
              Worker 1:  Sort Method: top-N heapsort  Memory: 25kB
              ->  Hash Join  (cost=1.39..5724.58 rows=612 width=16) (actual time=0.060..12.553 rows=1566 loops=3)
                    Hash Cond: ((u.blood_group)::text = (c.donor_group)::text)
                    Buffers: shared hit=3322
                    ->  Parallel Seq Scan on blood_units u  (cost=0.00..5717.27 rows=1537 width=19) (actual time=0.008..12.132 rows=2895 loops=3)
                          Filter: (((status)::text = 'AVAILABLE'::text) AND ((component)::text = 'RBC'::text) AND (expires_at > now()))
                          Rows Removed by Filter: 97035
                          Buffers: shared hit=3219
                    ->  Hash  (cost=1.34..1.34 rows=4 width=3) (actual time=0.009..0.009 rows=4 loops=3)
                          Buckets: 1024  Batches: 1  Memory Usage: 9kB
                          Buffers: shared hit=3
                          ->  Seq Scan on compatibility c  (cost=0.00..1.34 rows=4 width=3) (actual time=0.004..0.006 rows=4 loops=3)
                                Filter: ((recipient_group)::text = 'A+'::text)
                                Rows Removed by Filter: 23
                                Buffers: shared hit=3
Planning:
  Buffers: shared hit=242
Planning Time: 0.569 ms
Execution Time: 18.951 ms
```
### Q1 find compatible units for a request (A+ RBC): after
```
Limit  (cost=0.42..24.83 rows=4 width=16) (actual time=0.032..0.053 rows=4 loops=1)
  Buffers: shared hit=11
  ->  Nested Loop  (cost=0.42..9013.09 rows=1477 width=16) (actual time=0.032..0.052 rows=4 loops=1)
        Join Filter: ((c.donor_group)::text = (u.blood_group)::text)
        Rows Removed by Join Filter: 16
        Buffers: shared hit=11
        ->  Index Scan using idx_units_available on blood_units u  (cost=0.42..8803.51 rows=3692 width=19) (actual time=0.017..0.038 rows=7 loops=1)
              Index Cond: (((component)::text = 'RBC'::text) AND (expires_at > now()))
              Buffers: shared hit=10
        ->  Materialize  (cost=0.00..1.36 rows=4 width=3) (actual time=0.001..0.001 rows=3 loops=7)
              Buffers: shared hit=1
              ->  Seq Scan on compatibility c  (cost=0.00..1.34 rows=4 width=3) (actual time=0.003..0.005 rows=4 loops=1)
                    Filter: ((recipient_group)::text = 'A+'::text)
                    Rows Removed by Filter: 23
                    Buffers: shared hit=1
Planning:
  Buffers: shared hit=265
Planning Time: 0.536 ms
Execution Time: 0.077 ms
```
### Q2 donor's last donation (eligibility check): before
```
Aggregate  (cost=2978.01..2978.02 rows=1 width=8) (actual time=6.980..6.981 rows=1 loops=1)
  Buffers: shared hit=1103
  ->  Seq Scan on donations  (cost=0.00..2978.00 rows=4 width=8) (actual time=3.092..6.972 rows=5 loops=1)
        Filter: (donor_id = 12345)
        Rows Removed by Filter: 149995
        Buffers: shared hit=1103
Planning:
  Buffers: shared hit=87
Planning Time: 0.248 ms
Execution Time: 7.019 ms
```
### Q2 donor's last donation (eligibility check): after
```
Result  (cost=5.44..5.45 rows=1 width=8) (actual time=0.025..0.025 rows=1 loops=1)
  Buffers: shared hit=4
  InitPlan 1 (returns $0)
    ->  Limit  (cost=0.42..5.44 rows=1 width=8) (actual time=0.023..0.024 rows=1 loops=1)
          Buffers: shared hit=4
          ->  Index Only Scan using idx_donations_donor on donations  (cost=0.42..20.50 rows=4 width=8) (actual time=0.023..0.023 rows=1 loops=1)
                Index Cond: ((donor_id = 12345) AND (donated_at IS NOT NULL))
                Heap Fetches: 1
                Buffers: shared hit=4
Planning:
  Buffers: shared hit=121
Planning Time: 0.252 ms
Execution Time: 0.049 ms
```
### Q3 O- donors in Chennai (emergency outreach): before
```
Seq Scan on donors  (cost=0.00..1276.00 rows=210 width=26) (actual time=0.018..3.828 rows=202 loops=1)
  Filter: (((blood_group)::text = 'O-'::text) AND ((city)::text = 'Chennai'::text))
  Rows Removed by Filter: 49798
  Buffers: shared hit=526
Planning:
  Buffers: shared hit=89
Planning Time: 0.181 ms
Execution Time: 3.858 ms
```
### Q3 O- donors in Chennai (emergency outreach): after
```
Bitmap Heap Scan on donors  (cost=6.39..402.40 rows=205 width=26) (actual time=0.036..0.329 rows=202 loops=1)
  Recheck Cond: (((blood_group)::text = 'O-'::text) AND ((city)::text = 'Chennai'::text))
  Heap Blocks: exact=175
  Buffers: shared hit=177
  ->  Bitmap Index Scan on idx_donors_group_city  (cost=0.00..6.34 rows=205 width=0) (actual time=0.016..0.016 rows=202 loops=1)
        Index Cond: (((blood_group)::text = 'O-'::text) AND ((city)::text = 'Chennai'::text))
        Buffers: shared hit=2
Planning:
  Buffers: shared hit=113
Planning Time: 0.227 ms
Execution Time: 0.363 ms
```
