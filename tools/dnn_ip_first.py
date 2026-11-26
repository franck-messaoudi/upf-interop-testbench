#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Move non-IP (ETHERNET) entries of the top-level `dnns:` list to its end.

The simple-switch UPF builds tun0 from the first DNN and gets no IPv4 address
when that one is an Ethernet DNN. Used by ./testbench on the UPF's own config
copy for --datapath simple-switch. usage: dnn_ip_first.py <config.yaml>
"""
import re
import sys

path = sys.argv[1]
text = open(path).read()
m = re.search(r"^dnns:\n((?:  - .*\n(?:    .*\n)*)+)", text, re.M)
if m:
    entries = re.findall(r"  - .*\n(?:    .*\n)*", m.group(1))
    eth = [e for e in entries if re.search(r'pdu_session_type:\s*"?ETHERNET', e)]
    ip = [e for e in entries if e not in eth]
    text = text[:m.start(1)] + "".join(ip + eth) + text[m.end(1):]
    open(path, "w").write(text)
