"""Source wiring and independent math only — no Swift, network, or render."""
from fractions import Fraction
from math import sin
from pathlib import Path
import re

R = Path(__file__).resolve().parents[1]
tool = (R / 'Animuse/App/StudioToolSession.swift').read_text()
entry = (R / 'Animuse/App/AppModel+Chat.swift').read_text()
native = (R / 'Animuse/Core/SubjectCameraEdit.swift').read_text()
fixture = (R / 'StudioChatTests/ToolSession26.swift').read_text()


def ordered(body, *parts):
    start = 0
    for part in parts:
        start = body.index(part, start) + len(part)


ordered(entry, 'StudioToolSession.claims(boundedToolInput)', 'guard !localOnly, effectivePlannerKind == .cloud',
        'runStudioToolSession(boundedToolInput', 'let agentGoal = AnimationAgent.goal(text)')
ordered(tool, 'operations == [Operation.layer(slot),.camera]', 'operations.append(.followSubject(',
        'case .followSubject: return "follow_subject"', 'let previous = draft.camera.subjectCues',
        'allowed.camera.subjectCues = (previous+[expected])', 'guard next == resolved')
ordered(tool, 'func runStudioToolSession(', 'let data = try await StudioDispatch.send(',
        'try stage.run(', 'try await stage.verifyFollow()', 'try current()', 'try stage.sealed()',
        'review.proposed == stage.draft', 'pendingStudioReview = review')
for k in ['slot', 'margin_percent', 'duration_s', 'first_frame', 'frame_count']:
    assert f'Self.number(args,"{k}")' in tool.split('case .followSubject(let slot,let margin,let duration):')[1].split('case .frameSubject')[0]
assert 'let a = p.frameClock.seconds(first), b = p.frameClock.seconds(stop)' in native
assert 'frame in window.first..<(window.first+window.count)' in tool
assert 'followPrompt' in fixture and 'await vm.sendChat(followPrompt); network(3)' in fixture
for forbidden in ('"target"', '"in"', '"out"', '"duration"', '"margin"', '"path"', '"repeat-id"'):
    assert forbidden in fixture.split('let followPrompt =')[1].split('let framing =')[0]

# Read the actual Swift regex literals (not a Swift compiler/parser).
name = re.search(r'let name = #"(.*?)"#', tool)[1]
duration = re.search(r'let duration = #"(.*?)"#', tool)[1]
head, tail = re.search(r'match\(#"(.*?跟拍.*?)"# \+ name \+ #"(.*?)"# \+ duration,t\)', tool).groups()
grammar = re.compile(head + name + tail + duration)
cases = 0
for actor in ['所选图层', '图层《角色》', '它', '《主角》']:
    for lens in ['镜头', '相机', '摄影机']:
        for border in range(0, 100):
            for span in ['0.02', '1', '1.25', '12', '13']:
                line = f'{lens}跟拍{actor} 留边{border}% 持续{span}秒'
                m = grammar.fullmatch(line)
                assert m and m.groups() == (actor.removeprefix("图层"), str(border), span)
                assert not grammar.fullmatch(line + '删除角色')
                cases += 1

samples = 0
drift = 0
for num, den in [(24, 1), (25, 1), (120, 1), (24000, 1001), (30000, 1001), (60000, 1001)]:
    for first in range(0, 2048):
        exact = float(Fraction(first * den, num))
        assert exact == first * den / num
        assert round(exact * (num / den)) == first
        drift += first / (num / den) > exact
    for count in [2, 7, 23, 48, 120]:
        start = Fraction(17 * den, num)
        end = Fraction((17 + count) * den, num)
        for margin in range(2, 41):
            seen = []
            # Vary size, aspect ratio, direction and pose within each shot.
            for f in range(16, 19 + count):
                t = Fraction(f * den, num)
                if not start <= t < end:
                    continue
                seen.append(f)
                width, height = 510 + 125 * sin(3 * float(t)), 236 + 112 * sin(6 * float(t))
                x, y = 640 + 180 * sin(7 * float(t)), 360 + 219 * sin(5 * float(t))
                inside = float(Fraction(100 - 2 * margin, 100))
                zoom = min(1280 * inside / width, 720 * inside / height)
                assert 0.075 <= zoom <= 6
                # Screen-space edges after camera, independent of source position.
                left = (x - width / 2 - x) * zoom / 1280 + .5
                top = (y - height / 2 - y) * zoom / 720 + .5
                assert abs(min(left, top) - margin / 100) < 1e-12
                samples += 1
            assert seen == list(range(17, 17 + count))
assert drift > 0
print(f'PASS source-only: {cases} grammar cases; {samples} motion samples; {drift} late boundary counterexamples in old rate division')
