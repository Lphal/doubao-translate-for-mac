import Testing
@testable import DoubaoTranslateCore

@Test
func enhancedPlanPreservesHeadingLinksAndOrdering() throws {
    let plan = try #require(FormattedTranslationPlan(markdown: "# Title\n\nSee [guide](https://example.com/a) now.\n\n**Bold** text"))
    #expect(plan.parts.map(\.text) == ["Title", "See", "guide", "now.", "**Bold** text"])
    #expect(plan.parts.map(\.preserveFormatting) == [false, false, false, false, true])
    #expect(plan.assemble(["标题", "查看", "指[南]", "现在。", "**粗体**文字"]) ==
            "# 标题\n\n查看 [指\\[南\\]](https://example.com/a) 现在。\n\n**粗体**文字")
}

@Test
func enhancedPlanLeavesOrdinaryFormattingForWholeTranslation() {
    #expect(FormattedTranslationPlan(markdown: "**Bold** text") == nil)
}
