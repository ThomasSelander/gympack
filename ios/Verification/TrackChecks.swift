import Foundation

func trackChecks() throws {
    workoutDraftChecks()
    let points = (0...5).map { i in
        "<trkpt lat=\"60.00\(i)\" lon=\"10\"><ele>\(i * 2)</ele><time>2026-10-24T12:0\(i):00Z</time></trkpt>"
    }.joined()
    let gpx = try TrackImport.parse(
        Data(
            """
            <gpx xmlns="http://www.topografix.com/GPX/1/1"><trk><name>Løpetur</name><type>running</type>
            <trkseg>\(points)</trkseg></trk></gpx>
            """.utf8))
    precondition(gpx.sport == "lop" && gpx.title == "Løpetur")
    precondition(gpx.seconds == 300 && abs(gpx.kilometers - 0.556) < 0.001)
    precondition(gpx.elevation == 10 && gpx.start != nil)
    precondition(gpx.route == "50.0,100.0 50.0,80.0 50.0,60.0 50.0,40.0 50.0,20.0 50.0,0.0")

    let tcx = try TrackImport.parse(
        Data(
            """
            <TrainingCenterDatabase><Activities><Activity Sport="Biking">
              <Lap><DistanceMeters>5200</DistanceMeters><TotalTimeSeconds>901</TotalTimeSeconds>
              <Track><Trackpoint><DistanceMeters>1234</DistanceMeters></Trackpoint></Track></Lap>
              <Lap><DistanceMeters>3000</DistanceMeters><TotalTimeSeconds>610</TotalTimeSeconds></Lap>
            </Activity></Activities></TrainingCenterDatabase>
            """.utf8))
    precondition(tcx.sport == "sykkel" && tcx.seconds == 1511 && tcx.kilometers == 8.2 && tcx.route == nil)
    for invalid in ["", "<gpx/>", "<gpx><trkpt>", "<Lap><TotalTimeSeconds>inf</TotalTimeSeconds></Lap>"] {
        do {
            _ = try TrackImport.parse(Data(invalid.utf8))
            preconditionFailure("Ugyldig spor ble godtatt")
        } catch TrackImport.Failure.invalid {}
    }
}

private func workoutDraftChecks() {
    let original = Doc(
        path: "workouts/u/items/run",
        data: [
            "sport": "lop", "sec": 3712, "day": .string(Day.plus(Day.key(), -1)), "time": "08:20",
            "km": 10.125, "elev": 121, "created": 1234, "eff": 6, "src": "garmin",
            "title": "Rolig tur", "route": "0.0,100.0 100.0,0.0", "photo": "u_old.jpg", "future": true,
        ])
    var draft = WorkoutDraft(original)
    precondition(draft.problem == nil && draft.duration == 3712 && draft.km == "10,125")
    let unchanged = draft.record(original: original, photo: draft.photoID)
    precondition(unchanged == original.data)
    draft.km = "5,2"
    draft.minutes = "10"
    draft.title = "  Kveld  "
    let edited = draft.record(original: original, photo: "")
    precondition(edited["km"] == 5.2 && edited["sec"] == 4252 && edited["photo"] == nil)
    precondition(edited["title"] == "Kveld" && edited["future"] == true && edited["src"] == "garmin")
    for bad in ["-1", "2000", "nan", "inf", "fem"] {
        draft.km = bad
        precondition(draft.problem != nil)
    }

    draft.sport = "styrke"
    draft.lifts = [Lift(["n": "Knebøy", "s": 3, "r": 6, "k": 62.5])]
    precondition(draft.problem == nil)
    let strength = draft.record(original: nil, photo: "")
    precondition(strength["route"] == nil && strength["km"] == nil)
    precondition(strength["ex"] == .array([.object(["n": "Knebøy", "s": 3, "r": 6, "k": 62.5])]))
    draft.lifts[0].reps = "3,5"
    precondition(draft.problem != nil)
    draft.lifts = []
    draft.assignDuration(172800)
    precondition(draft.problem == nil)
    draft.assignDuration(172801)
    precondition(draft.problem != nil)
    draft.assignDuration(0)
    precondition(draft.problem != nil)
}
