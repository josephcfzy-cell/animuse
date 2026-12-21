"""Numerical design check only, not a substitute for native Swift execution."""
from fractions import Fraction
from math import fmod, isfinite, nextafter, inf
from random import Random

# Forward, absolute-angle reference. No signed branch selection or fmod.
def oracle(raw):
    phase = Fraction(raw) % 360
    index = int(phase // 90)
    lut = (0, 24, 8, -12, 0)
    return float(lut[index] + (lut[index + 1] - lut[index]) * (phase - index * 90) / 90)


# Floating-point arithmetic corresponding to the signed dials in Scene.swift.
def sample(raw):
    if not isfinite(raw):
        return None
    a = fmod(raw, 360)
    if a > 180:
        a -= 360
    elif a <= -180:
        a += 360
    if a == 0:
        return 0
    mid = 24 if a > 0 else -12
    if abs(a) <= 90:
        return mid * (abs(a) / 90)
    weight = (abs(a) - 90) / 90
    return mid * (1 - weight) + 8 * weight


def main():
    rng = Random(14_04)
    probes = [i / 8 for i in range(-28800, 28801)]
    probes += [rng.uniform(-3_600_000, 3_600_000) for _ in range(12000)]
    for a in range(-3600, 3601, 90):
        probes += [nextafter(a, -inf), nextafter(a, inf), a - 1e-8, a + 1e-8]
    probes += [1e200, -1e200, 1.7976931348623157e308, -1.7976931348623157e308]
    max_error = max(abs(sample(a) - oracle(a)) for a in probes)
    assert max_error < 1e-12
    assert all(sample(a) == 0 for a in range(-3600, 3601, 360))
    assert all(sample(a) == 8 for a in range(-3420, 3421, 360))
    assert all(sample(a) is None for a in [inf, -inf, float("nan")])
    # A one-sided 0..180 clamp and a reflected half-cycle both fail.
    assert sample(270) == -12 and sample(-270) == 24 and sample(-810) == -12
    print(f"numeric reference only: {len(probes)} finite angles; max absolute error {max_error:.12g}")


if __name__ == "__main__":
    main()
