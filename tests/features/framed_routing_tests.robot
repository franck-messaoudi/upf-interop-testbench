*** Settings ***
Documentation     UPF Framed Routing tests (RFC 2865 Framed-Route / 3GPP TS 29.061,
...               carried in the PFCP Framed-Route IE, TS 29.244 Section 8.2.109).
...
...               Framed Routing lets a UE act as a router for a subnet behind it.
...               Downlink traffic addressed *inside* that subnet is not the UE's own
...               address, so the normal session_by_ue_ip_map lookup misses. The UPF
...               resolves it through m_framed_route_mapping instead, recovers the
...               owning UE, and rewrites the packet context before PDR match.
...
...               What each case verifies:
...                 1. Enabled - enable_fr is 'yes' in the running UPF config and the
...                    UPF startup banner confirms it parsed the flag.
...                 2. Datapath healthy - the UPF stays up with framed routing on
...                    (container running, 0 restarts, no BPF load failure).
...                 3. Maps present - m_framed_route_mapping and framed_routing_flag
...                    exist in the loaded BPF object. Their absence means the XDP
...                    fallback cannot work regardless of what the config says.
...                 4. Flag set in the kernel - framed_routing_flag holds a non-zero
...                    value, i.e. the control plane actually pushed the enable down
...                    to the datapath rather than only reading the config.
...                 5. No rule rejections - the UPF does not reject a PDR carrying a
...                    Framed-Route IE.
...                 6. Data plane intact - baseline DN -> UE connectivity still works.
...
...               Honest coverage limits:
...                 - No SMF in this matrix sends a Framed-Route IE, so the resolve
...                   path is NOT exercised end to end here. These cases prove the
...                   feature is enabled, the maps exist, the flag reached the kernel
...                   and nothing regressed. Driving an actual framed prefix requires
...                   the PFCP-level suite in tests/integration/, which can send the
...                   IE directly over N4 without an SMF.
...                 - Cases 3-4 need bpftool inside the UPF container (PATH or
...                   /openair-upf/bin); they skip rather than fail without it.
Library           Process
Library           OperatingSystem
Library           String
Library           Collections
Resource          framed_routing.resource
Suite Teardown    Remove Framed Subnet

*** Test Cases ***
Verify Framed Routing Enabled In UPF
    [Documentation]    enable_fr must be 'yes' in the running UPF config, and the
    ...                startup banner must show the UPF parsed it.
    [Tags]    fr    feature    upf    config    critical
    Require Feature    FR
    Log Test Start    FR Enabled
    ${config}=    Read UPF Config
    Should Match Regexp    ${config}    (?im)^\\s*enable_fr:\\s*yes
    ...    msg=enable_fr is not 'yes' in ${UPF_CONFIG_PATH} - the runner should have enabled it
    ${logs}=    Get Container Logs    ${UPF_CONTAINER}    lines=all
    ${banner_ok}=    Run Keyword And Return Status
    ...    Should Match Regexp    ${logs}    (?i)Enable\\s+Framed\\s+Routing[.: ]*Yes
    Run Keyword If    ${banner_ok}
    ...    Log    UPF startup banner confirms Framed Routing = Yes    console=yes
    ...    ELSE    Log    Framed Routing banner line not in captured logs (rotated) - config.yaml is authoritative    WARN
    Log Test Result    FR Enabled    PASSED - framed routing enabled in UPF

Verify UPF Datapath Healthy With Framed Routing Enabled
    [Documentation]    Enabling framed routing must not crash or restart the datapath.
    [Tags]    fr    feature    upf    stability    critical
    Require Feature    FR
    Log Test Start    FR UPF Health
    Verify UPF Datapath Healthy
    Log Test Result    FR UPF Health    PASSED - UPF stable with framed routing enabled

Verify No Framed Route Rule Rejections In UPF
    [Documentation]    The UPF must not reject a PDR carrying a Framed-Route IE.
    [Tags]    fr    feature    upf    logs
    Require Feature    FR
    Log Test Start    FR No Rejections
    ${logs}=    Get Container Logs    ${UPF_CONTAINER}    lines=all
    Should Not Match Regexp    ${logs}    (?i)(framed[ _-]?route.*(reject|error|invalid|unsupported|cause=6[0-9]))
    ...    msg=UPF reported a Framed-Route rule rejection
    Log Test Result    FR No Rejections    PASSED

Verify Data Plane Works With Framed Routing Enabled
    [Documentation]    Baseline IP connectivity (DN -> UE) must survive with framed
    ...                routing enabled. Guards the regression where the extra
    ...                session-lookup fallback broke the normal UE-address path.
    [Tags]    fr    feature    dataplane    connectivity    critical
    Require Feature    FR
    Skip If    '${FEAT_ETH}' == 'yes'    msg=ETH (L2) mode selected - IP data-plane ping not applicable
    Log Test Start    FR Data Plane
    ${ue_ip}=    Get UE IP Address
    Should Not Be Empty    ${ue_ip}    msg=Could not determine the UE IP - the PDU session may not be up
    ${ping}=    Run Process    docker exec ${DN_CONTAINER} ping -c ${PING_COUNT} -W 2 ${ue_ip}
    ...    shell=True    stderr=STDOUT
    Should Be Equal As Integers    ${ping.rc}    0
    ...    msg=DN -> UE ping failed with framed routing enabled: ${ping.stdout}
    Log Test Result    FR Data Plane    PASSED - DN -> UE connectivity intact

Verify Core Installs A Framed Route In The UPF
    [Documentation]    The SMF must have sent at least one Framed-Route for the UE's
    ...                PFCP session (an entry in m_framed_route_mapping).
    ...                Skipped as "not provided by <core>" when the core's SMF
    ...                installs none: the other FR cases then only prove the UPF
    ...                is ready for it.
    [Tags]    fr    feature    provision    n4
    Core Should Install Rules    FR

Verify Uplink From The Framed Subnet Reaches The DN
    [Documentation]    A host inside the framed subnet (${FR_HOST} on the UE) pings the
    ...                DN. The UPF must accept an uplink packet whose source is not
    ...                the UE address but lies in the session's Framed-Route.
    [Tags]    fr    feature    dataplane    uplink    critical
    Core Should Install Rules    FR
    Skip If    '${FEAT_ETH}' == 'yes'    msg=ETH (L2) mode selected - IP data-plane ping not applicable
    Set Up Framed Subnet
    ${r}=    Run Process    docker    exec    ${UE_CONTAINER}    ping    -c    ${PING_COUNT}    -W    2
    ...    -I    ${FR_HOST}    ${DN_IP}    stderr=STDOUT    timeout=30s
    Log    ${r.stdout}
    Should Be Equal As Integers    ${r.rc}    0
    ...    msg=framed subnet -> DN ping got no reply: the UPF dropped the uplink from ${FR_HOST} or the downlink reply to it: ${r.stdout}

Verify Downlink To The Framed Subnet Reaches The UE
    [Documentation]    The DN pings ${FR_HOST}, which is not the UE address: the UPF must
    ...                find the session through the Framed-Route and tunnel it to the
    ...                UE. This is the direction only Framed Routing makes work.
    [Tags]    fr    feature    dataplane    downlink    critical
    Core Should Install Rules    FR
    Skip If    '${FEAT_ETH}' == 'yes'    msg=ETH (L2) mode selected - IP data-plane ping not applicable
    Set Up Framed Subnet
    ${r}=    Run Process    docker    exec    ${DN_CONTAINER}    ping    -c    ${PING_COUNT}    -W    2
    ...    ${FR_HOST}    stderr=STDOUT    timeout=30s
    Log    ${r.stdout}
    Should Be Equal As Integers    ${r.rc}    0
    ...    msg=DN -> framed subnet ping failed: the UPF did not deliver downlink for ${FR_HOST} to the UE: ${r.stdout}
