#!/usr/bin/env python3
"""Turns the IEEE registry (oui.csv) into the table the app ships with.

The registry is the public list of 24-bit hardware address prefixes (MA-L) and who each is assigned to:
https://standards-oui.ieee.org/oui/oui.csv

Usage: build-makers.py <oui.csv> <makers.tsv>

The first line of the table says where it came from and when. It has no tab, so the app skips it.
"""
import csv
import datetime
import sys

source, target = sys.argv[1], sys.argv[2]
rows = {}
with open(source, newline="", encoding="utf-8") as handle:
    for row in csv.DictReader(handle):
        assignment = row.get("Assignment", "").strip().lower()
        name = " ".join(row.get("Organization Name", "").split())
        if len(assignment) == 6 and name:
            prefix = ":".join(assignment[i:i + 2] for i in (0, 2, 4))
            rows[prefix] = name
with open(target, "w", encoding="utf-8") as handle:
    handle.write(f"# IEEE MA-L registry (standards-oui.ieee.org/oui/oui.csv), built {datetime.date.today().isoformat()}, {len(rows)} prefixes\n")
    for prefix in sorted(rows):
        handle.write(f"{prefix}\t{rows[prefix]}\n")
print(f"{len(rows)} prefixes written to {target}")
