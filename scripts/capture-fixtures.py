#!/usr/bin/python3
"""Captures raw replies from the local network to use as test fixtures.

Read-only. It sends only what the app sends: one multicast DNS question per service
type, one UPnP search, one GET per advertised description and web front page, the
router's read-only status questions, and a name lookup to the router per address.

Usage: /usr/bin/python3 scripts/capture-fixtures.py <raw-output-folder> [scan.json]
Run it with Apple's Python from a terminal: macOS blocks other Pythons from the local network.
"""
import json
import os
import re
import socket
import ssl
import struct
import subprocess
import sys
import time
import urllib.error
import urllib.request

OUT = sys.argv[1]
SCAN = sys.argv[2] if len(sys.argv) > 2 else None
LIMIT = 64 * 1024


def save(relative, data):
    path = os.path.join(OUT, relative)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "wb") as handle:
        handle.write(data)


def run(*command):
    return subprocess.run(command, capture_output=True).stdout


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None


OPENER = urllib.request.build_opener(NoRedirect, urllib.request.HTTPSHandler(context=ssl._create_unverified_context()))


def fetch(url, data=None, headers=None):
    """Returns (status, header text, body) with the body capped; never follows a redirect."""
    request = urllib.request.Request(url, data=data, headers=headers or {})
    try:
        with OPENER.open(request, timeout=3) as response:
            return response.status, str(response.headers), response.read(LIMIT)
    except urllib.error.HTTPError as error:
        return error.code, str(error.headers), error.read(LIMIT)
    except Exception as error:  # a device that will not answer is not a failure of the capture
        return 0, "", repr(error).encode()


def question(name, record_type, identifier=0):
    message = struct.pack(">HHHHHH", identifier, 0x0100 if identifier else 0, 1, 0, 0, 0)
    for label in name.split("."):
        message += bytes([len(label)]) + label.encode()
    return message + b"\0" + struct.pack(">HH", record_type, 1)


def read_name(message, offset):
    labels, jumps, after = [], 0, None
    while offset < len(message):
        length = message[offset]
        if length == 0:
            offset += 1
            break
        if length & 0xC0 == 0xC0:
            if after is None:
                after = offset + 2
            offset = ((length & 0x3F) << 8) | message[offset + 1]
            jumps += 1
            if jumps > 16:
                break
            continue
        labels.append(message[offset + 1:offset + 1 + length].decode("utf-8", "replace"))
        offset += 1 + length
    return ".".join(labels), (after if after is not None else offset)


def pointer_targets(message, wanted):
    found = set()
    try:
        counts = struct.unpack(">HHHH", message[4:12])
        offset = 12
        for _ in range(counts[0]):
            _, offset = read_name(message, offset)
            offset += 4
        for _ in range(sum(counts[1:])):
            name, offset = read_name(message, offset)
            record_type, _, _, length = struct.unpack(">HHIH", message[offset:offset + 10])
            offset += 10
            if record_type == 12 and name.lower() == wanted:
                found.add(read_name(message, offset)[0])
            offset += length
    except (struct.error, IndexError):
        pass
    return found


# --- where this Mac sits
route = run("/sbin/route", "-n", "get", "default").decode()
gateway = re.search(r"gateway: (\S+)", route).group(1)
interface = re.search(r"interface: (\S+)", route).group(1)
own = run("/usr/sbin/ipconfig", "getifaddr", interface).decode().strip()

# --- neighbour table, as text
neighbours = run("/usr/sbin/arp", "-an")
save("neighbours.txt", neighbours)
addresses = re.findall(rb"\((\d+\.\d+\.\d+\.\d+)\) at [0-9a-f]", neighbours)
addresses = [a.decode() for a in addresses if not a.startswith((b"224.", b"239."))]

# --- multicast DNS, spoken directly
mdns = socket.socket(socket.AF_INET, socket.SOCK_DGRAM, socket.IPPROTO_UDP)
mdns.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
mdns.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEPORT, 1)
mdns.bind(("", 5353))
mdns.setsockopt(socket.IPPROTO_IP, socket.IP_ADD_MEMBERSHIP, socket.inet_aton("224.0.0.251") + socket.inet_aton(own))
mdns.setsockopt(socket.IPPROTO_IP, socket.IP_MULTICAST_IF, socket.inet_aton(own))
mdns.settimeout(0.25)
GROUP = ("224.0.0.251", 5353)
packets = []


def listen(sock, seconds, sink):
    end = time.time() + seconds
    while time.time() < end:
        try:
            data, sender = sock.recvfrom(9000)
        except socket.timeout:
            continue
        sink.append((sender[0], data))


mdns.sendto(question("_services._dns-sd._udp.local", 12), GROUP)
listen(mdns, 4, packets)
types = set()
for _, data in packets:
    types |= {t for t in pointer_targets(data, "_services._dns-sd._udp.local") if t.startswith("_")}
for service in sorted(types):
    mdns.sendto(question(service, 12), GROUP)
    time.sleep(0.05)
listen(mdns, 6, packets)
answers = [(sender, data) for sender, data in packets if len(data) > 12 and data[2] & 0x80]
for index, (sender, data) in enumerate(answers):
    save(f"bonjour/{index:03d}-{sender}.hex", data.hex().encode())

# --- UPnP search and descriptions
ssdp = socket.socket(socket.AF_INET, socket.SOCK_DGRAM, socket.IPPROTO_UDP)
ssdp.setsockopt(socket.IPPROTO_IP, socket.IP_MULTICAST_IF, socket.inet_aton(own))
ssdp.settimeout(0.25)
ssdp.sendto(b'M-SEARCH * HTTP/1.1\r\nHOST: 239.255.255.250:1900\r\nMAN: "ssdp:discover"\r\nMX: 2\r\nST: ssdp:all\r\n\r\n',
            ("239.255.255.250", 1900))
replies = []
listen(ssdp, 4, replies)
seen, router = set(), None
for sender, data in replies:
    location = re.search(rb"(?im)^location:\s*(\S+)", data)
    key = (sender, location.group(1) if location else None)
    if key in seen or len(seen) >= 14:
        continue
    seen.add(key)
    index = len(seen)
    save(f"upnp/{index:02d}-{sender}-reply.txt", data)
    if location:
        url = location.group(1).decode()
        _, _, body = fetch(url)
        save(f"upnp/{index:02d}-{sender}-description.xml", body)
        service = re.search(
            rb"<serviceType>(urn:schemas-upnp-org:service:WAN(?:IP|PPP)Connection:\d)</serviceType>.*?<controlURL>([^<]+)</controlURL>",
            body, re.S)
        if service and router is None:
            router = (urllib.request.urljoin(url, service.group(2).decode()), service.group(1).decode())

# --- the router's read-only answers
if router:
    control, service = router

    def ask(action, arguments=""):
        body = ('<?xml version="1.0"?><s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" '
                's:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/"><s:Body>'
                f'<u:{action} xmlns:u="{service}">{arguments}</u:{action}></s:Body></s:Envelope>').encode()
        return fetch(control, body, {"Content-Type": 'text/xml; charset="utf-8"', "SOAPAction": f'"{service}#{action}"'})[2]

    save("router/status.xml", ask("GetStatusInfo"))
    save("router/port-list.xml", ask("GetGenericPortMappingEntry", "<NewPortMappingIndex>0</NewPortMappingIndex>"))

# --- web front pages, for the devices the exploration found a web server on
if SCAN:
    web = {80: "http", 8080: "http", 8008: "http", 8888: "http", 5000: "http", 9000: "http",
           49152: "http", 49153: "http", 443: "https", 8443: "https"}
    count = 0
    for host in json.load(open(SCAN)):
        for port in host.get("open", []):
            if port in web and count < 16:
                status, headers, body = fetch(f"{web[port]}://{host['ip']}:{port}/")
                save(f"web/{host['ip']}-{port}.txt", f"HTTP/1.1 {status}\r\n{headers}\r\n".encode() + body[:8192])
                count += 1

# --- the names the router holds for each address
dns = socket.socket(socket.AF_INET, socket.SOCK_DGRAM, socket.IPPROTO_UDP)
dns.settimeout(0.25)
wanted = {}
for index, address in enumerate(addresses, start=1):
    reverse = ".".join(reversed(address.split("."))) + ".in-addr.arpa"
    wanted[index] = address
    dns.sendto(question(reverse, 12, index), (gateway, 53))
    time.sleep(0.02)
named = []
listen(dns, 2, named)
for _, data in named:
    identifier = struct.unpack(">H", data[:2])[0]
    if identifier in wanted:
        save(f"names/{wanted[identifier]}.hex", data.hex().encode())

print(f"neighbours {len(addresses)}, bonjour answers {len(answers)} ({len(types)} types), "
      f"upnp replies {len(seen)}, router {'yes' if router else 'no'}, names {len(named)}")
