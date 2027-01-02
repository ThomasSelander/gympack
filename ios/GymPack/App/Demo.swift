#if DEBUG
    import SwiftUI

    // Kun for lokale UI-tester. Ingen innlogging, nettverk eller skriving til brukerens lagring.
    @MainActor enum Demo {
        static func launch(_ store: AppStore) -> Bool {
            let arguments = ProcessInfo.processInfo.arguments
            guard arguments.contains("-gympack-fixture") else { return false }
            if arguments.contains("-launch-screen") { return true }
            load(store)
            if arguments.contains("-garmin") {
                var docs = store.docs
                if let index = docs.firstIndex(where: { $0.path == "workouts/ada/items/ada0" }) {
                    var data = docs[index].data
                    data["src"] = "garmin"
                    data["elev"] = 81
                    docs[index] = Doc(path: "workouts/ada/items/g13", data: data)
                    docs.append(Doc(path: "data/users/ada/garmin-g13", data: [
                        "avgHR": 151, "maxHR": 180, "kcal": 318, "zone3": 127
                    ]))
                }
                for i in 0..<14 {
                    let day = Day.plus(HealthText.serverDay(), -i)
                    docs.append(Doc(path: "data/users/ada/garmin-\(day)", data: [
                        "day": .string(day), "restHR": .number(Double(51 + i % 6)),
                        "hrv": .number(Double(68 - i % 5)), "battery": 78, "stress": 25, "vo2_generic": 48
                    ]))
                }
                store.fixture(docs, id: "ada", health: [
                    "on": true, "share": false, "auto": true, "garmin": true, "insights": true,
                    "garmin_at": .string(ISO8601DateFormatter().string(from: Date()))
                ])
            }
            if arguments.contains("-empty") { store.fixture(store.players, id: "ada") }
            if arguments.contains("-login") { store.phase = .login }
            if arguments.contains("-profile") { store.phase = .profile }
            if arguments.contains("-join") { store.phase = .join }
            if arguments.contains("-meals") { store.tab = .meals }
            if arguments.contains("-health") { store.tab = .body }
            if arguments.contains("-chat") { store.tab = .chat }
            if arguments.contains("-training") { store.tab = .training }
            return true
        }

        static func load(_ store: AppStore) {
            let today = Day.key()
            let start = Day.plus(Day.monday(today), -70)
            var rows = [
                Doc(path: "config/season", data: ["start": .string(start), "end": .string(Day.plus(today, 98))])
            ]
            let group = [("ada", "Ada", "oransje"), ("mika", "Mika", "turkis"), ("liv", "Liv", "lilla")]
            for (index, person) in group.enumerated() {
                let (id, name, color) = person
                rows.append(
                    Doc(
                        path: "players/" + id,
                        data: ["name": .string(name), "color": .string(color), "joined": .number(Double(index))]))
                for i in 0..<(32 - index * 3) {
                    let day = Day.plus(today, -(i * 2 + index))
                    let value: Fields = [
                        "day": .string(day), "time": "09:30", "sec": 1830, "sport": "lop", "km": 5.4, "eff": 4,
                        "title": i == 0 ? "Morgentur langs elva" : "Rolig løpetur",
                        "created": .number(Date.millis - Double(i * 2 + index) * 86_400_000 - 900_000),
                        "route":
                            "10,74 20,64 15,40 18,36 33,42 39,30 41,33 49,22 70,18 75,26 88,24 91,34 72,50 66,60 53,63 38,82 20,68 10,74",
                    ]
                    rows.append(Doc(path: "workouts/\(id)/items/\(id)\(i)", data: value))
                }
                for j in 0..<7 {
                    let day = Day.plus(HealthText.serverDay(), -j)
                    rows.append(
                        Doc(
                            path: "health/\(id)/items/\(day)",
                            data: [
                                "day": .string(day), "steps": .number(Double(6832 + (j * 2341 + index * 1711) % 6500)),
                                "sleep": .number(Double(26400 + j * 245)), "score": 84, "goal": 10000,
                            ]))
                    let measurement = Day.plus(today, -j * 14)
                    rows.append(
                        Doc(
                            path: "measures/\(id)/items/\(j)",
                            data: [
                                "m": "k5", "day": .string(measurement),
                                "v": .number(Double(1442 + j * 27 + index * 36)),
                            ]))
                }
            }
            rows.append(
                Doc(
                    path: "meals/ada/items/dinner",
                    data: [
                        "photo": "demo.jpg", "day": .string(today), "title": "Taco med bønner og avokado",
                        "created": .number(Date.millis),
                    ]))
            rows.append(
                Doc(
                    path: "comments/liv/items/nice",
                    data: ["meal": "dinner", "text": "Dette må vi lage sammen!", "t": .number(Date.millis)]))
            rows.append(Doc(path: "likes/mika", data: ["ada0": true, "dinner": true]))
            for (i, pair) in [
                ("liv", "Blir dere med på en tur på søndag?"), ("ada", "Ja! Skal vi møtes ved brua?"),
                ("mika", "Klokka ti passer bra for meg."),
            ].enumerated() {
                rows.append(
                    Doc(
                        path: "chat/\(pair.0)/\(today.prefix(7))/\(i)",
                        data: ["t": .number(Date.millis - 180000 + Double(i * 60000)), "text": .string(pair.1)]))
            }
            store.fixture(
                rows, id: "ada", health: ["on": true, "share": false, "auto": false, "garmin": false, "apple": false])
        }

        static let image: Data = {
            let sample = ZStack {
                Color(rgb: 0xFCE4B1)
                Text("🌮").font(.system(size: 190))
            }.frame(width: 600, height: 380)
            let renderer = ImageRenderer(content: AnyView(sample))
            #if os(iOS)
                return renderer.uiImage?.jpegData(compressionQuality: 0.9) ?? Data()
            #else
                return renderer.nsImage?.tiffRepresentation ?? Data()
            #endif
        }()
    }
#endif
