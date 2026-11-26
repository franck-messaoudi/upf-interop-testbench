*** Settings ***
Documentation     deep-inspect: drive every UPF interaction we can trigger from a
...               running stack, and check each one from three sides.
...
...               wire      the N4 (PFCP) and N3 (GTP-U) messages, captured on the
...                         host and decoded: right message, right SEID/TEID,
...                         answered, cause "Request accepted".
...               datapath  the UPF eBPF maps (bpftool inside the UPF container):
...                         state installed for the new session, nothing left
...                         behind for the old one.
...               traffic   the data plane still forwards (ping DN -> UE).
...
...               Actions, in order: N4 heartbeat, steady-state session audit,
...               N3 TEID check, PDU session release + re-establishment, feature
...               rules, a second PDU session on the same DNN, GTP-U echo, a G-PDU
...               with an unknown TEID, UE deregistration + re-registration, UPF
...               restart + N4 re-association, and a whole-run PFCP audit.
...
...               Opt-in and disruptive: it releases sessions and restarts the UE
...               and the UPF. Run it only when asked: ./testbench test deep-inspect
...               It is never part of the default suites or the matrix, and it does
...               not exclude 'known-issue' cases.
...
...               Output, next to log.html: timeline.html (ladder diagram of every
...               step with its PFCP/GTP-U messages and eBPF map state),
...               n4-n3.pcap (open in Wireshark) and interactions.json.
Library           Process
Library           Collections
Library           UpfInspector.py    upf=${UPF_CONTAINER}    ue=${UE_CONTAINER}    dn=${DN_CONTAINER}    gnb=${GNB_CONTAINER}
Resource          ../resources/common.resource
Suite Setup       Start Deep Inspection
Suite Teardown    Finish Deep Inspection

*** Variables ***
${PROVIDER}             oai
${UPF_CONTAINER}        oai-upf
${UE_CONTAINER}         ue1
${GNB_CONTAINER}        gnb
${DN_CONTAINER}         oai-ext-dn
${FEAT_QER}             no
${FEAT_URR}             no
${FEAT_BAR}             no
${FEAT_MAR}             no
${FEAT_FR}              no
${FEAT_ETH}             no
${HEARTBEAT_WAIT}       45
${N4_TIMEOUT}           30
${UE_TIMEOUT}           90

*** Test Cases ***
01 N4 Heartbeat Is Answered
    [Documentation]    A PFCP Heartbeat Request (either peer) gets a Heartbeat
    ...                Response with the same sequence number, and the UPF's
    ...                messages carry its Recovery Time Stamp.
    [Tags]    n4    heartbeat
    Mark Step    N4 heartbeat
    ${req}    ${rsp}=    Pfcp Exchange    1    timeout=${HEARTBEAT_WAIT}
    ${ies}=    Count Ies    ${rsp}
    Dictionary Should Contain Key    ${ies}    Recovery Time Stamp
    ...    msg=Heartbeat Response carries no Recovery Time Stamp IE

02 Active Session State Is Consistent
    [Documentation]    For the UE's active session, every per-session eBPF map
    ...                holds an entry for the same SEID: UE IP lookup, PDR list,
    ...                PDR/FAR rules, feature flags.
    [Tags]    datapath    maps
    Mark Step    Steady-state session audit
    ${s}=    Wait For Active Session    ${UE_TIMEOUT}
    ${entry}=    Ue Ip Entry    ${s}[address]
    Should Not Be Equal    ${entry}    ${None}
    ...    msg=session_by_ue_ip_map has no entry for the UE IP ${s}[address]: downlink cannot be forwarded
    ${seid}=    Set Variable    ${entry}[seid]
    Set Suite Variable    ${SEID}    ${seid}
    Note    UE ${s}[address] -> SEID ${seid}, TEID UL ${entry}[teid_ul] DL ${entry}[teid_dl]
    ${snap}=    Map Snapshot
    FOR    ${map}    IN    pdrs_per_session_map    rules_match_pdr_map    session_rules_enabled_map
        Dictionary Should Contain Key    ${snap}[${map}]    ${{str($seid)}}
        ...    msg=${map} has no entry for SEID ${seid} (maps: ${snap})
    END

03 N3 Traffic Uses The Session TEIDs
    [Documentation]    Ping DN -> UE. Uplink G-PDUs must arrive on the UPF's own
    ...                TEID (the one in session_by_ue_ip_map); downlink G-PDUs
    ...                must leave on a gNB TEID the SMF gave the UPF in Outer
    ...                Header Creation. The gNB TEIDs are only known from N4, so
    ...                a capture that started after the session was set up
    ...                checks the uplink side only.
    [Tags]    n3    gtpu    datapath
    Mark Step    N3 data plane
    ${s}=    Wait For Active Session    ${UE_TIMEOUT}
    ${entry}=    Ue Ip Entry    ${s}[address]
    ${got}=    Ping Ue    ${s}[address]    5
    Should Be True    ${got} > 0    msg=No reply from the UE ${s}[address]
    Sleep    1s
    ${gpdus}=    Gtp Messages    255
    ${dl}    ${ul}=    Split Gpdus    ${gpdus}
    Should Not Be Empty    ${dl}    msg=no downlink G-PDU from the UPF on N3
    Should Not Be Empty    ${ul}    msg=no uplink G-PDU towards the UPF on N3
    ${ul_ok}=    Any Teid Matches    ${ul}    ${entry}[teid_ul]
    Note    ${got}/5 replies; ${dl.__len__()} DL G-PDUs (TEID ${dl[0]['teid']}) and ${ul.__len__()} UL (TEID ${ul[0]['teid']}); UPF N3 address ${ul[0]['dst']}
    Set Suite Variable    ${UPF_N3_IP}    ${ul[0]['dst']}
    Should Be True    ${ul_ok}    msg=uplink G-PDUs use TEID ${ul[0]['teid']}, the UPF map says ${entry}[teid_ul]
    ${gnb}=    Gnb Teids
    IF    $gnb
        ${dl_ok}=    Evaluate    $dl[0]['teid'] in $gnb
        Should Be True    ${dl_ok}    msg=downlink G-PDUs use TEID ${dl[0]['teid']}; the SMF asked for ${gnb}
    ELSE
        Note    downlink TEID ${dl[0]['teid']} not cross-checked: the session was set up before the capture started (checked again by test 04)
    END

04 PDU Session Release And Re-establishment
    [Documentation]    Release the UE's PDU session. The SMF must delete it on N4
    ...                (accepted), the UPF must drop every map entry of the old
    ...                SEID, and the new session (UERANSIM re-requests it, or we
    ...                do) must be established and modified on N4, mapped, and
    ...                forward traffic.
    [Tags]    n4    lifecycle    datapath
    ${s}=    Wait For Active Session    ${UE_TIMEOUT}
    ${old}=    Ue Ip Entry    ${s}[address]
    ${start}=    Mark Step    PDU session release (PSI ${s}[id], SEID ${old}[seid])
    Release Pdu Session    ${s}[id]
    Pfcp Exchange    54    timeout=${N4_TIMEOUT}    since=${start}    seid=${old}[seid]
    ${start}=    Mark Step    PDU session re-establishment
    ${auto}=    Run Keyword And Return Status    Wait For Pfcp    50    timeout=15    since=${start}
    IF    not ${auto}
        Note    UE did not re-request the session: requesting it
        Establish Pdu Session Like    ${s}
    END
    ${req}    ${rsp}=    Pfcp Exchange    50    timeout=${N4_TIMEOUT}    since=${start}
    Set Suite Variable    ${ESTABLISHMENT}    ${req}
    Pfcp Exchange    52    timeout=${N4_TIMEOUT}    since=${start}
    ${new}=    Wait For Active Session    ${UE_TIMEOUT}
    Sleep    1s
    ${entry}=    Ue Ip Entry    ${new}[address]
    Should Not Be Equal    ${entry}    ${None}    msg=new session ${new}[address] is not in session_by_ue_ip_map
    Should Not Be Equal As Integers    ${entry}[seid]    ${old}[seid]    msg=UE IP still points at the deleted SEID ${old}[seid]
    ${seids}=    Seids In Maps
    Note    SEIDs in the eBPF maps after release: ${seids} (old ${old}[seid], new ${entry}[seid])
    Should Not Contain    ${seids}    ${old}[seid]    msg=stale eBPF state: maps still hold the deleted SEID ${old}[seid]
    Mark Step    N3 traffic on the new session (SEID ${entry}[seid])
    ${got}=    Ping Ue    ${new}[address]
    Should Be True    ${got} > 0    msg=no traffic on the re-established session
    Sleep    1s
    ${gpdus}=    Gtp Messages    255
    ${dl}    ${ul}=    Split Gpdus    ${gpdus}
    Should Not Be Empty    ${dl}    msg=no downlink G-PDU on N3 for the new session
    Should Not Be Empty    ${ul}    msg=no uplink G-PDU on N3 for the new session
    ${gnb}=    Gnb Teids    ${entry}[seid]
    Note    new session: UL TEID ${ul[-1]['teid']} (map ${entry}[teid_ul]), DL TEID ${dl[-1]['teid']} (SMF Outer Header Creation ${gnb})
    ${ul_ok}=    Any Teid Matches    ${ul}    ${entry}[teid_ul]
    Should Be True    ${ul_ok}    msg=uplink G-PDUs use TEID ${ul[-1]['teid']}, the UPF map says ${entry}[teid_ul]
    ${dl_ok}=    Evaluate    $dl[-1]['teid'] in $gnb
    Should Be True    ${dl_ok}    msg=downlink G-PDUs use TEID ${dl[-1]['teid']}; the SMF asked for ${gnb} (Outer Header Creation)

05 Feature Rules Reach The Datapath
    [Documentation]    The rules the SMF sent in the Session Establishment Request
    ...                (Create PDR/FAR/QER/URR/BAR/MAR) and the per-session
    ...                feature flags in session_rules_enabled_map agree with the
    ...                features selected for the run.
    [Tags]    n4    features    datapath
    Mark Step    Feature rules
    Variable Should Exist    ${ESTABLISHMENT}    msg=needs the establishment captured by test 04
    ${ies}=    Count Ies    ${ESTABLISHMENT}
    Note    Establishment Request rules: ${ies}
    Dictionary Should Contain Key    ${ies}    Create PDR    msg=no Create PDR in the Establishment Request
    Dictionary Should Contain Key    ${ies}    Create FAR    msg=no Create FAR in the Establishment Request
    ${s}=    Wait For Active Session    ${UE_TIMEOUT}
    ${entry}=    Ue Ip Entry    ${s}[address]
    ${flags}=    Session Flags    ${entry}[seid]
    Should Not Be Equal    ${flags}    ${None}    msg=no session_rules_enabled_map entry for SEID ${entry}[seid]
    Note    session_rules_enabled_map[SEID ${entry}[seid]] = ${flags}
    ${not_checked}=    Create List
    FOR    ${feat}    ${flag}    ${ie}    IN
    ...    QER    qer_enabled    Create QER
    ...    URR    urr_enabled    Create URR
    ...    BAR    bar_enabled    Create BAR
    ...    MAR    mar_enabled    Create MAR
        ${selected}=    Set Variable    ${FEAT_${feat}}
        ${sent}=    Evaluate    $ie in $ies
        IF    '${selected}' == 'yes' and ${sent}
            Should Be Equal As Integers    ${flags}[${flag}]    1
            ...    msg=${feat} is enabled and the SMF sent ${ie}, but ${flag}=0 for the session
        ELSE IF    '${selected}' == 'yes'
            Append To List    ${not_checked}    ${feat} (SMF sent no ${ie})
        ELSE
            Should Be Equal As Integers    ${flags}[${flag}]    0
            ...    msg=${feat} is not selected for this run but ${flag}=1 for the session
        END
    END
    IF    $not_checked    Note    Selected but not exercised by this SMF: ${not_checked}

06 Second PDU Session Does Not Break The First
    [Documentation]    Open a second PDU session on the same slice and DNN, then
    ...                release it. The first session must keep its UE IP mapping
    ...                and keep forwarding. (Two sessions that get the same UE IP
    ...                must not overwrite or delete each other's lookup entry.)
    [Tags]    n4    lifecycle    multi-session    datapath
    ${first}=    Wait For Active Session    ${UE_TIMEOUT}
    ${before}=    Ue Ip Entry    ${first}[address]
    ${start}=    Mark Step    Second PDU session on the same DNN
    Establish Pdu Session Like    ${first}
    Pfcp Exchange    50    timeout=${N4_TIMEOUT}    since=${start}
    ${second}=    Wait For Active Session    ${UE_TIMEOUT}    exclude=${{[$first['id']]}}
    Note    first PSI ${first}[id] ${first}[address] (SEID ${before}[seid]); second PSI ${second}[id] ${second}[address]
    IF    '${second}[address]' == '${first}[address]'
        Note    the SMF gave both sessions the same UE IP ${first}[address]
    END
    Map Snapshot
    ${start}=    Mark Step    Release the second session
    Release Pdu Session    ${second}[id]
    Pfcp Exchange    54    timeout=${N4_TIMEOUT}    since=${start}
    Sleep    2s
    Map Snapshot
    ${after}=    Ue Ip Entry    ${first}[address]
    ${got}=    Ping Ue    ${first}[address]
    Note    after release: UE IP entry ${after}, ${got}/3 ping replies on the first session
    Should Not Be Equal    ${after}    ${None}    values=False
    ...    msg=releasing the second session (same UE IP ${second}[address]) removed the first session's UE IP mapping (${first}[address], SEID ${before}[seid]): its downlink is dead
    Should Be Equal As Integers    ${after}[seid]    ${before}[seid]    values=False
    ...    msg=UE IP ${first}[address] now points at SEID ${after}[seid], not the first session's ${before}[seid]
    Should Be True    ${got} > 0    msg=the first session stopped forwarding after the second was released
    [Teardown]    Restore UE Session

07 GTP-U Echo Is Answered
    [Documentation]    A GTP-U Echo Request sent from the gNB to the UPF N3 address gets an Echo
    ...                Response with the same sequence number (TS 29.281 7.2.1).
    [Tags]    n3    gtpu
    Variable Should Exist    ${UPF_N3_IP}    msg=needs the UPF N3 address found by test 03
    ${start}=    Mark Step    GTP-U echo
    ${pkt}=    Gtp Echo Request    ${0x4242}
    Send Udp    ${GNB_CONTAINER}    ${UPF_N3_IP}    2152    ${pkt}
    ${rsp}=    Wait For Gtp    2    timeout=5    since=${start}
    Should Not Be Equal    ${rsp}    ${None}    msg=the UPF (${UPF_N3_IP}) sent no GTP-U Echo Response
    Should Be Equal As Integers    ${rsp}[seq]    ${0x4242}    msg=Echo Response sequence ${rsp}[seq] != request 0x4242

08 Unknown TEID Is Dropped And Reported
    [Documentation]    A G-PDU with a TEID no session owns must not be forwarded
    ...                and the UPF must stay up. TS 29.281 7.3.1: the UPF should
    ...                answer with a GTP-U Error Indication.
    [Tags]    n3    gtpu    negative
    Variable Should Exist    ${UPF_N3_IP}    msg=needs the UPF N3 address found by test 03
    ${start}=    Mark Step    G-PDU with an unknown TEID
    ${s}=    Wait For Active Session    ${UE_TIMEOUT}
    ${pkt}=    Gtp Gpdu    ${0x0DEADBEE}    ${s}[address]    192.168.72.135
    Send Udp    ${GNB_CONTAINER}    ${UPF_N3_IP}    2152    ${pkt}
    ${err}=    Wait For Gtp    26    timeout=5    since=${start}
    ${state}=    Container Restarts    ${UPF_CONTAINER}
    Should Be Equal    ${state.split()[1]}    running    msg=UPF is not running after an unknown-TEID G-PDU
    ${got}=    Ping Ue    ${s}[address]
    Should Be True    ${got} > 0    msg=data plane broken after an unknown-TEID G-PDU
    Should Not Be Equal    ${err}    ${None}    msg=UPF stayed up but sent no GTP-U Error Indication for TEID 0x0deadbee
    Note    Error Indication sent for the unknown TEID

09 UE Deregistration And Re-registration
    [Documentation]    UE switch-off deregistration: the session must be deleted on
    ...                N4 and its eBPF state removed. After the UE restarts it must
    ...                register, get a session (Establishment + Modification on N4)
    ...                and forward traffic.
    [Tags]    n4    lifecycle    registration    disruptive
    ${s}=    Wait For Active Session    ${UE_TIMEOUT}
    ${old}=    Ue Ip Entry    ${s}[address]
    ${start}=    Mark Step    UE deregistration (switch-off)
    Deregister Ue
    Pfcp Exchange    54    timeout=${N4_TIMEOUT}    since=${start}    seid=${old}[seid]
    Sleep    2s
    ${seids}=    Seids In Maps
    Should Not Contain    ${seids}    ${old}[seid]    msg=stale eBPF state after deregistration: SEID ${old}[seid] still in the maps
    ${start}=    Mark Step    UE re-registration
    Restart Container    ${UE_CONTAINER}
    Pfcp Exchange    50    timeout=${UE_TIMEOUT}    since=${start}
    Pfcp Exchange    52    timeout=${N4_TIMEOUT}    since=${start}
    ${new}=    Wait For Active Session    ${UE_TIMEOUT}
    Sleep    1s
    ${got}=    Ping Ue    ${new}[address]
    Map Snapshot
    Should Be True    ${got} > 0    msg=no traffic after re-registration

10 UPF Restart And N4 Re-association
    [Documentation]    Restart the UPF. An Association Setup must be exchanged and
    ...                accepted, heartbeats must resume, and once the UE re-attaches
    ...                the data plane must work again. Records whether the SMF
    ...                restored the session on its own.
    [Tags]    n4    association    restart    disruptive
    ${start}=    Mark Step    UPF restart
    Restart Container    ${UPF_CONTAINER}
    ${req}    ${rsp}=    Pfcp Exchange    5    timeout=90    since=${start}
    Note    Association Setup initiated by ${req}[src]
    Map Snapshot
    ${start}=    Mark Step    Session after the UPF restart
    ${restored}=    Run Keyword And Return Status    Wait For Pfcp    50    timeout=20    since=${start}
    IF    not ${restored}
        Note    the SMF did not re-establish the session on the new association: restarting the UE
        Restart Container    ${UE_CONTAINER}
        Pfcp Exchange    50    timeout=${UE_TIMEOUT}    since=${start}
    ELSE
        Note    the SMF restored the session on the new association
    END
    ${new}=    Wait For Active Session    ${UE_TIMEOUT}
    Sleep    2s
    ${got}=    Ping Ue    ${new}[address]
    Map Snapshot
    Should Be True    ${got} > 0    msg=no traffic after the UPF restart
    Pfcp Exchange    1    timeout=${HEARTBEAT_WAIT}    since=${start}

11 Every PFCP Request Was Answered And Accepted
    [Documentation]    Over the whole capture: every PFCP request got a response
    ...                and no response carried a rejection cause. Response times
    ...                per message type go to timeline.html. A request for a SEID
    ...                the UPF never allocated, answered "Session context not
    ...                found", is the peer's error and is noted, not failed.
    [Tags]    n4    audit
    Mark Step    Whole-run PFCP audit
    ${unanswered}    ${rejected}    ${latency}    ${peer}=    Unanswered And Rejected
    FOR    ${p}    IN    @{peer}
        Note    peer error, not the UPF: ${p}[name] for SEID ${p}[request_seid], which the UPF never allocated, answered cause ${p}[cause] (Session context not found) - correct
    END
    ${est}=    Pfcp Messages    50    since=0
    ${nonzero}=    Evaluate    sorted({p['seid'] for p in $est if p.get('seid')})
    IF    $nonzero
        Note    observation: Session Establishment Requests carry header SEID ${nonzero} (TS 29.244 expects 0 in this message)
    END
    FOR    ${name}    ${values}    IN    &{latency}
        ${avg}=    Evaluate    round(sum($values) / len($values), 1)
        ${max}=    Evaluate    round(max($values), 1)
        Note    ${name}: ${values.__len__()} answered, avg ${avg} ms, max ${max} ms
    END
    ${u}=    Evaluate    [f"{p['name']} seq {p['seq']} {p['src']}->{p['dst']}" for p in $unanswered]
    ${r}=    Evaluate    [f"{p['name']} cause {p['cause']}" for p in $rejected]
    Should Be Empty    ${u}    msg=PFCP requests with no response: ${u}
    Should Be Empty    ${r}    msg=PFCP responses with a rejection cause: ${r}

*** Keywords ***
Start Deep Inspection
    Check Container Is Running    ${UPF_CONTAINER}
    Check Container Is Running    ${UE_CONTAINER}
    Start Capture    ${OUTPUT DIR}
    Map Snapshot    Start

Finish Deep Inspection
    Run Keyword And Ignore Error    Restore UE Session
    Mark Step    End
    Run Keyword And Ignore Error    Map Snapshot
    Stop Capture
    Write Report    deep-inspect ${PROVIDER}

Restore UE Session
    [Documentation]    Leave the UE with one working session: release all and let
    ...                UERANSIM re-request its configured one, else restart it.
    Release All Pdu Sessions
    Sleep    5s
    ${ok}=    Run Keyword And Return Status    UE Forwards
    IF    not ${ok}
        Restart Container    ${UE_CONTAINER}
        Wait Until Keyword Succeeds    ${UE_TIMEOUT}s    5s    UE Forwards
    END

UE Forwards
    ${s}=    Wait For Active Session    30
    ${got}=    Ping Ue    ${s}[address]    2
    Should Be True    ${got} > 0
