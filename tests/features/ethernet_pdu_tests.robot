*** Settings ***
Documentation     Ethernet PDU Session Tests for the OAI 5G Core (OAI-only).
...
...               Validates the Ethernet (Layer-2) PDU session support described in
...               oai-cn5g-fed-interop/docs/Ethernet_PDU_Session.md.
...
...               The suite is LAYERED:
...
...               Layer 1 - Feature verification (tag: feature, runs by default)
...                 Runs against the already-deployed eBPF OAI core. Verifies that
...                 the UPF datapath has Ethernet PDU support enabled, that an
...                 Ethernet-type subscription is provisioned in the database, and
...                 that the UPF reports no Ethernet-PDU errors. No special RAN is
...                 needed, so this layer runs in CI against the standard deployment.
...
...               Layer 2 - End-to-end data plane (tag: e2e, skipped by default)
...                 Requires the OAI rfsim Ethernet UE (oai-nr-ue3 / oaitap_ue1) to be
...                 deployed (cores/oai/compose.rfsim.yaml). Brings up the Ethernet tap,
...                 assigns an address and runs arping, exactly as in the tutorial.
...                 Enable with:  --variable ETH_E2E:True
...
...               These tests need the OAI core. On any other core the whole suite
...               is skipped at suite setup as "ETH not provided by <core>".
...
...               Run with --variable DEMO_MODE:True for interactive demo output.
Library           Process
Library           OperatingSystem
Library           String
Library           Collections
Resource          ../resources/common.resource
Suite Setup       Skip If Not OAI

*** Variables ***
# ============================================
# Provider / container names (overridden by the runner via --variable)
# ============================================
${PROVIDER}                 oai
${UPF_CONTAINER}            oai-upf
${SMF_CONTAINER}            oai-smf
${DN_CONTAINER}             oai-ext-dn
${MYSQL_CONTAINER}          mysql

# ============================================
# Database credentials (from docker-compose-basic-nrf-ebpf.yaml)
# ============================================
${MYSQL_ROOT_PASSWORD}      linux
${MYSQL_DB}                 oai_db

# ============================================
# Ethernet PDU subscriber / DNN (from the tutorial)
# ============================================
${ETH_IMSI}                 208950000000138
${ETH_DNN}                  ethernet

# ============================================
# Path to the UPF config file *inside* the oai-upf container
# (mounted from ./conf/basic_nrf_config_ebpf.yaml -> /openair-upf/etc/config.yaml)
# ============================================
${UPF_CONFIG_PATH}          /openair-upf/etc/config.yaml

# ============================================
# Layer 2 (end-to-end) parameters - see cores/oai/compose.rfsim.yaml
# ============================================
${ETH_E2E}                  ${FALSE}
${ETH_UE_CONTAINER}         oai-nr-ue3
${ETH_TAP_IF}               oaitap_ue1
${ETH_UE_ADDR}              192.168.72.140/26
${ETH_ARP_TARGET}           192.168.72.135
${ETH_ARP_COUNT}            2

*** Test Cases ***
Verify UPF Ethernet PDU Datapath Enabled
    [Documentation]    The UPF must be configured with the BPF datapath and Ethernet
    ...                PDU support (enable_bpf_datapath: yes / enable_eth_pdu: yes).
    [Tags]    ethernet    feature    upf    config    critical
    Log Test Start    UPF Ethernet PDU Config
    ${config}=    Read UPF Config
    Should Match Regexp    ${config}    (?im)^\\s*enable_bpf_datapath:\\s*yes
    ...    msg=enable_bpf_datapath is not 'yes' in ${UPF_CONFIG_PATH}
    Should Match Regexp    ${config}    (?im)^\\s*enable_eth_pdu:\\s*yes
    ...    msg=enable_eth_pdu is not 'yes' in ${UPF_CONFIG_PATH} (enable it to support Ethernet PDU sessions)
    Log Test Result    UPF Ethernet PDU Config    PASSED - BPF datapath + Ethernet PDU enabled

Verify Ethernet DNN Configured In UPF
    [Documentation]    The UPF DNN list must contain a DNN of pdu_session_type ETHERNET.
    [Tags]    ethernet    feature    upf    config
    Log Test Start    UPF Ethernet DNN
    ${config}=    Read UPF Config
    Should Match Regexp    ${config}    (?i)pdu_session_type:\\s*["']?ETHERNET
    ...    msg=No DNN with pdu_session_type ETHERNET found in UPF config
    Log Test Result    UPF Ethernet DNN    PASSED

Verify Ethernet PDU Subscriber Provisioned
    [Documentation]    The subscriber database must hold a session-management
    ...                subscription whose default PDU session type is ETHERNET.
    [Tags]    ethernet    feature    database    critical
    Log Test Start    Ethernet Subscriber Provisioning
    ${rows}=    Query Subscription Management Data    ${ETH_IMSI}
    Log    SessionManagementSubscriptionData for ${ETH_IMSI}:\n${rows}
    Should Contain    ${rows}    ETHERNET
    ...    msg=No ETHERNET PDU session type provisioned for IMSI ${ETH_IMSI}. It is seeded by cores/oai/database/oai_db.sql
    Log Test Result    Ethernet Subscriber Provisioning    PASSED

Verify UPF Reports No Ethernet PDU Errors
    [Documentation]    Best-effort log check: UPF must not report Ethernet PDU /
    ...                eBPF failures. Missing positive indicators only warns.
    [Tags]    ethernet    feature    upf    logs
    Log Test Start    UPF Ethernet PDU Logs
    ${logs}=    Get Container Logs    ${UPF_CONTAINER}    lines=all
    Log    UPF Logs (last 500 lines):\n${logs}
    Should Not Match Regexp    ${logs}    (?i)(eth.*pdu.*fail|failed to .*ethernet|bpf.*load.*fail)
    ...    msg=UPF reported an Ethernet PDU / eBPF failure
    ${has_eth}=    Run Keyword And Return Status
    ...    Should Match Regexp    ${logs}    (?i)(ethernet pdu|eth.*pdu|ETHERNET)
    Run Keyword If    ${has_eth}
    ...    Log Test Result    UPF Ethernet PDU Logs    Ethernet PDU activity found in UPF logs
    ...    ELSE    Log    No explicit Ethernet PDU log lines (may be normal before a session is established)    WARN

Verify Ethernet UE Tap Interface Exists
    [Documentation]    [E2E] The OAI Ethernet UE must expose its L2 tap interface
    ...                (oaitap_ue1), proving the Ethernet PDU session was set up.
    [Tags]    ethernet    e2e    ue    dataplane    critical
    Skip If End To End Disabled
    Log Test Start    Ethernet UE Tap Interface
    Wait Until Keyword Succeeds    60s    5s    Check Ethernet Tap Present
    Log Test Result    Ethernet UE Tap Interface    PASSED - ${ETH_TAP_IF} present

Configure Ethernet Tap Interface
    [Documentation]    [E2E] Assign an address to the Ethernet tap and bring it up,
    ...                as in the tutorial.
    [Tags]    ethernet    e2e    ue    dataplane
    Skip If End To End Disabled
    Log Test Start    Configure Ethernet Tap
    ${addr}=    Run Process    docker exec ${ETH_UE_CONTAINER} ip addr add ${ETH_UE_ADDR} dev ${ETH_TAP_IF}
    ...    shell=True    stderr=STDOUT
    # rc 2 == "file exists" if the address is already assigned; tolerate it.
    Should Be True    ${addr.rc} == 0 or ${addr.rc} == 2
    ...    msg=Failed to assign ${ETH_UE_ADDR} to ${ETH_TAP_IF}: ${addr.stdout}
    ${up}=    Run Process    docker exec ${ETH_UE_CONTAINER} ip link set dev ${ETH_TAP_IF} up
    ...    shell=True    stderr=STDOUT
    Should Be Equal As Integers    ${up.rc}    0    msg=Failed to bring up ${ETH_TAP_IF}: ${up.stdout}
    ${show}=    Run Process    docker exec ${ETH_UE_CONTAINER} ip addr show ${ETH_TAP_IF}
    ...    shell=True    stderr=STDOUT
    Log    ${ETH_TAP_IF}:\n${show.stdout}
    Should Contain    ${show.stdout}    ${ETH_TAP_IF}
    Log Test Result    Configure Ethernet Tap    PASSED

Verify Ethernet Connectivity Via ARPing
    [Documentation]    [E2E] Send ARP pings over the Ethernet PDU session and require
    ...                at least one reply, as in the tutorial.
    [Tags]    ethernet    e2e    ue    dataplane    arping    critical
    Skip If End To End Disabled
    Log Test Start    Ethernet ARPing
    Log To Console    \n━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
    Log To Console     ETHERNET PDU TEST: arping over ${ETH_TAP_IF}
    Log To Console    UE: ${ETH_UE_CONTAINER}
    Log To Console    Target: ${ETH_ARP_TARGET}
    Log To Console    ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
    ${result}=    Run Process
    ...    docker exec ${ETH_UE_CONTAINER} arping -c ${ETH_ARP_COUNT} -I ${ETH_TAP_IF} ${ETH_ARP_TARGET}
    ...    shell=True    stderr=STDOUT    timeout=30s
    Log To Console    \n${result.stdout}\n
    Should Contain    ${result.stdout}    bytes from
    ...    msg=No ARP replies received over the Ethernet PDU session
    Should Not Match Regexp    ${result.stdout}    (?i)100% unanswered|0 packets received
    ...    msg=All ARP packets went unanswered over ${ETH_TAP_IF}
    Log Test Result    Ethernet ARPing    PASSED

*** Keywords ***
Skip If Not OAI
    [Documentation]    Ethernet PDU sessions need the OAI core (its MySQL subscriber
    ...                and the rfsim RAN); on any other core they are not provided.
    Require Feature    ETH
    Skip If    '${PROVIDER}' != 'oai'
    ...    msg=ETH not provided by ${PROVIDER} ${CORE_VERSION}: Ethernet PDU sessions need the OAI core (MySQL subscriber, rfsim RAN)

Skip If End To End Disabled
    [Documentation]    Layer-2 data-plane tests need the OAI rfsim Ethernet UE.
    Skip If    not ${ETH_E2E}
    ...    msg=Ethernet end-to-end data plane disabled. Run with: ./testbench up oai --features eth

Read UPF Config
    [Documentation]    Reads the UPF's running config file from inside the container.
    ${result}=    Run Process    docker exec ${UPF_CONTAINER} cat ${UPF_CONFIG_PATH}
    ...    shell=True    stderr=STDOUT
    Should Be Equal As Integers    ${result.rc}    0
    ...    msg=Could not read ${UPF_CONFIG_PATH} from ${UPF_CONTAINER}: ${result.stdout}
    RETURN    ${result.stdout}

Query Subscription Management Data
    [Documentation]    Returns the dnnConfigurations column for the given IMSI from
    ...                the SessionManagementSubscriptionData table.
    [Arguments]    ${imsi}
    ${query}=    Set Variable
    ...    SELECT dnnConfigurations FROM SessionManagementSubscriptionData WHERE ueid='${imsi}';
    ${result}=    Run Process
    ...    docker exec ${MYSQL_CONTAINER} mysql -N -u root -p${MYSQL_ROOT_PASSWORD} ${MYSQL_DB} -e "${query}"
    ...    shell=True    stderr=STDOUT
    Should Be Equal As Integers    ${result.rc}    0
    ...    msg=MySQL query failed: ${result.stdout}
    RETURN    ${result.stdout}

Check Ethernet Tap Present
    [Documentation]    Asserts the Ethernet tap interface exists on the OAI UE.
    ${result}=    Run Process    docker exec ${ETH_UE_CONTAINER} ip a
    ...    shell=True    stderr=STDOUT
    Should Contain    ${result.stdout}    ${ETH_TAP_IF}
    ...    msg=Ethernet tap ${ETH_TAP_IF} not found on ${ETH_UE_CONTAINER}
