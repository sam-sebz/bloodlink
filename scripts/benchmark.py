"""Measure query time before and after indexes with EXPLAIN ANALYZE (median of 7 runs).
Usage: python scripts/benchmark.py   (reads PG* environment variables, e.g. PGHOST, PGPORT, PGUSER, PGDATABASE)"""
import re, statistics, subprocess, pathlib

QUERIES = {
    "Q1 find compatible units for a request (A+ RBC)": "SELECT u.unit_id FROM bloodlink.blood_units u JOIN bloodlink.compatibility c ON c.donor_group = u.blood_group AND c.recipient_group = 'A+' WHERE u.status = 'AVAILABLE' AND u.component = 'RBC' AND u.expires_at > now() ORDER BY u.expires_at LIMIT 4",
    "Q2 donor's last donation (eligibility check)": "SELECT max(donated_at) FROM bloodlink.donations WHERE donor_id = 12345",
    "Q3 O- donors in Chennai (emergency outreach)": "SELECT donor_id, full_name, phone FROM bloodlink.donors WHERE blood_group = 'O-' AND city = 'Chennai'",
}
RUNS = 7

def psql(sql):
    return subprocess.run(["psql", "-X", "-q", "-At", "-c", sql], capture_output=True, text=True, check=True).stdout

def measure(sql):
    times, plan = [], ""
    for _ in range(RUNS):
        plan = psql("EXPLAIN (ANALYZE, BUFFERS) " + sql)
        times.append(float(re.search(r"Execution Time: ([\d.]+) ms", plan).group(1)))
    return statistics.median(times), plan

root = pathlib.Path(__file__).resolve().parent.parent
before = {name: measure(q) for name, q in QUERIES.items()}
psql((root / "sql" / "04_indexes.sql").read_text())
after = {name: measure(q) for name, q in QUERIES.items()}

rows = psql("SELECT count(*) FROM bloodlink.blood_units").strip()
lines = [f"# Benchmark results\n", f"Blood units: {int(rows):,} | PostgreSQL {psql('SHOW server_version').strip()} | median of {RUNS} runs of EXPLAIN ANALYZE\n",
         "| Query | Before (ms) | After (ms) | Speed-up |", "|---|---:|---:|---:|"]
for name in QUERIES:
    b, a = before[name][0], after[name][0]
    lines.append(f"| {name} | {b:.2f} | {a:.2f} | {b/a:.1f}x |")
lines.append("\n## Plans\n")
for name in QUERIES:
    lines += [f"### {name}: before", "```", before[name][1].strip(), "```", f"### {name}: after", "```", after[name][1].strip(), "```"]
(root / "benchmarks" / "results.md").write_text("\n".join(lines) + "\n")
print("\n".join(lines[:4 + len(QUERIES)]))
