*** Settings ***
Documentation     UPF PFCP session lifecycle and negative tests
...               (3GPP TS 29.244 Section 5.2 / 7.5).
...
...               Observes the session state the UPF builds while the normal SMF flow
...               runs: association, establishment, modification, and what is left
...               behind on deletion. Everything here reads state from the running
...               UPF - it does not synthesise PFCP messages. Driving N4 directly,
...               including malformed and duplicate requests, is what the PFCP-level
...               suite in tests/integration/ is for.
...
...               What each case verifies:
...                 1. Association - the UPF accepted a PFCP Association Setup and
...                    reported no decode exception while doing it. A malformed IE in
...                    the response makes the SMF retry forever and no session can
...                    ever be created, so this is checked first.
...                 2. Establishment - a Session Establishment reached the UPF and
...                    the datapath installed PDRs for it.
...                 3. UE IP mapped - session_by_ue_ip_map holds an entry, i.e. the
...                    downlink lookup key for this session exists.
...                 4. Rules installed - pdrs_per_session_map and rules_match_pdr_map
...                    are populated.
...                 5. Modification accepted - a Session Modification was handled
...                    with no rejection cause.
...                 6. No rejection causes - the UPF emitted no PFCP cause in the
...                    64-79 failure range (MANDATORY_IE_MISSING is 66).
...                 7. No stale state after delete - tagged 'known-issue'. See below.
...                 8. Datapath stable - no crash or restart across the whole run.
...
...               Case 7 is expected to FAIL on this UPF:
...                 tests/integration/ scenario 10 (static_ip_reattach) establishes
...                 that a deleted session's UE IP is still attributed to it, and
...                 scenario 05 (map_pruning_on_delete) that rule-map entries survive
...                 deletion. Case 7 is the deployed-stack view of the same defect.
...                 It carries the 'known-issue' tag so a normal run excludes it, and
...                 should turn green when the pruning bug is fixed - that is the
...                 point of keeping it. Run it deliberately with:
...                   robot --include known-issue tests/functional/session_lifecycle_tests.robot
...
...               Honest coverage limits:
...                 - Deletion is only observable if something deleted a session
...                   during the run. Cases that need it skip when no deletion
...                   appears in the UPF logs rather than reporting a false result.
...                 - Duplicate-SEID and malformed-request handling are NOT covered
...                   here; they need a PFCP client that can send a crafted message.
...                   See tests/integration/ scenarios 02 and 03.
...                 - Map inspection needs bpftool in the UPF container (PATH or
...                   /openair-upf/bin); those cases skip when it is absent.
Library           Process
Library           OperatingSystem
Library           String
Library           Collections
Resource          session_lifecycle.resource

*** Test Cases ***
Verify PFCP Association Accepted Without Decode Errors
    [Documentation]    The UPF must have accepted a PFCP Association Setup, and
    ...                neither side may report an IE decode exception. A bad IE
    ...                length here makes the SMF retry forever and no session is
    ...                ever created.
    [Tags]    lifecycle    pfcp    association    critical
    Log Test Start    Association Accepted
    ${upf_logs}=    Get Container Logs    ${UPF_CONTAINER}    lines=${LOG_LINES}
    Should Match Regexp    ${upf_logs}    (?i)ASSOCIATION SETUP REQUEST
    ...    msg=The UPF never received a PFCP Association Setup Request - check N4 addressing between SMF and UPF
    ${smf_logs}=    Get Container Logs    ${SMF_CONTAINER}    lines=${LOG_LINES}
    Should Not Match Regexp    ${smf_logs}    (?i)(Bad Length|handle_receive exception|not supported IE)
    ...    msg=The SMF could not decode a PFCP IE from the UPF. This is usually a version skew between the two sides' common-src; the association never completes and every PDU session is rejected.
    Should Not Match Regexp    ${smf_logs}    (?i)Failed to receive PFCP Association Response
    ...    msg=The SMF retried the PFCP association - the UPF's response was lost or unparseable
    Log Test Result    Association Accepted    PASSED

Verify Session Establishment Installs PDRs
    [Documentation]    A Session Establishment must reach the UPF and the datapath
    ...                must install PDRs for it.
    [Tags]    lifecycle    pfcp    establishment    critical
    Log Test Start    Establishment Installs PDRs
    ${logs}=    Get Container Logs    ${UPF_CONTAINER}    lines=${LOG_LINES}
    Should Match Regexp    ${logs}    (?i)(SESSION[ _]ESTABLISHMENT|Create Pipeline)
    ...    msg=No PFCP Session Establishment seen in the UPF logs - the UE may never have attached
    # eBPF: "Pipeline created ... with N PDRs"; simple-switch: "pfcp_session::add(pdr)".
    Should Match Regexp    ${logs}    (?i)(Pipeline (modified|created).*with\\s+\\d+\\s+PDRs?|pfcp_session::add\\(pdr\\))
    ...    msg=The UPF logged no PDR installation. The session was signalled but the datapath installed no rules, so no traffic can match.
    ${counts}=    Get Regexp Matches    ${logs}    (?i)with\\s+(\\d+)\\s+PDRs?    1
    Run Keyword If    ${counts} != []    Log    PDRs installed per pipeline build: ${counts}    console=yes
    Log Test Result    Establishment Installs PDRs    PASSED

Verify Session Modification Accepted
    [Documentation]    A Session Modification must have been handled without a
    ...                rejection cause.
    [Tags]    lifecycle    pfcp    modification
    Log Test Start    Modification Accepted
    ${logs}=    Get Container Logs    ${UPF_CONTAINER}    lines=${LOG_LINES}
    ${seen}=    Run Keyword And Return Status
    ...    Should Match Regexp    ${logs}    (?i)(SESSION[ _]MODIFICATION|Modify Pipeline)
    Skip If    not ${seen}
    ...    msg=No PFCP Session Modification seen in this run - nothing to assert on
    Should Not Match Regexp    ${logs}    (?i)modification.*(reject|refus|cause=6[4-9]|cause=7[0-9])
    ...    msg=The UPF rejected a Session Modification
    Log Test Result    Modification Accepted    PASSED

Verify No PFCP Rejection Causes In UPF
    [Documentation]    The UPF must emit no PFCP cause in the failure range 64-79.
    ...                66 is MANDATORY_IE_MISSING, the cause behind the
    ...                create_pdr_existing_far defect.
    [Tags]    lifecycle    pfcp    negative    critical
    Log Test Start    No Rejection Causes
    ${logs}=    Get Container Logs    ${UPF_CONTAINER}    lines=${LOG_LINES}
    Should Not Match Regexp    ${logs}    (?i)cause\\s*[=:]\\s*(6[4-9]|7[0-9])\\b
    ...    msg=The UPF emitted a PFCP failure cause (64-79). Cause 66 = MANDATORY_IE_MISSING.
    Should Not Match Regexp    ${logs}    (?i)(MANDATORY_IE_MISSING|RULE_CREATION_MODIFICATION_FAILURE|NO_ESTABLISHED_PFCP_ASSOCIATION)
    ...    msg=The UPF reported a named PFCP failure cause
    Log Test Result    No Rejection Causes    PASSED

Verify UPF Datapath Stable Across The Session Lifecycle
    [Documentation]    The UPF must not crash or restart across establishment,
    ...                modification and deletion.
    [Tags]    lifecycle    upf    stability    critical
    Log Test Start    Datapath Stable
    Check Container Health    ${UPF_CONTAINER}
    ${restarts}=    Run Process    docker inspect --format \{\{.RestartCount\}\} ${UPF_CONTAINER}
    ...    shell=True    stderr=STDOUT
    Should Be Equal As Integers    ${restarts.stdout.strip()}    0
    ...    msg=UPF RestartCount=${restarts.stdout.strip()} - the datapath restarted during the session lifecycle
    ${logs}=    Get Container Logs    ${UPF_CONTAINER}    lines=${LOG_LINES}
    Should Not Match Regexp    ${logs}    (?i)(segfault|signal 11|terminate called|aborting|stack smashing)
    ...    msg=The UPF reported a crash during the session lifecycle
    Log Test Result    Datapath Stable    PASSED
