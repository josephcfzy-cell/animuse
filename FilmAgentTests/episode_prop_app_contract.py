"""Static contract for owner-provided prop authorization through restoration."""
from pathlib import Path

app = Path("Animuse/App/AppModel+FilmAgent.swift").read_text()
story = Path("Animuse/App/FilmAgentStory.swift").read_text()
service = Path("Animuse/App/ProductionAgent.swift").read_text()

def ordered(text, *tokens):
    cursor = 0
    for token in tokens:
        offset = text.find(token,cursor)
        assert offset >= 0, token
        cursor = offset + len(token)

ordered(story, "var propCues:[FilmEpisodePropArchive.Cue]?", "FilmEpisodePropArchive.header(row)",
        "rawLines.dropFirst(bodyStart)", "propCues:propCues[n-1].map",
        "propCues.keys.allSatisfy(output.indices.contains)", "enum FilmEpisodePropArchive")
ordered(story, "static func prepare(_ cues:[Cue]", "named(cue.key,brief:brief)", "entries.isEmpty",
        "previous.uses.filter", "static func requireSuccessor", "old.witness.last==use.witness.first",
        "static func verify(_ ledger:", "installed.id==witness.layer", "installed.art==native.art",
        "verifyInstalledLinkedProp(cue.key")
ordered(story, "enum FilmEpisodeCastStore", "expectedProps:[FilmEpisodePropArchive.Cue]?",
        "try validate(bytes,against:project", "FilmEpisodePropArchive.verify(.init(entries:entries,uses:uses)")

ordered(app, "func finishPending(activate:Bool)", "expectedProps:run.plan.episodes[pending.index].propCues",
        "FilmEpisodePropArchive.recorded(in:bytes)", "run.predecessorCast(before:pending.index",
        "FilmEpisodePropArchive.requireSuccessor(currentProps", "library.publish(pending.reservation)")
ordered(app, "let inheritedCast = try run.predecessorCast(before:i", "FilmEpisodePropArchive.prepare",
        "guard effectivePlannerKind == .cloud", "includePropInventory:false", "linkedProps:linkedProps")
ordered(app, "try assets.linkedProps?.requireBoard(board,brief:originalBrief)",
        "let propFacts=assets.linkedProps?.promptData", "let candidate = try await client.reviewedBoard",
        "var originalProps = reusablePropDraft", "for (key,drawing) in lockedProps { originalProps[key]=drawing }",
        "progress?.propDraftVersion=1", "where originalProps[name] == nil", "if !isEpisode,let existing = series?.props?[name]")
ordered(app, "let reusedAssembledArt = isEpisode", "!lockedProps.isEmpty", "let pixelReview=visualConsent.enabled && !reusedAssembledArt",
        "lockedProps:Set(lockedProps.keys)", "FilmEpisodePropArchive.requireCurrent(lockedProps,current:revised.props)",
        "let propLedger=try linkedProps.freeze", "locationBank:locationBank,props:propLedger", "try stage(film,seed,cast)")
ordered(service, "func repairVisualAssets(", "guard propNames.isDisjoint(with:lockedProps)", "revisedProps = props", "try await ask(DirectorPropDrawing.self")
print("PASS static app/source contract: exact prop headers, same-job draft precedence, typed journal/restore, no inherited pixel send or redraw")
