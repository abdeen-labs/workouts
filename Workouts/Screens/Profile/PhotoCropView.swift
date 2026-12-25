// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at https://mozilla.org/MPL/2.0/.
// Copyright Abdeen Industries.

import SwiftUI
import UIKit

/// A photo about to become the profile picture.
struct PhotoTask: Identifiable {
    let id = UUID()
    let photo: CGImage
    var crop = PhotoCrop()
    /// Not saved yet, so there is something to keep even if it is not moved.
    var isNew = true
}

/// Moves and zooms a photo under a circle, which is how it is shown everywhere else.
struct PhotoCropView: View {
    let task: PhotoTask
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var crop: PhotoCrop
    @State private var problem: String?

    init(_ task: PhotoTask) {
        self.task = task
        _crop = State(initialValue: task.crop)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button { dismiss() } label: {
                    Text("Cancel").type(16).foregroundStyle(Palette.secondary).frame(minWidth: Metric.touch, minHeight: Metric.touch, alignment: .leading)
                }
                Spacer()
                Button(action: save) {
                    Text("Save").type(16, .semibold).frame(minWidth: Metric.touch, minHeight: Metric.touch, alignment: .trailing)
                }
            }
            .buttonStyle(.quiet)
            .padding(.horizontal, Metric.margin)
            if let problem {
                Text(problem).type(14).foregroundStyle(Palette.secondary).multilineTextAlignment(.center).padding(.horizontal, Metric.margin).padding(.top, 4)
            }
            PhotoCropper(photo: task.photo, crop: $crop)
                .overlay { CropShade().fill(Palette.background.opacity(0.7), style: FillStyle(eoFill: true)).allowsHitTesting(false) }
                .overlay { CropShade.Ring().stroke(Palette.primary, lineWidth: 1.5).allowsHitTesting(false) }
                .clipped()
                .ignoresSafeArea(edges: .bottom)
        }
        .background(Palette.background)
        .foregroundStyle(Palette.primary)
        .preferredColorScheme(.dark)
        .haptic(on: problem) { $1 == nil ? nil : .failure }
    }

    private func save() {
        guard app.settings.setPhoto(task.isNew ? task.photo : nil, crop: crop) else {
            problem = String(localized: "Couldn't save this photo.")
            return
        }
        dismiss()
    }
}

/// Everything around the circle.
private struct CropShade: Shape {
    static func circle(in size: CGSize) -> CGRect {
        let side = max(0, min(size.width, size.height) - Metric.margin * 2)
        return CGRect(x: (size.width - side) / 2, y: (size.height - side) / 2, width: side, height: side)
    }

    func path(in rect: CGRect) -> Path {
        var path = Path(rect)
        path.addEllipse(in: Self.circle(in: rect.size))
        return path
    }

    struct Ring: Shape {
        func path(in rect: CGRect) -> Path { Path(ellipseIn: CropShade.circle(in: rect.size)) }
    }
}

/// A scroll view, because it already moves, zooms and bounces the way photos do.
private struct PhotoCropper: UIViewRepresentable {
    let photo: CGImage
    @Binding var crop: PhotoCrop

    func makeCoordinator() -> Coordinator { Coordinator(crop: $crop) }

    func makeUIView(context: Context) -> CropScrollView {
        let view = CropScrollView(photo: photo, crop: crop)
        view.delegate = context.coordinator
        return view
    }

    func updateUIView(_ view: CropScrollView, context: Context) { context.coordinator.crop = $crop }

    final class Coordinator: NSObject, UIScrollViewDelegate {
        var crop: Binding<PhotoCrop>
        init(crop: Binding<PhotoCrop>) { self.crop = crop }

        func viewForZooming(in scrollView: UIScrollView) -> UIView? { (scrollView as? CropScrollView)?.picture }
        func scrollViewDidScroll(_ scrollView: UIScrollView) { note(scrollView) }
        func scrollViewDidZoom(_ scrollView: UIScrollView) { note(scrollView) }

        private func note(_ scrollView: UIScrollView) {
            guard let view = scrollView as? CropScrollView, let new = view.visibleCrop, new != crop.wrappedValue else { return }
            crop.wrappedValue = new
        }
    }
}

final class CropScrollView: UIScrollView {
    let picture: UIImageView
    private let size: CGSize
    private var crop: PhotoCrop
    private var laidOut = CGSize.zero
    /// While the view sets itself up, where it is says nothing about what the user wants.
    private var isSettling = true

    init(photo: CGImage, crop: PhotoCrop) {
        size = CGSize(width: photo.width, height: photo.height)
        self.crop = crop
        picture = UIImageView(image: UIImage(cgImage: photo))
        super.init(frame: .zero)
        picture.frame = CGRect(origin: .zero, size: size)
        addSubview(picture)
        contentSize = size
        contentInsetAdjustmentBehavior = .never
        showsVerticalScrollIndicator = false
        showsHorizontalScrollIndicator = false
        alwaysBounceVertical = true
        alwaysBounceHorizontal = true
        decelerationRate = .fast
        scrollsToTop = false
        isAccessibilityElement = true
        accessibilityLabel = String(localized: "Photo")
        accessibilityTraits = [.image, .adjustable]
        let twice = UITapGestureRecognizer(target: self, action: #selector(tappedTwice))
        twice.numberOfTapsRequired = 2
        addGestureRecognizer(twice)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    private var circle: CGRect { CropShade.circle(in: bounds.size) }

    /// What is inside the circle. Nil until there is one.
    var visibleCrop: PhotoCrop? {
        guard !isSettling, zoomScale > 0 else { return nil }
        let circle = circle
        crop = PhotoCrop(CGRect(x: (contentOffset.x + circle.minX) / zoomScale, y: (contentOffset.y + circle.minY) / zoomScale,
                                width: circle.width / zoomScale, height: circle.width / zoomScale), in: size)
        return crop
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.size != laidOut, circle.width > 0 else { return }
        laidOut = bounds.size
        isSettling = true
        let circle = circle, short = min(size.width, size.height), rect = crop.rect(in: size)
        minimumZoomScale = circle.width / short
        maximumZoomScale = minimumZoomScale / PhotoCrop.smallestSide(in: size)
        contentInset = UIEdgeInsets(top: circle.minY, left: circle.minX, bottom: bounds.height - circle.maxY, right: bounds.width - circle.maxX)
        zoomScale = circle.width / rect.width
        contentOffset = CGPoint(x: rect.minX * zoomScale - circle.minX, y: rect.minY * zoomScale - circle.minY)
        isSettling = false
    }

    @objc private func tappedTwice(_ tap: UITapGestureRecognizer) {
        guard zoomScale < minimumZoomScale * 1.01 else { return setZoomScale(minimumZoomScale, animated: true) }
        let side = circle.width / min(maximumZoomScale, minimumZoomScale * 2), point = tap.location(in: picture)
        // `zoom(to:)` fills the whole view, which is larger than the circle.
        let whole = CGSize(width: side * bounds.width / circle.width, height: side * bounds.height / circle.width)
        zoom(to: CGRect(x: point.x - whole.width / 2, y: point.y - whole.height / 2, width: whole.width, height: whole.height), animated: true)
    }

    // VoiceOver: swiping up and down zooms, three fingers move the photo.
    override func accessibilityIncrement() { setZoomScale(min(maximumZoomScale, zoomScale * 1.25), animated: true) }
    override func accessibilityDecrement() { setZoomScale(max(minimumZoomScale, zoomScale / 1.25), animated: true) }
    override var accessibilityValue: String? {
        get { minimumZoomScale > 0 ? Double(zoomScale / minimumZoomScale).formatted(.percent.precision(.fractionLength(0))) : nil }
        set {}
    }
}
