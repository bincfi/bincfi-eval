#!/usr/bin/env python3
# SPDX-License-Identifier: BSD-2-Clause
# bce cover: writes deterministic capture files for the tshark scenarios.  Usage: mkpcap.py OUTDIR
# mixed.pcap: Ethernet/ARP/IPv4/IPv6/VLAN, ICMP echo, a TCP session with an HTTP request and response, DNS query
# and response (with name compression), DHCP discover, NTP, syslog, SIP, a TLS ClientHello with SNI and ALPN,
# an SSH banner, IPv4 fragments, a TCP retransmission, SNMP get.  dns.pcap: 200 DNS queries (statistics).
import os, struct, sys

D = sys.argv[1]
T0 = 1767225600

def csum(b):
    if len(b) % 2: b += b"\0"
    s = sum(struct.unpack("!%dH" % (len(b) // 2), b)); s = (s >> 16) + (s & 0xFFFF); s += s >> 16
    return (~s) & 0xFFFF

def eth(dst, src, typ, payload, vlan=None):
    h = bytes.fromhex(dst.replace(":", "")) + bytes.fromhex(src.replace(":", ""))
    if vlan is not None: h += struct.pack("!HH", 0x8100, vlan)
    return h + struct.pack("!H", typ) + payload

def ip4(src, dst, proto, payload, ident=1, flags_frag=0x4000, ttl=64):
    h = struct.pack("!BBHHHBBH4s4s", 0x45, 0, 20 + len(payload), ident, flags_frag, ttl, proto, 0, bytes(map(int, src.split("."))), bytes(map(int, dst.split("."))))
    return h[:10] + struct.pack("!H", csum(h)) + h[12:] + payload

def ip6(src, dst, nh, payload):
    import ipaddress
    return struct.pack("!IHBB", 0x60000000, len(payload), nh, 64) + ipaddress.IPv6Address(src).packed + ipaddress.IPv6Address(dst).packed + payload

def udp(sp, dp, data): return struct.pack("!HHHH", sp, dp, 8 + len(data), 0) + data

def tcp(sp, dp, seq, ack, flags, data=b"", win=65535):
    off = 5 << 4
    return struct.pack("!HHIIBBHHH", sp, dp, seq, ack, off, flags, win, 0, 0) + data

def dns_name(n): return b"".join(bytes([len(p)]) + p.encode() for p in n.split(".")) + b"\0"

def dns_query(qid, name, qtype=1): return struct.pack("!HHHHHH", qid, 0x0100, 1, 0, 0, 0) + dns_name(name) + struct.pack("!HH", qtype, 1)

def dns_resp(qid, name):
    q = dns_name(name) + struct.pack("!HH", 1, 1)
    a1 = b"\xc0\x0c" + struct.pack("!HHIH", 1, 1, 300, 4) + bytes([93, 184, 216, 34])
    a2 = b"\xc0\x0c" + struct.pack("!HHIH", 28, 1, 300, 16) + bytes(range(16))
    a3 = b"\xc0\x0c" + struct.pack("!HHIH", 5, 1, 60, 6) + b"\x03www\xc0\x0c"
    return struct.pack("!HHHHHH", qid, 0x8180, 1, 3, 0, 0) + q + a1 + a2 + a3

def tls_client_hello():
    sni = b"bce.example.invalid"
    ext_sni = struct.pack("!HHHBH", 0, len(sni) + 5, len(sni) + 3, 0, len(sni)) + sni
    alpn = b"\x02h2\x08http/1.1"; ext_alpn = struct.pack("!HHH", 16, len(alpn) + 2, len(alpn)) + alpn
    ext_sv = struct.pack("!HHB", 43, 5, 4) + b"\x03\x04\x03\x03"
    ext_groups = struct.pack("!HHH", 10, 8, 6) + b"\x00\x1d\x00\x17\x00\x18"
    ext_sig = struct.pack("!HHH", 13, 8, 6) + b"\x04\x03\x08\x04\x04\x01"
    exts = ext_sni + ext_alpn + ext_sv + ext_groups + ext_sig
    ciphers = b"\x13\x01\x13\x02\x13\x03\xc0\x2b\xc0\x2f\x00\x9e"
    body = b"\x03\x03" + bytes(range(32)) + b"\x20" + bytes(range(32, 64)) + struct.pack("!H", len(ciphers)) + ciphers + b"\x01\x00" + struct.pack("!H", len(exts)) + exts
    hs = b"\x01" + struct.pack("!I", len(body))[1:] + body
    return b"\x16\x03\x01" + struct.pack("!H", len(hs)) + hs

def snmp_get():
    oid = b"\x06\x08\x2b\x06\x01\x02\x01\x01\x01\x00"; vb = b"\x30" + bytes([len(oid) + 2]) + oid + b"\x05\x00"; vbl = b"\x30" + bytes([len(vb)]) + vb
    pdu = b"\x02\x01\x01\x02\x01\x00\x02\x01\x00" + vbl; pdu = b"\xa0" + bytes([len(pdu)]) + pdu
    msg = b"\x02\x01\x01\x04\x06public" + pdu
    return b"\x30" + bytes([len(msg)]) + msg

M1, M2, BC = "02:00:00:00:00:01", "02:00:00:00:00:02", "ff:ff:ff:ff:ff:ff"
A, B = "192.168.1.10", "192.168.1.20"
pk = []
pk.append(eth(BC, M1, 0x0806, struct.pack("!HHBBH6s4s6s4s", 1, 0x0800, 6, 4, 1, bytes.fromhex("020000000001"), bytes([192, 168, 1, 10]), b"\0" * 6, bytes([192, 168, 1, 20]))))
pk.append(eth(M1, M2, 0x0806, struct.pack("!HHBBH6s4s6s4s", 1, 0x0800, 6, 4, 2, bytes.fromhex("020000000002"), bytes([192, 168, 1, 20]), bytes.fromhex("020000000001"), bytes([192, 168, 1, 10]))))
icmp = struct.pack("!BBHHH", 8, 0, 0, 0x1234, 1) + b"bce ping payload"; icmp = icmp[:2] + struct.pack("!H", csum(icmp)) + icmp[4:]
pk.append(eth(M2, M1, 0x0800, ip4(A, B, 1, icmp, 10)))
rep = b"\x00" + icmp[1:2] + b"\0\0" + icmp[4:]; rep = rep[:2] + struct.pack("!H", csum(rep)) + rep[4:]
pk.append(eth(M1, M2, 0x0800, ip4(B, A, 1, rep, 11)))
# TCP + HTTP
req = b"GET /index.html?q=bce HTTP/1.1\r\nHost: www.example.invalid\r\nUser-Agent: bce/1.0\r\nAccept: */*\r\nCookie: a=1\r\n\r\n"
body = b"<html><body><h1>bce</h1></body></html>"
resp = b"HTTP/1.1 200 OK\r\nContent-Type: text/html\r\nContent-Length: %d\r\nServer: bce\r\n\r\n" % len(body) + body
s, c = 1000, 5000
seg = [(A, B, 40000, 80, s, 0, 0x02, b""), (B, A, 80, 40000, c, s + 1, 0x12, b""), (A, B, 40000, 80, s + 1, c + 1, 0x10, b""),
       (A, B, 40000, 80, s + 1, c + 1, 0x18, req), (B, A, 80, 40000, c + 1, s + 1 + len(req), 0x18, resp),
       (B, A, 80, 40000, c + 1, s + 1 + len(req), 0x18, resp),  # retransmission
       (A, B, 40000, 80, s + 1 + len(req), c + 1 + len(resp), 0x11, b""), (B, A, 80, 40000, c + 1 + len(resp), s + 2 + len(req), 0x11, b""),
       (A, B, 40000, 80, s + 2 + len(req), c + 2 + len(resp), 0x10, b"")]
for i, (sa, da, sp, dp, sq, ak, fl, data) in enumerate(seg):
    pk.append(eth(M2 if sa == A else M1, M1 if sa == A else M2, 0x0800, ip4(sa, da, 6, tcp(sp, dp, sq, ak, fl, data), 100 + i)))
pk.append(eth(M2, M1, 0x0800, ip4(A, "8.8.8.8", 17, udp(53000, 53, dns_query(0xbeef, "www.example.invalid")), 200)))
pk.append(eth(M1, M2, 0x0800, ip4("8.8.8.8", A, 17, udp(53, 53000, dns_resp(0xbeef, "www.example.invalid")), 201)))
pk.append(eth(M2, M1, 0x86DD, ip6("2001:db8::1", "2001:db8::53", 17, udp(53001, 53, dns_query(0xcafe, "v6.example.invalid", 28)))))
dhcp = struct.pack("!BBBBIHH4s4s4s4s16s64s128s", 1, 1, 6, 0, 0x12345678, 0, 0x8000, b"\0" * 4, b"\0" * 4, b"\0" * 4, b"\0" * 4, bytes.fromhex("020000000001") + b"\0" * 10, b"\0" * 64, b"\0" * 128) + b"\x63\x82\x53\x63\x35\x01\x01\x0c\x03bce\x37\x03\x01\x03\x06\xff"
pk.append(eth(BC, M1, 0x0800, ip4("0.0.0.0", "255.255.255.255", 17, udp(68, 67, dhcp), 300)))
ntp = struct.pack("!BBBb11I", 0x23, 0, 6, -20, *([0] * 11))
pk.append(eth(M2, M1, 0x0800, ip4(A, B, 17, udp(123, 123, ntp), 301)))
pk.append(eth(M2, M1, 0x0800, ip4(A, B, 17, udp(514, 514, b"<34>Jan  1 00:00:00 host bce: syslog test message"), 302)))
sip = b"OPTIONS sip:bce@example.invalid SIP/2.0\r\nVia: SIP/2.0/UDP 192.168.1.10;branch=z9hG4bK776\r\nFrom: <sip:a@example.invalid>;tag=1\r\nTo: <sip:bce@example.invalid>\r\nCall-ID: abc@bce\r\nCSeq: 1 OPTIONS\r\nContent-Length: 0\r\n\r\n"
pk.append(eth(M2, M1, 0x0800, ip4(A, B, 17, udp(5060, 5060, sip), 303)))
ch = tls_client_hello()
pk.append(eth(M2, M1, 0x0800, ip4(A, B, 6, tcp(40001, 443, 7000, 9000, 0x18, ch), 400)))
pk.append(eth(M2, M1, 0x0800, ip4(A, B, 6, tcp(40002, 22, 8000, 9100, 0x18, b"SSH-2.0-OpenSSH_9.6p1 bce\r\n"), 401)))
payload = udp(4000, 4001, bytes(range(256)) * 8)
pk.append(eth(M2, M1, 0x0800, ip4(A, B, 17, payload[:1480], 500, 0x2000)))
pk.append(eth(M2, M1, 0x0800, ip4(A, B, 17, payload[1480:], 500, 1480 // 8)))
pk.append(eth(M2, M1, 0x0800, ip4(A, B, 17, udp(40003, 161, snmp_get()), 501), vlan=42))

def write(path, packets, step_us=1500):
    with open(path, "wb") as f:
        f.write(struct.pack("<IHHiIII", 0xA1B2C3D4, 2, 4, 0, 0, 65535, 1))
        for i, p in enumerate(packets):
            t = T0 * 1000000 + i * step_us
            f.write(struct.pack("<IIII", t // 1000000, t % 1000000, len(p), len(p)) + p)

write(os.path.join(D, "mixed.pcap"), pk)
dq = []
for i in range(200):
    name = "host%d.%s.example.invalid" % (i % 17, ["a", "b", "c"][i % 3])
    dq.append(eth(M2, M1, 0x0800, ip4(A, "8.8.4.4", 17, udp(50000 + i, 53, dns_query(i, name, [1, 28, 15, 16][i % 4])), 1000 + i)))
    if i % 2 == 0:
        dq.append(eth(M1, M2, 0x0800, ip4("8.8.4.4", A, 17, udp(53, 50000 + i, dns_resp(i, name)), 2000 + i)))
write(os.path.join(D, "dns.pcap"), dq, 2000)
