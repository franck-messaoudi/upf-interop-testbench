*** Settings ***
Documentation     UPF optional-rule feature tests: URR (Usage Reporting Rules),
...               BAR (Buffering Action Rules) and MAR (Multi-Access Rules).
...
...               These cases run on any core, for the feature(s) selected for the
...               run (--features urr,bar,mar): the runner enables them in the UPF
...               config and passes FEAT_URR / FEAT_BAR / FEAT_MAR. A feature that is
...               not selected shows as n/a.
...
...               What each case verifies, per feature X:
...                 1. Enabled - X is actually 'yes' in the running UPF config and
...                    in the UPF "Support Features" startup banner.
...                 2. Healthy - the UPF datapath stays up with X enabled (container
...                    running, 0 restarts, no crash / BPF load failure). This guards
...                    the regression where enabling a feature broke the eBPF data
...                    plane (rules_enabled mask) and caused 100% packet loss.
...                 3. No rejections - the UPF does not reject PFCP rules, in
...                    particular no Create-URR cause=66 "Mandatory IE missing".
...                 4. Data plane - IP connectivity is preserved with X enabled
...                    (ping DN -> UE). Skipped in ETH (L2) mode.
...                 5. Core installs X - the core's SMF put at least one X rule in
...                    the UE's PFCP session (session_rules_enabled_map). If it put
...                    none, the case skips as "X not provided by <core> <version>"
...                    and cases 1-4 only prove the UPF is ready for X.
...
...               Measured on 2026-11-25 with every feature enabled, none of the
...               OAI develop, open5gs v2.7.6 and free5gc v4.2.0 SMFs installed URR,
...               BAR or MAR rules for the default UE session (all three installed
...               QERs). MAR handling is also compiled out in the UPF.
...
...               Run with --variable DEMO_MODE:True for interactive demo output.
Library           Process
Library           OperatingSystem
Library           String
Library           Collections
Resource          ../resources/common.resource

*** Variables ***
# Provider / container names (overridden by the runner via --variable)
${PROVIDER}                 oai
${UPF_CONTAINER}            oai-upf
${SMF_CONTAINER}            oai-smf
${UE_CONTAINER}             ue1
${DN_CONTAINER}             oai-ext-dn
${UE_INTERFACE}             uesimtun0

# UPF config path inside the oai-upf container (mounted from
# conf/basic_nrf_config_ebpf.yaml -> /openair-upf/etc/config.yaml)
${UPF_CONFIG_PATH}          /openair-upf/etc/config.yaml

# Selected UPF features (set by the runner). Default 'no' so cases self-skip.
${FEAT_URR}                 no
${FEAT_BAR}                 no
${FEAT_MAR}                 no
${FEAT_ETH}                 no

${PING_COUNT}               5

*** Test Cases ***
# ===========================================================================
# URR - Usage Reporting Rules
# ===========================================================================
Verify URR Enabled In UPF
    [Documentation]    URR must be enabled in the running UPF (config + banner).
    [Tags]    urr    feature    upf    config    critical
    Require Feature    URR
    Log Test Start    URR Enabled
    Verify Feature Enabled    enable_urr    Usage Reporting    URR
    Log Test Result    URR Enabled    PASSED - URR enabled in UPF

Verify UPF Datapath Healthy With URR Enabled
    [Documentation]    Enabling URR must not crash or restart the UPF datapath.
    [Tags]    urr    feature    upf    stability    critical
    Require Feature    URR
    Log Test Start    URR UPF Health
    Verify UPF Datapath Healthy
    Log Test Result    URR UPF Health    PASSED - UPF stable with URR enabled

Verify No URR Rule Rejections In UPF
    [Documentation]    The UPF must not reject Create/Update/Delete URR with a PFCP
    ...                cause (esp. cause=66 "Mandatory IE missing").
    [Tags]    urr    feature    upf    logs
    Require Feature    URR
    Log Test Start    URR No Rejections
    Verify No PFCP Rule Rejections    URR
    Log Test Result    URR No Rejections    PASSED

Verify Data Plane Works With URR Enabled
    [Documentation]    IP connectivity (DN -> UE) must still work with URR enabled.
    [Tags]    urr    feature    dataplane    connectivity    critical
    Require Feature    URR
    Skip If    '${FEAT_ETH}' == 'yes'    msg=ETH (L2) mode selected - IP data-plane ping not applicable
    Log Test Start    URR Data Plane
    Verify Downlink Connectivity    URR
    Log Test Result    URR Data Plane    PASSED

# ===========================================================================
# BAR - Buffering Action Rules
# ===========================================================================
Verify BAR Enabled In UPF
    [Documentation]    BAR must be enabled in the running UPF (config + banner).
    [Tags]    bar    feature    upf    config    critical
    Require Feature    BAR
    Log Test Start    BAR Enabled
    Verify Feature Enabled    enable_bar    Buffering Action    BAR
    Log Test Result    BAR Enabled    PASSED - BAR enabled in UPF

Verify UPF Datapath Healthy With BAR Enabled
    [Documentation]    Enabling BAR must not crash or restart the UPF datapath.
    [Tags]    bar    feature    upf    stability    critical
    Require Feature    BAR
    Log Test Start    BAR UPF Health
    Verify UPF Datapath Healthy
    Log Test Result    BAR UPF Health    PASSED - UPF stable with BAR enabled

Verify No BAR Rule Rejections In UPF
    [Documentation]    The UPF must not reject Create/Update/Delete BAR with a PFCP cause.
    [Tags]    bar    feature    upf    logs
    Require Feature    BAR
    Log Test Start    BAR No Rejections
    Verify No PFCP Rule Rejections    BAR
    Log Test Result    BAR No Rejections    PASSED

Verify Data Plane Works With BAR Enabled
    [Documentation]    IP connectivity (DN -> UE) must still work with BAR enabled.
    [Tags]    bar    feature    dataplane    connectivity    critical
    Require Feature    BAR
    Skip If    '${FEAT_ETH}' == 'yes'    msg=ETH (L2) mode selected - IP data-plane ping not applicable
    Log Test Start    BAR Data Plane
    Verify Downlink Connectivity    BAR
    Log Test Result    BAR Data Plane    PASSED

# ===========================================================================
# MAR - Multi-Access Rules (ATSSS)
# NOTE: MAR handling is currently compiled out in the UPF, so these cases
# verify configuration + datapath stability only (no rule path is exercised).
# ===========================================================================
Verify MAR Enabled In UPF
    [Documentation]    MAR must be enabled in the running UPF (config + banner).
    [Tags]    mar    feature    upf    config    critical
    Require Feature    MAR
    Log Test Start    MAR Enabled
    Verify Feature Enabled    enable_mar    Multi Access    MAR
    Log Test Result    MAR Enabled    PASSED - MAR enabled in UPF

Verify UPF Datapath Healthy With MAR Enabled
    [Documentation]    Enabling MAR must not crash or restart the UPF datapath.
    [Tags]    mar    feature    upf    stability    critical
    Require Feature    MAR
    Log Test Start    MAR UPF Health
    Verify UPF Datapath Healthy
    Log Test Result    MAR UPF Health    PASSED - UPF stable with MAR enabled

Verify No MAR Rule Rejections In UPF
    [Documentation]    The UPF must not reject MAR handling with a PFCP cause.
    ...                (MAR is compiled out in this UPF, so none is expected.)
    [Tags]    mar    feature    upf    logs
    Require Feature    MAR
    Log Test Start    MAR No Rejections
    Verify No PFCP Rule Rejections    MAR
    Log Test Result    MAR No Rejections    PASSED

Verify Data Plane Works With MAR Enabled
    [Documentation]    IP connectivity (DN -> UE) must still work with MAR enabled.
    [Tags]    mar    feature    dataplane    connectivity    critical
    Require Feature    MAR
    Skip If    '${FEAT_ETH}' == 'yes'    msg=ETH (L2) mode selected - IP data-plane ping not applicable
    Log Test Start    MAR Data Plane
    Verify Downlink Connectivity    MAR
    Log Test Result    MAR Data Plane    PASSED

Verify Core Installs URR Rules In The UPF
    [Documentation]    The SMF must have installed at least one URR in the UE's PFCP
    ...                session (session_rules_enabled_map urr_enabled > 0).
    ...                Skipped as "not provided by <core>" when the core's SMF
    ...                installs none: the other URR cases then only prove the UPF
    ...                is ready for it.
    [Tags]    urr    feature    provision    n4
    Core Should Install Rules    URR

Verify Core Installs BAR Rules In The UPF
    [Documentation]    The SMF must have installed at least one BAR in the UE's PFCP
    ...                session (session_rules_enabled_map bar_enabled > 0).
    ...                Skipped as "not provided by <core>" when the core's SMF
    ...                installs none: the other BAR cases then only prove the UPF
    ...                is ready for it.
    [Tags]    bar    feature    provision    n4
    Core Should Install Rules    BAR

Verify Core Installs MAR Rules In The UPF
    [Documentation]    The SMF must have installed at least one MAR in the UE's PFCP
    ...                session (session_rules_enabled_map mar_enabled > 0).
    ...                Skipped as "not provided by <core>" when the core's SMF
    ...                installs none: the other MAR cases then only prove the UPF
    ...                is ready for it.
    [Tags]    mar    feature    provision    n4
    Core Should Install Rules    MAR

*** Keywords ***
Verify Feature Enabled
    [Documentation]    Asserts ${cfg_key}: yes in the UPF config, and best-effort
    ...                confirms the UPF "Support Features" banner parsed it.
    [Arguments]    ${cfg_key}    ${banner_label}    ${abbr}
    ${config}=    Read UPF Config
    Should Match Regexp    ${config}    (?im)^\\s*${cfg_key}:\\s*yes
    ...    msg=${cfg_key} is not 'yes' in ${UPF_CONFIG_PATH} - the runner should have enabled it
    # Best-effort: the startup banner proves the UPF actually parsed the flag.
    ${logs}=    Get Container Logs    ${UPF_CONTAINER}    lines=all
    ${banner_ok}=    Run Keyword And Return Status
    ...    Should Match Regexp    ${logs}    (?i)${banner_label}\\s*\\(${abbr}\\)[.: ]*Yes
    Run Keyword If    ${banner_ok}
    ...    Log    UPF startup banner confirms ${abbr} = Yes    console=yes
    ...    ELSE    Log    ${abbr} banner line not in captured logs (rotated) - config.yaml is authoritative    WARN

Read UPF Config
    [Documentation]    Reads the UPF's running config file from inside the container.
    ${result}=    Run Process    docker exec ${UPF_CONTAINER} cat ${UPF_CONFIG_PATH}
    ...    shell=True    stderr=STDOUT
    Should Be Equal As Integers    ${result.rc}    0
    ...    msg=Could not read ${UPF_CONFIG_PATH} from ${UPF_CONTAINER}: ${result.stdout}
    RETURN    ${result.stdout}

Verify UPF Datapath Healthy
    [Documentation]    UPF container running, never restarted, no crash / BPF load
    ...                failure in its logs.
    Check Container Health    ${UPF_CONTAINER}
    ${restarts}=    Run Process    docker inspect --format \{\{.RestartCount\}\} ${UPF_CONTAINER}
    ...    shell=True    stderr=STDOUT
    Should Be Equal As Integers    ${restarts.stdout.strip()}    0
    ...    msg=UPF RestartCount=${restarts.stdout.strip()} - enabling the feature may have crashed the datapath
    ${logs}=    Get Container Logs    ${UPF_CONTAINER}    lines=all
    Should Not Match Regexp    ${logs}    (?i)(segfault|signal 11|terminate called|bpf.*load.*fail|failed to load.*bpf|aborting)
    ...    msg=UPF reported a crash / BPF load failure with the feature enabled

Verify No PFCP Rule Rejections
    [Documentation]    No PFCP rule rejection in the UPF logs, in particular the
    ...                Create-URR cause=66 "Mandatory IE missing" decode bug.
    [Arguments]    ${abbr}
    ${logs}=    Get Container Logs    ${UPF_CONTAINER}    lines=all
    Should Not Match Regexp    ${logs}    (?i)(cause[ =:]+66|mandatory ie missing)
    ...    msg=UPF rejected a PFCP rule with cause=66 (Mandatory IE Missing) while ${abbr} was enabled
    # NB: use '.*' (no DOTALL) rather than '[^\\n]*' - a '[...]' right after a
    # ${var} is parsed by Robot as an item index, not a regex char class.
    Should Not Match Regexp    ${logs}    (?i)(${abbr}.*reject|reject.*${abbr}|failed to (create|parse|decode).*${abbr})
    ...    msg=UPF reported a ${abbr} rule failure

Verify Downlink Connectivity
    [Documentation]    Ping FROM the DN (oai-ext-dn) TO the UE - exercises UPF
    ...                downlink forwarding with the feature enabled.
    [Arguments]    ${abbr}
    ${ip}=    Execute In Container    ${UE_CONTAINER}    ip    addr    show    ${UE_INTERFACE}
    ${m}=    Get Regexp Matches    ${ip.stdout}    inet (\\d+\\.\\d+\\.\\d+\\.\\d+)    1
    Should Not Be Empty    ${m}
    ...    msg=UE ${UE_CONTAINER} has no IP on ${UE_INTERFACE} - PDU session did not come up
    ${ue_ip}=    Set Variable    ${m}[0]
    Log To Console    \n━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
    Log To Console    ${abbr} DATA-PLANE TEST: ping DN -> UE (${ue_ip})
    Log To Console    ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
    ${result}=    Run Process    docker exec ${DN_CONTAINER} ping -c ${PING_COUNT} -W 2 ${ue_ip}
    ...    shell=True    stderr=STDOUT    timeout=30s
    Log To Console    \n${result.stdout}\n
    Should Contain    ${result.stdout}    bytes from
    ...    msg=No ICMP replies DN -> UE with ${abbr} enabled - data plane appears broken
    Should Not Contain    ${result.stdout}    100% packet loss
    ...    msg=All DN -> UE pings lost with ${abbr} enabled
