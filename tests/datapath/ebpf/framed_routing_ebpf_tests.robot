*** Settings ***
Documentation     Framed Routing in the eBPF datapath: m_framed_route_mapping and
...               framed_routing_flag are loaded, and the flag is set in the kernel.
...
...               eBPF datapath only (./testbench up <core> --datapath ebpf); the
...               datapath-independent cases are in tests/features/framed_routing_tests.robot.
Resource          ../../features/framed_routing.resource
Suite Setup       Require Datapath    ebpf

*** Test Cases ***
Verify Framed Routing BPF Maps Exist
    [Documentation]    m_framed_route_mapping and framed_routing_flag must be present
    ...                in the loaded BPF object; without them the XDP fallback cannot
    ...                resolve a framed prefix no matter what the config says.
    [Tags]    fr    feature    upf    bpf
    Require Feature    FR
    Log Test Start    FR Maps Present
    ${maps}=    List UPF BPF Maps
    UPF BPF Map Should Be Loaded    ${maps}    m_framed_route_mapping
    UPF BPF Map Should Be Loaded    ${maps}    framed_routing_flag
    Log Test Result    FR Maps Present    PASSED - both framed routing maps loaded

Verify Framed Routing Flag Pushed To Kernel
    [Documentation]    framed_routing_flag must hold a non-zero value, proving the
    ...                control plane pushed the enable into the datapath and did not
    ...                merely read it from the config file.
    [Tags]    fr    feature    upf    bpf    critical
    Require Feature    FR
    Log Test Start    FR Flag In Kernel
    ${dump}=    Dump UPF BPF Map    framed_routing_flag
    Should Match Regexp    ${dump}    (?s)value"?\\s*:\\s*(?:0x0*1\\b|1\\b|01(?: 00){3})
    ...    msg=framed_routing_flag is not set to 1 in the kernel - the XDP fallback will return early and no framed prefix will ever resolve. Dump was: ${dump}
    Log Test Result    FR Flag In Kernel    PASSED - framed_routing_flag = 1
