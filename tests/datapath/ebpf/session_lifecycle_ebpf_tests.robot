*** Settings ***
Documentation     PFCP session state in the eBPF maps: the UE IP lookup, the per-session
...               PDR list and the rule maps follow session establishment and deletion.
...
...               eBPF datapath only (./testbench up <core> --datapath ebpf); the
...               datapath-independent cases are in tests/oai/session_lifecycle_tests.robot.
Resource          ../../oai/session_lifecycle.resource
Suite Setup       Require Datapath    ebpf

*** Test Cases ***
Verify UE IP Mapped In Session Lookup Map
    [Documentation]    session_by_ue_ip_map must hold an entry - it is the downlink
    ...                lookup key, so an empty map means no downlink can be matched.
    [Tags]    lifecycle    upf    bpf    critical
    ${eth}=    Get Variable Value    ${FEAT_ETH}    no
    Skip If    '${eth}' == 'yes'    msg=Ethernet (L2) PDU session: no UE IP to map, not applicable
    Log Test Start    UE IP Mapped
    ${dump}=    Dump UPF BPF Map    session_by_ue_ip_map
    Should Match Regexp    ${dump}    (?i)key
    ...    msg=session_by_ue_ip_map is empty - no UE address is mapped to a session, so downlink traffic cannot be matched. Dump was: ${dump}
    Log    session_by_ue_ip_map:\n${dump}
    Log Test Result    UE IP Mapped    PASSED

Verify Session Rule Maps Populated
    [Documentation]    pdrs_per_session_map and rules_match_pdr_map must be populated
    ...                once a session exists.
    [Tags]    lifecycle    upf    bpf
    Log Test Start    Rule Maps Populated
    ${maps}=    List UPF BPF Maps
    UPF BPF Map Should Be Loaded    ${maps}    pdrs_per_session_map
    UPF BPF Map Should Be Loaded    ${maps}    rules_match_pdr_map
    ${pdrs}=    Dump UPF BPF Map    pdrs_per_session_map
    Should Match Regexp    ${pdrs}    (?i)key
    ...    msg=pdrs_per_session_map is empty although a session exists
    Log Test Result    Rule Maps Populated    PASSED

Verify No Stale Session State After Deletion
    [Documentation]    After a Session Deletion the UPF must remove the session's
    ...                state: no UE IP left in session_by_ue_ip_map and no entries
    ...                left in the rule maps (TS 29.244 Section 5.2.1 makes removal
    ...                mandatory). EXPECTED TO FAIL on this UPF - see the suite
    ...                documentation and tests/integration/ scenarios 05 and 10.
    [Tags]    lifecycle    upf    bpf    known-issue
    Log Test Start    No Stale State After Deletion
    ${logs}=    Get Container Logs    ${UPF_CONTAINER}    lines=${LOG_LINES}
    ${deleted}=    Run Keyword And Return Status
    ...    Should Match Regexp    ${logs}    (?i)(SESSION DELETION|Remove Session|Delete Pipeline)
    Skip If    not ${deleted}
    ...    msg=No PFCP Session Deletion seen in this run - nothing was deleted, so there is no teardown to verify
    ${sessions}=    Dump UPF BPF Map    session_by_ue_ip_map
    Should Not Match Regexp    ${sessions}    (?i)key
    ...    msg=session_by_ue_ip_map still holds entries after a session deletion - the UE IP is still attributed to a session that no longer exists. A later session reusing that address will be misrouted. Dump was: ${sessions}
    ${rules}=    Dump UPF BPF Map    rules_match_pdr_map
    Should Not Match Regexp    ${rules}    (?i)key
    ...    msg=rules_match_pdr_map still holds entries after deletion - withdrawn rules outlive their session and the map grows without bound
    Log Test Result    No Stale State After Deletion    PASSED
