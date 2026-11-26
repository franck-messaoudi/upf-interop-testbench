#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Generate UERANSIM configs and compose files for N UEs on the OAI core.

Writes, for k = 1..N, into OUT_DIR:
    docker-compose-ue{k}.yaml   + conf/ue{k}.yaml
    docker-compose-gnb{k}.yaml  + conf/gnb{k}.yaml     (only with --per-ue-gnb)

These are the file names tools/multi_ue_traffic.py expects in --compose-dir.

UE k uses IMSI 208950000000030+k and IP 192.168.70.(141+k); the subscribers
are already in cores/oai/database/oai_db.sql. With --per-ue-gnb, gNB k gets
IPs 192.168.70.(k+1) / 192.168.71.(k+1) and cell id k. Otherwise every UE
attaches to the shared gNB at 192.168.70.141.

Usage: gen_ues.py N OUT_DIR [--per-ue-gnb]
"""
import argparse
import re
from pathlib import Path

OAI_CONF = Path(__file__).resolve().parent.parent / "cores" / "oai" / "conf"
IMAGE = "phinetech/ueransim:v3.2.6"
MAX_UES = 100

NETWORKS = """
networks:
  public_net: { name: demo-oai-public-net, external: true }
  n3_net: { name: demo-oai-n3-net, external: true }
"""

UE_SERVICE = """services:
  ue{k}:
    container_name: ue{k}
    image: {image}
    privileged: true
    init: true
    command: nr-ue -c /home/config-ue.yaml
    volumes: [./conf/ue{k}.yaml:/home/config-ue.yaml:ro]
    healthcheck:
      test: ["CMD-SHELL", "ip link show uesimtun0"]
      interval: 10s
      timeout: 5s
      retries: 5
    networks:
      public_net: {{ ipv4_address: 192.168.70.{ue_ip} }}
"""

GNB_SERVICE = """services:
  gnb{k}:
    container_name: gnb{k}
    image: {image}
    privileged: true
    init: true
    command: nr-gnb -c /home/config-gnb.yaml
    volumes: [./conf/gnb{k}.yaml:/home/config-gnb.yaml:ro]
    healthcheck:
      test: ["CMD-SHELL", "ss -n -A sctp | grep -q 38412"]
      interval: 10s
      timeout: 5s
      retries: 5
    networks:
      public_net: {{ ipv4_address: 192.168.70.{gnb_ip} }}
      n3_net: {{ ipv4_address: 192.168.71.{gnb_ip} }}
"""


def sub(text: str, key: str, value: str) -> str:
    """Replace the value of a top-level `key: value` line, keeping its comment."""
    new, n = re.subn(rf"^({key}:\s*)\S+", rf"\g<1>{value}", text, count=1, flags=re.M)
    if n != 1:
        raise SystemExit(f"template has no top-level '{key}:' line")
    return new


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("num_ues", type=int)
    ap.add_argument("out_dir", type=Path)
    ap.add_argument("--per-ue-gnb", action="store_true", help="one gNB per UE instead of the shared gNB")
    args = ap.parse_args()
    if not 1 <= args.num_ues <= MAX_UES:
        raise SystemExit(f"num_ues must be 1..{MAX_UES} (the subscriber database holds {MAX_UES})")

    ue_tpl = (OAI_CONF / "ue.yaml").read_text()
    gnb_tpl = (OAI_CONF / "gnb.yaml").read_text()
    (args.out_dir / "conf").mkdir(parents=True, exist_ok=True)

    for k in range(1, args.num_ues + 1):
        gnb_ip = f"192.168.70.{k + 1}" if args.per_ue_gnb else "192.168.70.141"
        ue = sub(ue_tpl, "supi", f'"imsi-{208950000000030 + k}"')
        ue = re.sub(r"(gnbSearchList:\n\s+- )\S+", rf"\g<1>{gnb_ip}", ue)
        (args.out_dir / "conf" / f"ue{k}.yaml").write_text(ue)
        (args.out_dir / f"docker-compose-ue{k}.yaml").write_text(
            UE_SERVICE.format(k=k, image=IMAGE, ue_ip=141 + k) + NETWORKS)

        if args.per_ue_gnb:
            gnb = sub(gnb_tpl, "nci", f'"0x{k:09X}"')
            gnb = sub(gnb, "ngapIp", f"192.168.70.{k + 1}")
            gnb = sub(gnb, "gtpIp", f"192.168.71.{k + 1}")
            (args.out_dir / "conf" / f"gnb{k}.yaml").write_text(gnb)
            (args.out_dir / f"docker-compose-gnb{k}.yaml").write_text(
                GNB_SERVICE.format(k=k, image=IMAGE, gnb_ip=k + 1) + NETWORKS)

    mode = "one gNB per UE" if args.per_ue_gnb else "shared gNB"
    print(f"{args.num_ues} UE(s), {mode} -> {args.out_dir}")


if __name__ == "__main__":
    main()
