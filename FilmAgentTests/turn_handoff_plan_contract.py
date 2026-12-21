"""Source + timing reference for the same-shot turn/give planner, not a native render."""
from pathlib import Path
import re

root = Path(__file__).resolve().parents[1]
planner = (root / "Animuse/App/ProductionAgent.swift").read_text()
controller = (root / "Animuse/App/AppModel+FilmAgent.swift").read_text()

def ordered(text, *parts):
    pos = 0
    for part in parts:
        pos = text.index(part, pos) + len(part)

request = planner.split("private func checkTurnHandoffRequest",1)[1].split("func validateTurnHandoffSpeech",1)[0]
token = re.search(r'let pattern = #"(.*)"#', request).group(1)
pattern = re.compile(token)
for text in [
    "林舟先原地连续转身到正面，再当面递交，林舟把星星递给阿洛",
    "阿洛在原地连续转身之后，再把项链递给林舟",
    "洛克连续转身后才递给小舟项链",
    "小舟先连续转身， 再将星星当面递交",
]:
    assert pattern.search(text),text
for text in [
    "林舟不要连续转身到正面，再当面递交",
    "林舟未连续转身，再当面递交",
    "林舟先递给阿洛，再连续转身",
    "林舟先连续转身。林舟当面递交",
    "林舟连续转身后并不递交星星",
    "林舟连续转身再抛向阿洛",
]:
    assert not pattern.search(text),text
ordered(request, "FilmAgentStory.routingBrief", "FilmAgentStory.storyBeats", "let combined",
        'guard !beat.contains("开口")', "NSRegularExpression.escapedPattern(for:cast[actor].name)",
        "named != [giver]", "FilmAgentStory.shotBeatAlignment", "expected == combined")
ordered(planner, "var hasTurnHandoff: Bool", "func handoffSpan(_ cut:", "actorTurnSpan(cut).upperBound+1",
        "func handoffFirstReceiver(_ cut:", "active.count >= 48", "active.lowerBound+active.count/2")
ordered(planner, "let incomingGiver = shot.hasTurnHandoff", "shot.finalHolder", "incomingGiver == view.actor")
ordered(planner, "s.actorView == nil || s.hasTurnHandoff", "if s.hasTurnHandoff", "s.handoff == .give",
        "view.actor == s.carry,view.angle == .front", "before.prop == s.prop, before.carry == s.carry",
        's.moves == ["静候","静候"]', "s.focusTiming == nil", "s.originalPerformance == nil",
        "s.duel == nil", "!recalledShots.contains(i-1)", "try checkHandoffRequest(brief)", "try checkTurnHandoffRequest(brief)")
ordered(planner, "if shot.hasTurnHandoff, shot.handoffSpan(cut).count < 48",
        "clock[i]).count >= 48", "places[i-1] == places[i]", "staging[i-1].recalled != nil")
ordered(planner, "func turnHandoffFrames", "shot.handoffSpan(cut)", "shot.handoffFirstReceiver(cut)",
        "active.contains(first-1),active.contains(first)", "[lastBridge,first-1,first]")
ordered(controller, "let schedule = try voicePlan.scheduled(for:paced", "let picture = FilmDialogueOverlap.pictureSlots(schedule",
        "try paced.validateTurnHandoffSpeech(cuts:cuts,slots:schedule+picture,lead:voicePlan.lead)",
        "slots = try voicePlan.scheduled(for:board", "let pictureSlots = FilmDialogueOverlap.pictureSlots(slots",
        "try board.validateTurnHandoffSpeech(cuts:board.cuts(seconds),slots:slots+pictureSlots,lead:voicePlan.lead)",
        "worker.compile(script")

count=0
for lower in (0,1,7,72,113,444,1210):
    for n in range(24,241):
        start = lower+22
        end = lower+n
        length = end-start
        if n<70:
            assert length<48
            continue
        midpoint_frame = start+length//2
        t = lambda frame: frame/24
        u = lambda frame: (t(frame)-t(start))/(t(end-1)-t(start))
        # Sampled receiver ownership agrees with the engine's fractional test.
        assert u(midpoint_frame-1) < 0.5-1e-9 <= u(midpoint_frame)
        bridge_before = lower+20
        assert lower <= bridge_before < lower+21 < start <= midpoint_frame-1 < midpoint_frame < end
        assert u(midpoint_frame-1) >= 0.45 and u(midpoint_frame) <= 0.58
        count+=1
print(f"PASS turn/give planner: {count} valid absolute shot clocks, old order/negation/split rejection, local dialogue gate source wiring.")
