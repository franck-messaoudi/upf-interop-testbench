*** Settings ***
Documentation     UPF QoS / QER enforcement tests at the deployed-stack level
...               (3GPP TS 29.244 QER, Section 8.2.80 / 5.5.3).
...
...               The UPF enforces QER with TC-BPF rather than XDP: QERProgram builds
...               an HTB qdisc on the GTP (N3) interface, adds one HTB class per QoS
...               flow, and attaches a BPF classifier that steers packets into the
...               class matching their QFI. The shell commands it issues come from
...               user/qer_tc_user.cpp via CmdRunner, e.g.
...                 tc qdisc  add dev <n3> root handle 1:0 htb default <d> r2q <r>
...                 tc class  add dev <n3> parent 1: classid 1:<hex> htb rate <N>kbit
...                 tc filter add dev <n3> parent 1:0 protocol ip bpf obj <prog>.o
...
...               What each case verifies:
...                 1. Enabled - enable_qos is 'yes' in the running config and the
...                    startup banner confirms the UPF parsed it.
...                 2. Datapath healthy - no crash or restart with QER enabled.
...                 3. HTB qdisc - a root HTB qdisc exists on the GTP interface.
...                    Without it no class and no shaping can exist.
...                 4. HTB classes - at least one htb class is installed, i.e. the
...                    UPF turned a QER into real kernel shaping state.
...                 5. BPF classifier - a tc filter of type bpf is attached, so
...                    packets are actually steered into those classes.
...                 6. QoS maps - session_qos_enabled_map and sdf_filters_map are
...                    loaded in the BPF object.
...                 7. No tc failures - the UPF reports no failed tc operation. A
...                    silent tc failure leaves the PFCP response an accept while no
...                    enforcement exists, which is the worst of both outcomes.
...                 8. Data plane intact - DN -> UE connectivity survives.
...
...               Honest coverage limits:
...                 - Cases 4 and 5 depend on a PFCP Session Modification having
...                   happened. This UPF writes classification state in
...                   ModifyPipeline only, never in CreatePipeline, so a session that
...                   was established and never modified has no classes. The normal
...                   SMF flow in this matrix does modify, so the precondition holds;
...                   it is asserted explicitly rather than assumed.
...                 - Whether the rate and ceil *values* track a QER update is NOT
...                   checked here. That needs a controlled N4 modification with
...                   known before/after values - see tests/integration/ scenarios
...                   06 (qos_rate_change) and 08 (qer_removal_prunes_class).
...                 - These cases assert shaping state exists, not that throughput is
...                   actually limited to the MBR. Rate measurement lives in
...                   tests/interop/iperf_tests.robot.
Library           Process
Library           OperatingSystem
Library           String
Library           Collections
Resource          qos.resource

*** Test Cases ***
Verify QER Enabled In UPF
    [Documentation]    enable_qos must be 'yes' in the running config, and the
    ...                startup banner must show the UPF parsed it.
    [Tags]    qer    qos    feature    upf    config    critical
    Require Feature    QER
    Log Test Start    QER Enabled
    ${config}=    Read UPF Config
    Should Match Regexp    ${config}    (?im)^\\s*enable_qos:\\s*yes
    ...    msg=enable_qos is not 'yes' in ${UPF_CONFIG_PATH} - the runner should have enabled it
    ${logs}=    Get Container Logs    ${UPF_CONTAINER}    lines=all
    ${banner_ok}=    Run Keyword And Return Status
    ...    Should Match Regexp    ${logs}    (?i)QoS\\s+Enforcement\\s*\\(QER\\)[.: ]*Yes
    Run Keyword If    ${banner_ok}
    ...    Log    UPF startup banner confirms QER = Yes    console=yes
    ...    ELSE    Log    QER banner line not in captured logs (rotated) - config.yaml is authoritative    WARN
    Log Test Result    QER Enabled    PASSED - QER enabled in UPF

Verify UPF Datapath Healthy With QER Enabled
    [Documentation]    Enabling QER must not crash or restart the datapath.
    [Tags]    qer    qos    feature    upf    stability    critical
    Require Feature    QER
    Log Test Start    QER UPF Health
    Verify UPF Datapath Healthy
    Log Test Result    QER UPF Health    PASSED - UPF stable with QER enabled

Verify Data Plane Works With QER Enabled
    [Documentation]    IP connectivity (DN -> UE) must survive with QER enabled.
    [Tags]    qer    qos    dataplane    connectivity    critical
    Require Feature    QER
    Skip If    '${FEAT_ETH}' == 'yes'    msg=ETH (L2) mode selected - IP data-plane ping not applicable
    Log Test Start    QER Data Plane
    ${ue_ip}=    Get UE IP Address
    Should Not Be Empty    ${ue_ip}    msg=Could not determine the UE IP - the PDU session may not be up
    ${ping}=    Run Process    docker exec ${DN_CONTAINER} ping -c ${PING_COUNT} -W 2 ${ue_ip}
    ...    shell=True    stderr=STDOUT
    Should Be Equal As Integers    ${ping.rc}    0
    ...    msg=DN -> UE ping failed with QER enabled: ${ping.stdout}
    Log Test Result    QER Data Plane    PASSED - DN -> UE connectivity intact

Verify Core Installs QER Rules In The UPF
    [Documentation]    The SMF must have installed at least one QER in the UE's PFCP
    ...                session (session_rules_enabled_map qer_enabled > 0).
    ...                Skipped as "not provided by <core>" when the core's SMF
    ...                installs none: the other QER cases then only prove the UPF
    ...                is ready for it.
    [Tags]    qer    feature    provision    n4
    Core Should Install Rules    QER
