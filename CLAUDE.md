# SwiftAngle

macOS menu bar app for measuring angles in images. Users load an image, draw lines on it, and the app calculates/displays angles at line intersections.

## Build

```
xcodebuild -scheme SwiftAngle -configuration Debug build
```

Run from DerivedData or Xcode. No external dependencies.

## Architecture

```
SwiftAngle/
├── SwiftAngleApp.swift              # @main, MenuBarExtra + Window scene, AppDelegate
├── ViewModels/
│   └── ImageViewModel.swift         # Central ObservableObject, all shared state
├── Views/
│   ├── MenuBarView.swift            # Menu bar dropdown (paste, open, quit)
│   ├── ImageWindowView.swift        # Main window: image display, sidebar, event capture
│   └── AngleOverlayView.swift       # Canvas overlay: drawing, gestures, hit testing
├── Models/
│   └── AngleMeasurement.swift       # Line, Intersection, AngleQuadrant, LineMeasurement
└── Extensions/
    └── CGPoint+Angle.swift          # Geometry helpers
```

### Key patterns

- **Single source of truth**: `ImageViewModel` (`@StateObject` in App, `@ObservedObject` everywhere else) owns image, measurement state, display settings, zoom/pan.
- **Normalized coordinates**: Points stored as 0-1 (fraction of image size). Converted to screen coords for rendering in `AngleOverlayView` via `normalizedToScreen`/`screenToNormalized`.
- **Canvas rendering**: `AngleOverlayView` uses SwiftUI `Canvas` for all drawing (lines, endpoints, arcs, labels). Layers drawn back-to-front: arcs, lines, preview, endpoints, indicators, labels.
- **Gesture handling**: `DragGesture(minimumDistance: 0)` on `AngleOverlayView` handles clicks (place points), drags (move endpoints), and angle indicator clicks. `MagnificationGesture` on parent handles pinch-to-zoom.
- **Zoom/pan**: Applied via `.scaleEffect()` and `.offset()` on the ZStack containing image + overlay. Gesture coords are in pre-transform (local) space, matching the coordinate conversion functions.
- **Event monitors**: `EventCaptureView` (NSViewRepresentable) adds local NSEvent monitors for scroll-wheel panning and keyboard shortcuts (ESC cancel, Cmd+Z undo).
- **Window lifecycle**: `Window` scene (single instance, not `WindowGroup`). `onAppear`/`onDisappear` toggle dock icon via activation policy. `openWindow(id:)` should only be called when the window isn't already visible to avoid detaching/reattaching the content view (breaks gesture recognizers).

### Image loading flow

`loadImageFromClipboard()` → tries file URL first (avoids loading file icon), falls back to `NSImage(pasteboard:)` → `applyImage()` → sets image, clears measurement, resets zoom.

### Drawing flow

Click → `startLine(at:)` sets `currentLineStart` → hover updates `currentMousePosition` for preview → second click → `completeLine(at:)` creates `Line` → `autoSelectSmallestAnglesForNewIntersections()` highlights acute angles.

### Intersection detection

`LineMeasurement.intersections` (computed property) checks all line pairs for shared endpoints or parametric segment crossings. Each `Intersection` produces 2-4 `AngleQuadrant` objects depending on geometry (shared endpoint vs crossing vs T-junction).

### Important constraints

- Clipboard loading must check file URLs before `NSImage(pasteboard:)` to avoid loading Finder file icons instead of image contents.
- Endpoint snapping uses 12px screen-space radius.
- `AngleOverlayView` bounds-checks clicks against `imageRect` (centered within container via `imageOffset`) before placing points.
