"""Source-only seam checks. Does not build, parse Swift, launch iOS or make requests.

Runtime regressions: ProductionAgentTests, StudioChatTests.editorController and
FilmAgentTests.timedVoiceChecks. This check only protects their UI wiring.
"""
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1] / "Animuse"


def read(path):
    return (ROOT / path).read_text(encoding="utf-8")


def ordered(section, *needles):
    start = 0
    for needle in needles:
        pos = section.find(needle, start)
        if pos == -1:
            raise AssertionError(f"missing/out of order: {needle}")
        start = pos + len(needle)


panel = read("UI/AIPanel.swift")
sheet = read("UI/DirectorSheet.swift")
classic = read("UI/ShortFilmSheet.swift")
production = read("App/AppModel+FilmAgent.swift")
controller = read("App/AppModel+Chat.swift")
for view in (panel, read("UI/ChatView.swift")):
    ordered(view, "DirectorDraftPrivacy.manualRequest(vm.chatDraft)")
ordered(panel, "private func planDraft()", "needsSpeechPreview(goal)", "pendingPreview = request",
        "private func runDraft", "request.text == vm.chatDraft", "request.configuration == vm.filmConfigurationID",
        "await vm.runPlanner(prompt:request.text)")
ordered(sheet, "request.localOnly || privacy.locked", "privacy.observe(value)", "field.wrappedValue = value",
        "privacy.observe(request.brief)", "brief = request.brief")
for field in ["$brief", "$localCast", "$notes", "binding.title", "binding.shots[i].beat"]:
    ordered(sheet, f"guarded({field})")
ordered(sheet, "guarded($requiredNames)", "guarded($requiredNames)")
ordered(sheet, "private func service()", "let authorize:", "guard current, cloud",
        "snapshot == draftFields", "try privacy.check(snapshot,remote:true", "try authorize()",
        "trace:trace,authorize:authorize")
ordered(read("App/ProductionAgent.swift"), "for attempt in 1...2", "try await authorize()", "FilmCloudPlanner.text(")
ordered(sheet, "private func plan()", "let client = try service()", "VoicePlan.parse(clean).story",
        "VoicePlan.parse(DirectorDraftPrivacy.goal(notes)).story", "client.ask(DirectorBoard.self",
        "try client.authorize?()", "board = response")
ordered(sheet, "private func render()", "privacy.check(draftFields,remote:false)",
        "let client = try service()", "client.ask(DirectorDrawing.self", "try client.authorize?()")
if "ensureCloudModel(" in sheet or '修改："+notes' in sheet:
    raise AssertionError("unapproved provider discovery or raw revision forwarding")
ordered(classic, "privacy.observe(value)", "let useTemplate = localTemplate", "privacy.check([story],remote:remote",
        "vm.requestShortFilmDraft(", "guard !privacy.locked", "!privacy.locked && !vm.miMoAPIKey.isEmpty")
ordered(controller, "let previewOnly = !inChat ||", "!inChat && FilmAgentStory.needsSpeechPreview(filmText)",
        "DirectorRequest(brief:filmText,localOnly:localOnly", "assets:.init(previewOnly:previewOnly,draft:raw)")
ordered(production, "VoicePlan.parse(raw)", "!FilmAgentStory.unparsedSpeech(voicePlan.story)",
        "usesCloud = !localOnly", "client.ask(DirectorBoard.self")
# An exact local handoff may reach the picker. A zero-action refusal must
# stop locally before the generic Agent sees a rejected path.
ordered(controller, "if let goal = agentGoal, agentFilm == nil", "StudioDirectory.handoff(goal)?.plan",
        "if StudioTool.reservesMohoFile(goal)", "assistantNote(StudioTool.mohoFileHelp)", "return",
        "try await runAnimationAgent(goal")
ordered(read("AI/StudioTool.swift"), "static func reservesMohoFile", 's.contains(".asaction")',
        's.contains(".moho")', 's.contains("moho_action")', "if let tool = names[s]",
        "if reservesMohoFile(s)", "plan.reply = mohoFileHelp")
print("PASS: director UI + controller and local Moho file guards (source only; no build or network)")
