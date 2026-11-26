# Troubleshooting

**`core did not become ready` / `gNB/UE did not become ready`.** The command
prints the container states and saves every container's log in
`results/<date>_<core>-<version>_deploy-failed/` before removing the stack;
open the log of the container that exited or is unhealthy. The command exits
with code 3, and `matrix` reports `DEPLOY FAIL` rather than `FAIL`, as no test
ran. Typical causes:

| Symptom | Cause |
|---|---|
| `oai-upf` exits at once | image not built with the eBPF datapath, or a feature the build does not support (`enable_eth_pdu` on a build without it) |
| `ue1` unhealthy, AMF logs `AV_GENERATION_PROBLEM` / UE logs `ILLEGAL_UE` | subscriber missing or in the wrong schema: free5gc v3.x and open5gs v2.5.6 are not supported for this reason |
| `ue1` unhealthy, UE logs `MM status received` and T3580 retries, NSSF logs `Cannot find NSI by S-NSSAI` | the NSSF has no slice matching the UE's SST/SD (fixed in `conf/v2.6/nssf.yaml` for open5gs v2.6.2) |
| `open5gs-smf` exits with 139, log `smf_gtp_open: Assertion ... gtpc_sock` | open5gs v2.7.0 needs a `gtpc` server in `smf.yaml` (present in `conf/v2.7/smf.yaml`) |
| `ue1` unhealthy, no AMF log at all | the gNB never reached the AMF: check `docker logs gnb` for SCTP errors |
| `Pool overlaps with other one on this address space` | a network from another deployment is still there: `./testbench down`, or remove the stray `demo-*` network |

**Log-based cases fail on a stack that has been up for a while** (for example
"No session establishment in UPF logs" after the UE attached long ago). The
suites read each container's full log, so this should not happen. If you add a
case, keep `Get Container Logs` at its default `lines=all`: the OAI UPF writes
about 120 lines a minute of heartbeat and NRF updates, which pushes the
association and session lines out of any short tail.

**`a testbench stack is already running`.** Run `./testbench down`. It removes
every container, network and volume of the `testbench` Compose project.

**UE pings the DN but not the internet.** Internet egress leaves through
`oai-ext-dn` and the host's default route, so the host itself needs internet
access. Check the UE-pool rule described below (`ip rule show`).

**Host routing after a run.** Each UPF entrypoint adds an `ip rule` for its UE
pool to routing table 200 in the host namespace. It is replaced on the next run
and harmless otherwise. To remove it:
`sudo ip rule del from 10.45.0.0/24 lookup 200` (or `12.1.1.0/24`, `10.60.0.0/24`).

**`./testbench n4` exits 77.** That means skipped: `pfcpkit` is not installed. See
[tests/n4/README.md](../tests/n4/README.md).

**NWDAF suite skipped.** It runs only with `--features urr` on the OAI core and
`NWDAF_DIR` set to an [oai-cn5g-nwdaf](https://gitlab.eurecom.fr/oai/cn5g/oai-cn5g-nwdaf)
checkout whose images (`oai-nwdaf-*:latest`) are built locally.
