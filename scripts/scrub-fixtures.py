#!/usr/bin/env python3
"""Copies a raw capture into Fixtures/ with private details removed.

Every replacement keeps the same length, so binary DNS messages stay well formed.
- People's names (listed in private-terms.txt) become "Sam" padded with "x".
- Hardware addresses keep their first three octets (the maker); the rest is replaced by a stable hash.
- Long hexadecimal runs and UUIDs are replaced by a stable hash.
- Serial numbers in UPnP descriptions are zeroed.

Usage: scrub-fixtures.py <raw-folder> <Fixtures-folder> <private-terms.txt>
"""
import hashlib
import os
import re
import shutil
import subprocess
import sys

RAW, OUT, TERMS = sys.argv[1], sys.argv[2], sys.argv[3]
terms = [line.strip() for line in open(TERMS, encoding="utf-8") if line.strip()]
HEX = b"0123456789abcdef"


def hashed(original, count):
    digest = hashlib.sha256(b"network-map-fixture" + original.lower()).hexdigest().encode()
    out = (digest * (count // len(digest) + 1))[:count]
    return out.upper() if re.search(rb"[A-F]", original) else out


def scrub_name(match):
    found = match.group(0)
    filler = (b"Sam" + b"x" * len(found))[:len(found)]
    return filler if found[:1].isupper() else filler.lower()


def scrub_address(match):
    parts = re.split(rb"([:-])", match.group(0))  # octet, separator, octet, ...
    tail = hashed(match.group(0), 6)
    for position, index in enumerate((6, 8, 10)):
        parts[index] = tail[position * 2:position * 2 + len(parts[index])]
    return b"".join(parts)


def scrub_run(match):
    found = match.group(0)
    if len(found) == 12:
        return found[:6] + hashed(found, 6)
    return hashed(found, len(found))


def scrub_uuid(match):
    found = match.group(0)
    replacement = iter(hashed(found, 32))
    return bytes(next(replacement) if byte in HEX + b"ABCDEF" else byte for byte in found)


def known_addresses():
    """Hardware addresses in the raw capture and on this Mac, as 6 raw bytes each."""
    text = open(os.path.join(RAW, "neighbours.txt"), "rb").read()
    text += subprocess.run(["/sbin/ifconfig"], capture_output=True).stdout
    found = set()
    for match in re.findall(rb"(?:at|ether) ((?:[0-9a-f]{1,2}:){5}[0-9a-f]{1,2})", text):
        found.add(bytes(int(octet, 16) for octet in match.split(b":")))
    return found


ADDRESSES = known_addresses()


def scrub(data):
    for term in terms:
        data = re.sub(re.escape(term.encode()), scrub_name, data, flags=re.I)
    data = re.sub(rb"(?<![0-9A-Fa-f:-])(?:[0-9A-Fa-f]{1,2}[:-]){5}[0-9A-Fa-f]{1,2}(?![0-9A-Fa-f:-])", scrub_address, data)
    data = re.sub(rb"[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}", scrub_uuid, data)
    data = re.sub(rb"(?<![0-9A-Fa-f])[0-9A-Fa-f]{12,}(?![0-9A-Fa-f])", scrub_run, data)
    data = re.sub(rb"(<serialNumber>)([^<]*)(</serialNumber>)", lambda m: m.group(1) + b"0" * len(m.group(2)) + m.group(3), data)
    for address in ADDRESSES:  # addresses carried as raw bytes, plain or folded into an IPv6 address
        tail = bytes.fromhex(hashed(address.hex().encode(), 6).decode())
        data = data.replace(address, address[:3] + tail)
        folded = bytes([address[0] ^ 2]) + address[1:3] + b"\xff\xfe"
        data = data.replace(folded + address[3:], folded + tail)
    return data


def leaks(data):
    problems = [term for term in terms if re.search(re.escape(term.encode()), data, re.I)]
    for address in ADDRESSES:
        text = ":".join(f"{byte:02x}" for byte in address).encode()
        short = ":".join(f"{byte:x}" for byte in address).encode()
        if address in data or text in data.lower() or short in data.lower() or address.hex().encode() in data.lower():
            problems.append("a full hardware address")
    return problems


shutil.rmtree(OUT, ignore_errors=True)
count, bad = 0, []
for folder, _, files in os.walk(RAW):
    for name in sorted(files):
        source = os.path.join(folder, name)
        relative = os.path.relpath(source, RAW)
        data = open(source, "rb").read()
        wire = name.endswith(".hex")
        clean = scrub(bytes.fromhex(data.decode()) if wire else data)
        if leaks(clean):
            bad.append((relative, leaks(clean)))
        target = os.path.join(OUT, relative)
        os.makedirs(os.path.dirname(target), exist_ok=True)
        with open(target, "wb") as handle:
            handle.write(clean.hex().encode() if wire else clean)
        count += 1
print(f"{count} files scrubbed into {OUT}; {len(bad)} still leak")
for relative, problems in bad:
    print("  LEAK", relative, sorted(set(problems)))
sys.exit(1 if bad else 0)
