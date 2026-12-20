"""Source-only Agent film routing assertions. Runtime cases live in the Swift suites."""
from pathlib import Path

root = Path(__file__).resolve().parents[1]
def read(name):
    return (root / name).read_text(encoding="utf-8")
def ordered(text, *tokens):
    offset = 0
    for token in tokens:
        offset = text.index(token, offset) + len(token)

chat = read("Animuse/App/AppModel+Chat.swift")
attachments = read("Animuse/App/ChatAttachmentDraft.swift")
film = read("Animuse/App/AppModel+FilmAgent.swift")
ordered(chat, "let boundedToolInput", "StudioToolSession.claims(boundedToolInput)",
        "let mayDispatch", "StudioRun.dispatchInput(dispatchBody)", "let agentGoal")
ordered(chat, "|| agentFilm != nil || speechPreview", "requiresModelAPI:!localOnly", "await runConversationFilm(request")
ordered(attachments, "let requiresModel = agentFilm != nil && !local", "vm.effectivePlannerKind != .cloud",
        "DirectorRequest.missingModelAPI", "requiresModelAPI:requiresModel", "try await importer.stage")
ordered(film, "let explicitOffline = request.localOnly || DirectorRequest.requestsLocalOnly(brief)",
        "let offline = explicitOffline || FilmAgentStory.requiresOffline(brief)",
        "usesCloud = !explicitOffline && !offline && effectivePlannerKind == .cloud", "guard usesCloud else {",
        "if request.requiresModelAPI {", "guard !key.isEmpty, model?.isEmpty == false else {",
        "var localVoices", "let client = DirectorService")
guard = film[film.index("guard usesCloud else {"):film.index("if request.requiresModelAPI {",
                                                              film.index("guard usesCloud else {"))]
ordered(guard, "if offline {", "没有发送剧情或附件", "没有请求配音", "保持离线",
        "if !assets.actorIDs.isEmpty || assets.hasBackdrop", "模型 API", "原工程未改动")
guide = read("docs/STORY-PRODUCTION.md")
manual = read("docs/AI-OPERATING-MANUAL.md")
assert "「仅本机」会阻止原创自动成片的模型请求" in guide
assert "即使已有附件也要由模型编排分镜" in manual
assert "> 仅本机，剧情成片" not in guide
assert "> 仅本机，Agent：剧情成片" not in guide
ordered(film, "func continueFilmDubbing", "requiresModelAPI:held.request.requiresModelAPI",
        "func continueConversationFilm", "requiresModelAPI:saved.request.requiresModelAPI")
ordered(film, "let restoreAgent = request.requiresModelAPI", 'restoreAgent ? "Agent："')
ordered(attachments, "let scope = vm.chatCloudScope", "try await job.value",
        "scope == vm.chatCloudScope", "voiceConfiguration == vm.miMoConfigurationVersion",
        "await vm.runConversationFilm")
tool = read("Animuse/App/StudioToolSession.swift")
ordered(tool, "func runStudioToolSession", "let scope = chatCloudScope, configuration = filmConfigurationID",
        "scope == chatCloudScope, configuration == filmConfigurationID",
        "for (i,operation) in task.operations.enumerated()", "try current()",
        "await StudioDispatch.send", "try current()", "pendingStudioReview = review")
ordered(chat, "private func settingsCheck()", "let scope = chatCloudScope, configuration = filmConfigurationID",
        "self.chatCloudScope == scope && self.filmConfigurationID == configuration")
ordered(tool, "func runAnimationAgent", "let scope = chatCloudScope, configuration = filmConfigurationID",
        "filmConfigurationID == configuration, settingsMatch()", "for _ in 0..<AnimationAgent.maximumCalls",
        "try current()")
director = read("Animuse/App/ProductionAgent.swift")
ordered(director, "static func agentFilmBrief", "FilmAgentStory.routingBrief(goal)", '"不要制作"',
        'if FilmAgentStory.ShotTiming.claims(goal) { return goal }')
print("PASS: text/attachments, API preflight, explicit offline path and retry routing (source only).")
