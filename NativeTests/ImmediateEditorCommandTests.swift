import XCTest
@testable import Animuse

final class ImmediateEditorCommandTests: XCTestCase {
    func testBoardAliasesAndScopedConfirmations() {
        XCTAssertEqual(ImmediateEditorCommand.parse("清空画板"), .clearCanvas)
        XCTAssertEqual(ImmediateEditorCommand.parse("把画板清空！"), .clearCanvas)
        XCTAssertEqual(ImmediateEditorCommand.parse("清空背景"), .clearBackground)
        XCTAssertEqual(ImmediateEditorCommand.parse("清空关键帧"), .clearAnimation)
        XCTAssertNil(ImmediateEditorCommand.parse("都删除"))
        let history = [
            ChatMessage(role: .user, text: "清空画板"),
            ChatMessage(role: .assistant, text: "请确认是清空画板还是删除关键帧？")
        ]
        XCTAssertEqual(ImmediateEditorCommand.parse("都删除", previous: history), .clearCanvas)
        XCTAssertNil(ImmediateEditorCommand.parse("删除工程文件", previous: history))
    }
}
