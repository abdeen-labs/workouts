// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import Foundation
import Vision

/// Reads the text in a picture on the phone, so the picture itself is never sent.
enum PictureText {
    static func read(_ picture: Data) async throws -> String {
        var request = RecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.automaticallyDetectsLanguage = true
        let found = try await request.perform(on: picture)
        let text = WorkoutImport.lines(found.compactMap { piece in piece.topCandidates(1).first.map { ($0.string, piece.boundingBox.cgRect) } })
        guard !text.isEmpty else { throw WorkoutImport.Problem.noText }
        return text
    }
}
