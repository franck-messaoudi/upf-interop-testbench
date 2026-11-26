*** Settings ***
Documentation     Variables and keywords shared by session_lifecycle_tests.robot and
...               tests/datapath/*/session_lifecycle_*_tests.robot.
Library           Process
Library           OperatingSystem
Library           String
Library           Collections
Resource          ../resources/common.resource

*** Variables ***
${PROVIDER}                 oai
${UPF_CONTAINER}            oai-upf
${SMF_CONTAINER}            oai-smf
${UE_CONTAINER}             ue1
${DN_CONTAINER}             oai-ext-dn
${UE_INTERFACE}             uesimtun0
${LOG_LINES}                all

*** Keywords ***
