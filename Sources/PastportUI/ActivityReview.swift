import SwiftUI
import PastportKit

public struct ActivityReview: View {
    let model: TimelineModel
    @State private var activityInput = ""
    @State private var activitySearch = ""

    public init(model: TimelineModel) { self.model = model }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("My day").font(.largeTitle.bold())
            Text("Copy a shared activity from Orbits, EchoHunt, Pinprint or Rifflet. Source labels come from the pasted text. Locking clears this list.")
                .foregroundStyle(.secondary)
            TextField("Paste activity here", text: $activityInput)
            if let item = SelectedActivity.review(activityInput) {
                activityRow(item)
                let existing = model.activities.contains { $0.id == item.id }
                Button(existing ? "Already added" : "Add to this session") {
                    model.activities.append(item)
                    model.activities.sort { $0.date > $1.date }
                    activityInput = ""
                }.disabled(existing)
            } else if !activityInput.isEmpty {
                Text("Check the activity format and date.")
            }
            Divider()
            TextField("Find a place, track, take or app", text: $activitySearch)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    ForEach(model.activities.filter {
                        activitySearch.isEmpty || $0.title.localizedStandardContains(activitySearch)
                            || $0.kind.source.localizedStandardContains(activitySearch)
                    }) { item in
                        HStack {
                            activityRow(item)
                            Spacer()
                            Button("Remove") { model.activities.removeAll { $0.id == item.id } }
                        }
                    }
                }
            }
        }.padding()
    }

    private func activityRow(_ item: SelectedActivity) -> some View {
        VStack(alignment: .leading) {
            Text(verbatim: item.title).font(.headline)
            Text("\(item.kind.source) · \(item.date.formatted())").foregroundStyle(.secondary)
            if let seconds = item.seconds {
                Text(Duration.seconds(seconds).formatted(.time(pattern: .minuteSecond(padMinuteToLength: 1))))
            }
        }
    }

}
