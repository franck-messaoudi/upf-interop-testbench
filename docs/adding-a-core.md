# Adding a core or a version

## A new version of a supported core

1. Add it to `VERSIONS` in `cores/<core>/core.env`.
2. Run it: `./testbench run <core> <version>`.
3. If it fails because the vendor changed its config format, add a config
   generation the way open5gs does: a new `conf/vX.Y/` folder, selected in
   `use_version()`.

## A new core

Create `cores/<name>/` with four files:

| File | Content |
|---|---|
| `core.env` | `DESCRIPTION`, `VERSIONS`, `PROVIDES` (the UPF features the core can deploy; default all, the others are reported as not provided), `SIMPLE_SWITCH_GATEWAYS` (bridge gateways for `--datapath simple-switch`, off the addresses the UPF takes), `AMF_CONTAINER`, `SMF_CONTAINER`, `UPF_CONFIG_SRC`, a `use_version()` function, optionally `prepare()` |
| `compose.yaml` | the vendor NFs + `oai-ext-dn` (copy it from an existing core), with the bridge gateways as `${TB_GW_PUBLIC:-…}`, `${TB_GW_N3:-…}`, `${TB_GW_N6:-…}` |
| `compose.upf-ebpf.yaml`, `compose.upf-simple-switch.yaml` | the OAI UPF for each datapath: copy them from an existing core and change the N4 address, the public bridge name and the UE pool |
| `compose.ran.yaml` | `gnb` + `ue1`, on the networks of `compose.yaml` declared `external: true` |
| `conf/` | NF configs, `upf.yaml` (OAI UPF config pointing at this core's NRF/SMF), `gnb.yaml`, `ue.yaml` |

The test suites rely on these names, so keep them:

- containers `oai-upf`, `oai-ext-dn`, `gnb`, `ue1`
- UE tunnel interface `uesimtun0` (UERANSIM)
- the bridges `demo-n3` and `demo-n6` (the UPF config refers to them)

In `oai-upf`, adjust the entrypoint's UE pool to the core's (see
[architecture.md](architecture.md#the-upf-runs-in-the-host-network-namespace)).

`./testbench list` picks the core up automatically. Then run
`./testbench run <name>` and add the result to the README.
