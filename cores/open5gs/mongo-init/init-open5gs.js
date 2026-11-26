db = db.getSiblingDB('open5gs');

const BASE_IMSI = 208931234567891n; // starting IMSI
const NUM_UES = 100;

for (let i = 0n; i < NUM_UES; i++) {
    const imsi = (BASE_IMSI + i).toString();

    db.subscribers.insertOne({
        imsi: imsi,
        imeisv: "4370816125816151",
        ambr: {
            downlink: { value: 1, unit: 3 },
            uplink: { value: 1, unit: 3 }
        },
        schema_version: 1,
        msisdn: [],
        mme_host: [],
        mme_realm: [],
        purge_flag: [],
        access_restriction_data: 32,
        subscriber_status: 0,
        operator_determined_barring: 0,
        network_access_mode: 0,
        subscribed_rau_tau_timer: 12,
        security: {
            k: "465B5CE8B199B49FAA5F0A2EE238A6BC",
            amf: "8000",
            op: null,
            opc: "E8ED289DEBA952E4283B54E88E6183CA",
            sqn: NumberLong(0)
        },
        slice: [
            {
                sst: 1,
                default_indicator: true,
                sd: "010203",
                session: [
                    {
                        name: "internet",
                        type: 1,
                        pcc_rule: [],
                        ambr: {
                            downlink: { value: 1, unit: 3 },
                            uplink: { value: 1, unit: 3 }
                        },
                        qos: {
                            index: 9,
                            arp: {
                                priority_level: 8,
                                pre_emption_capability: 1,
                                pre_emption_vulnerability: 1
                            }
                        }
                    }
                ]
            }
        ]
    });

    print(`Inserted UE with IMSI ${imsi}`);
}











// db = db.getSiblingDB('open5gs');

// db.subscribers.insertMany([
// {
//   imsi: "208931234567891",
//   imeisv: "4370816125816151",
//   ambr: {
//     downlink: { value: 1, unit: 3 },
//     uplink: { value: 1, unit: 3 }
//   },
//   schema_version: 1,
//   msisdn: [],
//   imeisv: "4370816125816151",
//   mme_host: [],
//   mme_realm: [],
//   purge_flag: [],
//   access_restriction_data: 32,
//   subscriber_status: 0,
//   operator_determined_barring: 0,
//   network_access_mode: 0,
//   subscribed_rau_tau_timer: 12,
//   security: {
//     k: "465B5CE8B199B49FAA5F0A2EE238A6BC",
//     amf: "8000",
//     op: null,
//     opc: "E8ED289DEBA952E4283B54E88E6183CA",
//     sqn: NumberLong(0)
//   },
//   slice: [
//     {
//       sst: 1,
//       default_indicator: true,
//       sd: "010203",
//       session: [
//         {
//           name: "internet",
//           type: 1,
//           pcc_rule: [],
//           ambr: {
//             downlink: { value: 1, unit: 3 },
//             uplink: { value: 1, unit: 3 }
//           },
//           qos: {
//             index: 9,
//             arp: {
//               priority_level: 8,
//               pre_emption_capability: 1,
//               pre_emption_vulnerability: 1
//             }
//           }
//         }
//       ]
//     }
//   ]
// }
// ]);
