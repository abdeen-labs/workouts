// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import SwiftUI

struct EndSheet: View {
    let engine: SessionEngine
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var isDiscarding = false

    var body: some View {
        let sets = engine.enteredSetCount, empty = engine.emptyExerciseCount
        VStack(alignment: .leading, spacing: 0) {
            Text("End workout?").type(22, .semibold, em: -0.01).accessibilityAddTraits(.isHeader)
            Text(message(sets, empty)).type(15, digits: true).lineSpacing(4).foregroundStyle(Palette.secondary)
                .fixedSize(horizontal: false, vertical: true).padding(.top, 6)
            VStack(spacing: 10) {
                // With nothing entered there is nothing to save, so the only ways out are back and Discard.
                if sets > 0 { Button("End and save") { finish { app.endWorkout() } }.buttonStyle(.wide) }
                Button("Keep going") { dismiss() }.buttonStyle(.wide(.outline))
                Button {
                    if sets == 0 { finish { app.discardWorkout() } } else { isDiscarding = true }
                } label: {
                    Text("Discard workout").type(15, .medium).foregroundStyle(Palette.secondary).frame(maxWidth: .infinity, minHeight: 48)
                }
                .buttonStyle(.quiet)
            }
            .padding(.top, 22)
        }
        .padding(.horizontal, Metric.margin)
        .padding(.top, 18)
        .frame(maxHeight: .infinity, alignment: .top)
        .sheetStyle([.height(sets > 0 ? 350 : 284)])
        .confirmationDialog("Discard this workout?", isPresented: $isDiscarding, titleVisibility: .visible) {
            Button("Discard workout", role: .destructive) { finish { app.discardWorkout() } }
        } message: {
            Text(verbatim: String(localized: "\(sets) sets entered.") + " " + String(localized: "They will be deleted."))
        }
    }

    private func finish(_ action: @escaping () -> Void) {
        dismiss()
        action()
    }

    private func message(_ sets: Int, _ empty: Int) -> String {
        guard sets > 0 else { return String(localized: "No sets entered, so there is nothing to save.") }
        let entered = String(localized: "\(sets) sets entered.")
        return empty == 0 ? entered : entered + " " + String(localized: "\(empty) exercises have no numbers and will not be logged.")
    }
}
