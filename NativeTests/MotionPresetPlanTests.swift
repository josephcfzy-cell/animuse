import XCTest
@testable import Animuse

/// A motion preset the project cannot run is named when it fails, so the
/// planner drops it on its next attempt instead of repeating the same plan.
final class MotionPresetPlanTests: XCTestCase {
    /// With no leg at all the action still fails, is named, and the planner is
    /// told to drop it rather than send the same plan again.
    func testAKickWithoutAnyLegIsRefusedAndNamed() {
        var plan = PlanSpec()
        var action = ActionSpec()
        action.preset = "kick"
        action.duration = 0.8
        plan.actions = [action]
        let prepared = PreparedPlan(plan, project: Project(), at: 0)
        XCTAssertEqual(prepared.report.items.first?.status, "no bone (kick)")
        XCTAssertEqual(prepared.report.items.first?.correction,
                       "kick: cannot run in this project - no bone or layer there can drive kick. Leave kick out of the plan and keep the other actions.")
        XCTAssertTrue(prepared.failure?.contains("骨骼或图层当前工程里没有") == true, prepared.failure ?? "")
    }
}
