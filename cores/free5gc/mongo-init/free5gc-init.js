db = db.getSiblingDB('free5gc');

const BASE_IMSI = "208930000000001";  // starting IMSI
const NUM_UES   = 100;

const TENANT_ID = "5d1a36da-3b92-4105-827f-dfd587a76355";
const PLMN      = "20893";

// helper function to add i to a numeric string safely
function addToStringNumber(strNum, increment) {
    let carry = increment;
    let result = '';
    for (let i = strNum.length - 1; i >= 0; i--) {
        let digit = parseInt(strNum[i], 10) + carry;
        carry = Math.floor(digit / 10);
        result = (digit % 10) + result;
    }
    if (carry > 0) result = carry + result;
    return result;
}

for (let i = 0; i < NUM_UES; i++) {

    // const imsi = (BASE_IMSI + i).toString();
    // const ueId = "imsi-" + imsi;

    const imsi = addToStringNumber(BASE_IMSI, i);
    const ueId = "imsi-" + imsi;
    print("Creating UE: " + ueId);


    /* ===============================
       policyData.ues.amData
    =============================== */
    db.getCollection("policyData.ues.amData").insertOne({
        subscCats: ["free5gc"],
        ueId: ueId
    });

    /* ===============================
       policyData.ues.smData
    =============================== */
    db.getCollection("policyData.ues.smData").insertOne({
        ueId: ueId,
        smPolicySnssaiData: {
            "01010203": {
                snssai: { sst: 1, sd: "010203" },
                smPolicyDnnData: {
                    "internet": { dnn: "internet" }
                }
            },
            "01112233": {
                snssai: { sst: 1, sd: "112233" },
                smPolicyDnnData: {
                    "internet": { dnn: "internet" }
                }
            }
        }
    });

    /* ===============================
       authenticationSubscription
    =============================== */
    db.getCollection("subscriptionData.authenticationData.authenticationSubscription").insertOne({
        ueId: ueId,
        tenantId: TENANT_ID,
        authenticationMethod: "5G_AKA",
        encPermanentKey: "8baf473f2f8fd09487cccbd7097c6862",
        encOpcKey: "8e27b6af0e692e750f32667a3b14605d",
        authenticationManagementField: "8000",
        sequenceNumber: {
            sqn: "000000000023",
            sqnScheme: "GENERAL"
        }
    });

    /* ===============================
       webAuthenticationSubscription
    =============================== */
    db.getCollection("subscriptionData.authenticationData.webAuthenticationSubscription").insertOne({
        ueId: ueId,
        tenantId: TENANT_ID,
        authenticationMethod: "5G_AKA",
        authenticationManagementField: "8000",
        sequenceNumber: "000000000023",
        opc: {
            encryptionKey: 0,
            encryptionAlgorithm: 0,
            opcValue: "8e27b6af0e692e750f32667a3b14605d"
        },
        permanentKey: {
            permanentKeyValue: "8baf473f2f8fd09487cccbd7097c6862",
            encryptionKey: 0,
            encryptionAlgorithm: 0
        },
        milenage: {
            op: {
                opValue: "",
                encryptionKey: 0,
                encryptionAlgorithm: 0
            }
        }
    });

    /* ===============================
       identityData
    =============================== */
    db.getCollection("subscriptionData.identityData").insertOne({
        ueId: ueId,
        gpsi: "msisdn-"
    });

    /* ===============================
       provisionedData.amData
    =============================== */
    db.getCollection("subscriptionData.provisionedData.amData").insertOne({
        ueId: ueId,
        tenantId: TENANT_ID,
        servingPlmnId: PLMN,
        gpsis: ["msisdn-"],
        subscribedUeAmbr: {
            uplink: "1 Gbps",
            downlink: "2 Gbps"
        },
        nssai: {
            defaultSingleNssais: [
                { sst: 1, sd: "010203" }
            ],
            singleNssais: [
                { sst: 1, sd: "112233" }
            ]
        }
    });

    /* ===============================
       provisionedData.smData
    =============================== */
    ["010203", "112233"].forEach(sd => {

        db.getCollection("subscriptionData.provisionedData.smData").insertOne({
            ueId: ueId,
            servingPlmnId: PLMN,
            singleNssai: {
                sst: 1,
                sd: sd
            },
            dnnConfigurations: {
                "internet": {
                    pduSessionTypes: {
                        defaultSessionType: "IPV4",
                        allowedSessionTypes: ["IPV4"]
                    },
                    sscModes: {
                        defaultSscMode: "SSC_MODE_1",
                        allowedSscModes: ["SSC_MODE_2", "SSC_MODE_3"]
                    },
                    "5gQosProfile": {
                        "5qi": sd === "010203" ? 9 : 8,
                        arp: {
                            priorityLevel: 8,
                            preemptCap: "",
                            preemptVuln: ""
                        },
                        priorityLevel: 8
                    },
                    sessionAmbr: {
                        uplink: "1000 Mbps",
                        downlink: "1000 Mbps"
                    }
                }
            }
        });
    });

    /* ===============================
       smfSelectionSubscriptionData
    =============================== */
    db.getCollection("subscriptionData.provisionedData.smfSelectionSubscriptionData").insertOne({
        ueId: ueId,
        servingPlmnId: PLMN,
        subscribedSnssaiInfos: {
            "01010203": { dnnInfos: [{ dnn: "internet" }] },
            "01112233": { dnnInfos: [{ dnn: "internet" }] }
        }
    });

}
