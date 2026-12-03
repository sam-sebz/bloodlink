"""Simulation (not real hospital data): how many red-cell units expire unused under two issue policies.
- random: staff pick any compatible unit on the shelf (common manual practice)
- fefo:   first-expiring, first-out, as sp_allocate_request does
Same random supply and demand for both policies; 365 days; RBC shelf life 42 days. Averaged over 20 seeds."""
import random, statistics

DAYS, SHELF, SUPPLY_MEAN, DEMAND_MEAN, SEEDS = 365, 42, 20, 19, 20

def poisson(rng, lam):
    # Knuth's method; fine for small lambda
    L, k, p = 2.718281828459045 ** -lam, 0, 1.0
    while True:
        p *= rng.random()
        if p <= L: return k
        k += 1

def run(policy, seed):
    rng_flow, rng_pick = random.Random(seed), random.Random(seed + 1000)
    shelf, expired, issued, short = [], 0, 0, 0       # shelf holds expiry day of each unit
    for day in range(DAYS):
        shelf += [day + SHELF] * poisson(rng_flow, SUPPLY_MEAN)
        before = len(shelf); shelf = [e for e in shelf if e > day]; expired += before - len(shelf)
        for _ in range(poisson(rng_flow, DEMAND_MEAN)):
            if not shelf: short += 1; continue
            i = min(range(len(shelf)), key=shelf.__getitem__) if policy == "fefo" else rng_pick.randrange(len(shelf))
            shelf.pop(i); issued += 1
    return expired, issued, short

for policy in ("random", "fefo"):
    res = [run(policy, s) for s in range(SEEDS)]
    exp = statistics.mean(r[0] for r in res); iss = statistics.mean(r[1] for r in res); sh = statistics.mean(r[2] for r in res)
    print(f"{policy:6s}: expired {exp:7.1f} units/year | issued {iss:7.1f} | shortages {sh:5.1f} | wastage {100*exp/(exp+iss):.1f}%")
