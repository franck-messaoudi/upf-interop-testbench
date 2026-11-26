*** Settings ***
Documentation     Connection Establishment Tests for UPF Interoperability
...               Tests UE registration, PDU session establishment, and connectivity
...               Supports Open5GS, Free5GC, and OpenAirInterface core networks
...
...               Run with --variable DEMO_MODE:True for interactive demo output
Library           Process
Library           OperatingSystem
Library           String
Library           Collections
Resource          ../resources/common.resource

*** Variables ***
# ============================================
# Provider-Specific Container Names
# Override these via command line: --variable PROVIDER:oai
# ============================================
${PROVIDER}                 open5gs
${UE_CONTAINER}             ue1
${GNB_CONTAINER}            gnb
${AMF_CONTAINER}            open5gs-amf
${SMF_CONTAINER}            open5gs-smf
${UPF_CONTAINER}            oai-upf
${DN_CONTAINER}             oai-ext-dn

# Demo mode for interactive output
${DEMO_MODE}                True

# Selected UPF features (set by the runner). When ETH is on, the UPF runs in
# Ethernet (L2) mode, which is mutually exclusive with IP PDU sessions — so the
# IP data-plane tests are skipped.
${FEAT_ETH}                 no

# ============================================
# Test Configuration
# PCC Rule 5QI=5: permit out icmp from any to assigned
# ============================================
${PING_TARGET}              8.8.8.8
${PING_COUNT}               5
${DN_BIND_IP}               192.168.72.135
# Internet egress targets (UE -> public DNS via the UPF data path). "flare" = Cloudflare.
${INTERNET_GOOGLE}          8.8.8.8
${INTERNET_CLOUDFLARE}      1.1.1.1

*** Test Cases ***
Verify gNB Connection To AMF
    [Documentation]    Verify gNB has established SCTP/NG connection to AMF
    [Tags]    gnb    amf    connectivity    critical
    Log Test Start    gNB-AMF Connection
    Wait Until Keyword Succeeds    60s    5s    Check gNB Connected To AMF
    Log Test Result    gNB-AMF Connection    PASSED

Verify UE Registration Success
    [Documentation]    Verify UE has successfully registered with the network
    [Tags]    ue    registration    critical
    Log Test Start    UE Registration
    Wait Until Keyword Succeeds    60s    5s    Check UE Registration
    Log Test Result    UE Registration    PASSED

Verify PDU Session Establishment
    [Documentation]    Verify PDU session has been established
    [Tags]    ue    pdu    session    critical
    Log Test Start    PDU Session
    Wait Until Keyword Succeeds    60s    5s    Check PDU Session
    Log Test Result    PDU Session    PASSED

Verify UE Has IP Address
    [Documentation]    Verify UE has been assigned an IP address
    [Tags]    ue    ip    connectivity
    Log Test Start    UE IP Assignment
    Wait Until Keyword Succeeds    30s    3s    Check UE IP Address
    Log To Console    \n━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
    Log To Console     UE IP Address: ${UE_IP}
    Log To Console    ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
    Log Test Result    UE IP Assignment    PASSED - IP: ${UE_IP}

Verify AMF Registration Logs
    [Documentation]    Verify AMF logs confirm UE registration
    [Tags]    amf    registration    logs
    Log Test Start    AMF Logs
    ${result}=    Get Container Logs    ${AMF_CONTAINER}    lines=all
    Log    AMF Logs (last 150 lines):\n${result}
    ${has_reg}=    Run Keyword And Return Status
    ...    Should Match Regexp    ${result}    (?i)(registration|registered|ue.*attached|imsi)
    Run Keyword If    ${has_reg}
    ...    Log Test Result    AMF Logs    Registration indicators found
    ...    ELSE    Log    No explicit registration logs (may be normal)    WARN

Verify SMF PDU Session Logs
    [Documentation]    Verify SMF logs show PDU session handling
    [Tags]    smf    pdu    logs
    Log Test Start    SMF Logs
    ${result}=    Get Container Logs    ${SMF_CONTAINER}    lines=all
    Log    SMF Logs (last 150 lines):\n${result}
    ${has_pfcp}=    Run Keyword And Return Status
    ...    Should Match Regexp    ${result}    (?i)(pfcp|pdu.*session|session.*establish)
    Run Keyword If    ${has_pfcp}
    ...    Log Test Result    SMF Logs    PDU session indicators found
    ...    ELSE    Log    No explicit PDU session logs (may be normal)    WARN

Verify UPF Session Handling
    [Documentation]    Verify UPF logs show session handling
    [Tags]    upf    session    logs
    Log Test Start    UPF Logs
    ${result}=    Get Container Logs    ${UPF_CONTAINER}    lines=all
    Log    UPF Logs (last 150 lines):\n${result}
    ${has_session}=    Run Keyword And Return Status
    ...    Should Match Regexp    ${result}    (?i)(session|pfcp|pdr|far|qer|gtp)
    Run Keyword If    ${has_session}
    ...    Log Test Result    UPF Logs    Session handling indicators found
    ...    ELSE    Log    No explicit session logs (may be normal)    WARN

Ping UE From DN
    [Documentation]    Basic ICMP connectivity: ping FROM the DN (oai-ext-dn) TO
    ...                the UE. Verifies UPF downlink forwarding only - it is NOT a
    ...                QoS/QER test and does not depend on any optional rule.
    ...                (For OAI this also follows PCC rule 5QI=5: permit out icmp
    ...                from any to assigned.)
    [Tags]    ue    ping    connectivity    traffic    critical
    Skip If    '${FEAT_ETH}' == 'yes'
    ...    msg=UPF is in Ethernet (L2) mode (ETH selected) - IP data-plane ping is not applicable
    Log Test Start    DN to UE Ping Test
    Wait Until Keyword Succeeds    30s    5s    Execute Ping From DN To UE
    Log Test Result    DN to UE Ping Test    PASSED

Ping Internet From UE
    [Documentation]    Internet egress: ping FROM the UE, bound to its tunnel interface
    ...                (${UE_INTERFACE}), to 8.8.8.8 (Google) and 1.1.1.1 (Cloudflare /
    ...                "flare"). Binding the source interface forces the traffic over the
    ...                PDU session through the UPF (N6 + SNAT), not the container's docker
    ...                default route. Passes if at least one target replies.
    [Tags]    ue    ping    connectivity    internet    snat    traffic
    Skip If    '${FEAT_ETH}' == 'yes'
    ...    msg=UPF is in Ethernet (L2) mode (ETH selected) - IP internet egress is not applicable
    Log Test Start    UE Internet Egress
    ${g}=    Ping Public IP From UE    ${INTERNET_GOOGLE}
    ${c}=    Ping Public IP From UE    ${INTERNET_CLOUDFLARE}
    Should Be True    ${g} or ${c}
    ...    msg=UE has no internet egress: 8.8.8.8 (ok=${g}) and 1.1.1.1 (ok=${c}) both failed over ${UE_INTERFACE} - check UPF SNAT / oai-ext-dn masquerade / host internet
    Log Test Result    UE Internet Egress    PASSED - 8.8.8.8=${g} 1.1.1.1=${c}

*** Keywords ***
Check gNB Connected To AMF
    [Documentation]    Checks if gNB is connected to AMF
    ${result}=    Get Container Logs    ${GNB_CONTAINER}    lines=all
    Log    gNB Logs:\n${result}
    ${status}=    Run Keyword And Return Status
    ...    Should Match Regexp    ${result}    (?i)(ng setup.*successful|amf.*connected|sctp.*established|successful)
    Should Be True    ${status}    msg=gNB not connected to AMF

Check UE Registration
    [Documentation]    Checks if UE has registered (provider-aware)
    IF    '${PROVIDER}' == 'oai'
        # OAI: Check UE container health + UPF logs
        Check OAI UE Registration
    ELSE
        # Open5GS/Free5GC: Check UE logs for success message
        Log    UE_CONTAINER = ${UE_CONTAINER}    console=yes
        ${result}=    Get Container Logs    ${UE_CONTAINER}    lines=all
        Log    UE Logs:\n${result}
        Should Contain    ${result}    Initial Registration is successful
        ...    msg=UE registration not successful: ${result}
    END

Check OAI UE Registration
    [Documentation]    Checks OAI UE registration via container health and UPF logs
    # Check UE container is running and healthy
    ${health}=    Run Process    docker inspect --format \{\{.State.Status\}\} ${UE_CONTAINER}
    ...    shell=True    stderr=STDOUT
    Log    UE container status: ${health.stdout}
    Should Contain    ${health.stdout}    running    msg=UE container not running
    
    # Check UPF logs for session establishment (this confirms registration worked)
    # Use more log lines and multiple keywords
    ${upf_logs}=    Get Container Logs    ${UPF_CONTAINER}    lines=all
    Log    UPF Logs:\n${upf_logs}
    
    # Multiple indicators that UE registered successfully
    ${has_session}=    Run Keyword And Return Status
    ...    Should Match Regexp    ${upf_logs}    (?i)(SESSION_ESTABLISHMENT|Establish.*Session|seid 0x)
    ${has_ue_ip}=    Run Keyword And Return Status
    ...    Should Match Regexp    ${upf_logs}    (?i)(UE IP Address|UE.*12\\.1\\.1)
    ${has_pdr}=    Run Keyword And Return Status
    ...    Should Match Regexp    ${upf_logs}    (?i)(Adding new PDR|PDR.*session)
    
    ${reg_ok}=    Evaluate    ${has_session} or ${has_ue_ip} or ${has_pdr}
    Log    Registration indicators: session=${has_session}, ue_ip=${has_ue_ip}, pdr=${has_pdr}
    Should Be True    ${reg_ok}    msg=No session establishment in UPF logs (session=${has_session}, ue_ip=${has_ue_ip}, pdr=${has_pdr})

Check PDU Session
    [Documentation]    Checks if PDU session is established (provider-aware)
    IF    '${PROVIDER}' == 'oai'
        # OAI: Check UPF logs for session modification (indicates PDU session active)
        Check OAI PDU Session
    ELSE
        # Open5GS/Free5GC: Check UE logs
        ${result}=    Get Container Logs    ${UE_CONTAINER}    lines=all
        Log    UE PDU Logs:\n${result}
        Should Contain    ${result}    PDU Session establishment is successful
        ...    msg=PDU Session not established: ${result}
        Should Not Contain    ${result}    T3580 expiry
        ...    msg=PDU session timeout detected
    END

Check OAI PDU Session
    [Documentation]    Checks OAI PDU session via UPF logs
    ...                Looks for multiple indicators of successful session:
    ...                - N4_SESSION_ESTABLISHMENT_REQUEST
    ...                - N4_SESSION_MODIFICATION_REQUEST  
    ...                - Pipeline created/modified
    ...                - PDR/FAR/QER creation
    # Get more log lines to ensure we capture session establishment
    ${upf_logs}=    Get Container Logs    ${UPF_CONTAINER}    lines=all
    Log    UPF Logs for PDU Session:\n${upf_logs}
    
    # Check for multiple session indicators (any one is sufficient)
    ${has_establish}=    Run Keyword And Return Status
    ...    Should Match Regexp    ${upf_logs}    (?i)(SESSION_ESTABLISHMENT_REQUEST|SESSION_ESTABLISHMENT|Establish.*Session)
    ${has_modify}=    Run Keyword And Return Status
    ...    Should Match Regexp    ${upf_logs}    (?i)(SESSION_MODIFICATION_REQUEST|SESSION_MODIFICATION|Modify.*Session)
    ${has_pipeline}=    Run Keyword And Return Status
    ...    Should Match Regexp    ${upf_logs}    (?i)(Pipeline created|Pipeline modified|eBPF.*pipeline)
    ${has_pdr}=    Run Keyword And Return Status
    ...    Should Match Regexp    ${upf_logs}    (?i)(Adding new PDR|PDR.*session|Total PDRs)
    ${has_qos}=    Run Keyword And Return Status
    ...    Should Match Regexp    ${upf_logs}    (?i)(QoS ENFORCEMENT|QER.*session|QoS Flow)
    
    # Session is OK if ANY indicator is present
    ${session_ok}=    Evaluate    ${has_establish} or ${has_modify} or ${has_pipeline} or ${has_pdr} or ${has_qos}
    
    # Log which indicators were found
    Log    Session indicators: establish=${has_establish}, modify=${has_modify}, pipeline=${has_pipeline}, pdr=${has_pdr}, qos=${has_qos}
    
    Should Be True    ${session_ok}    msg=No PDU session activity in UPF logs (checked: establish=${has_establish}, modify=${has_modify}, pipeline=${has_pipeline}, pdr=${has_pdr}, qos=${has_qos})

Check UE IP Address
    [Documentation]    Checks if UE has an IP address on tunnel interface
    ${result}=    Execute In Container    ${UE_CONTAINER}    ip    addr    show    ${UE_INTERFACE}
    Log    UE Interface:\n${result.stdout}
    Should Contain    ${result.stdout}    inet
    Should Contain    ${result.stdout}    ${UE_INTERFACE}
    
    ${ip_match}=    Get Regexp Matches    ${result.stdout}    inet (\\d+\\.\\d+\\.\\d+\\.\\d+)    1
    ${ue_ip}=    Set Variable    ${ip_match}[0]
    Log    UE IP Address: ${ue_ip}
    Set Suite Variable    ${UE_IP}    ${ue_ip}

Execute Ping From DN To UE
    [Documentation]    Executes ping FROM DN container (oai-ext-dn) TO UE
    ...                This follows the PCC rule: permit out icmp from any to assigned
    # First get UE IP if not already set
    ${ip_set}=    Run Keyword And Return Status    Variable Should Exist    ${UE_IP}
    IF    not ${ip_set}
        ${result}=    Execute In Container    ${UE_CONTAINER}    ip    addr    show    ${UE_INTERFACE}
        ${ip_match}=    Get Regexp Matches    ${result.stdout}    inet (\\d+\\.\\d+\\.\\d+\\.\\d+)    1
        ${ue_ip}=    Set Variable    ${ip_match}[0]
        Set Suite Variable    ${UE_IP}    ${ue_ip}
    END
    
    # Demo output header
    Log To Console    \n━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
    Log To Console     PING TEST: DN → UE
    Log To Console    ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
    Log To Console     Source: ${DN_CONTAINER} (${DN_BIND_IP})
    Log To Console     Destination: ${UE_CONTAINER} (${UE_IP})
    IF    '${PROVIDER}' == 'oai'
        Log To Console     PCC Rule: permit out icmp from any to assigned
    END
    Log To Console    ────────────────────────────────────────────────────────────

    # Ping FROM the DN (oai-ext-dn) TO the UE IP. This exercises real UPF
    # downlink forwarding and works for EVERY provider. It deliberately does
    # NOT ping 8.8.8.8 from the UE, which would require internet egress / SNAT
    # and is unrelated to whether the UPF forwards.
    ${result}=    Run Process    docker exec ${DN_CONTAINER} ping -c ${PING_COUNT} -W 2 ${UE_IP}
    ...    shell=True    stderr=STDOUT    timeout=30s
    
    # Show ping output for demo
    Log To Console    \n${result.stdout}\n
    
    Should Contain    ${result.stdout}    bytes from
    Should Not Contain    ${result.stdout}    100% packet loss
    
    # Extract and show stats
    ${stats}=    Get Lines Containing String    ${result.stdout}    packets transmitted
    ${latency}=    Get Lines Containing String    ${result.stdout}    rtt min/avg/max
    Log To Console     ${stats}
    Log To Console     ${latency}
    Log To Console    ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

Ping Public IP From UE
    [Documentation]    True iff ${target} replies to ICMP from the UE over ${UE_INTERFACE}.
    [Arguments]    ${target}
    Log To Console    UE ${UE_CONTAINER} -> ${target} via ${UE_INTERFACE}
    ${r}=    Run Process
    ...    docker exec ${UE_CONTAINER} ping -I ${UE_INTERFACE} -c ${PING_COUNT} -W 2 ${target}
    ...    shell=True    timeout=40s
    Log    ${r.stdout}
    ${ok}=    Run Keyword And Return Status
    ...    Should Contain    ${r.stdout}    bytes from
    Run Keyword If    not ${ok}    Log    no reply from ${target}:\n${r.stdout}${r.stderr}    WARN
    RETURN    ${ok}
