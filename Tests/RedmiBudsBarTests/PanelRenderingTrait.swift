import Foundation
import Testing

// Only bitmap regression tests opt out. Default to running them on a Mac with graphics support.
let requiresPanelRendering = ConditionTrait.disabled(
    if: ProcessInfo.processInfo.environment["REDMI_BUDS_BAR_SKIP_RENDER_TESTS"] == "1",
    "SwiftUI bitmap rendering is disabled on the hosted Intel CI runner because Metal aborts."
)
