#!/usr/bin/env python3
"""Decision 1489: an audit of the five-region long-distance demand tables.

    python3 -I tools/japan-corridor/demand_od_audit.py --check
    python3 -I tools/japan-corridor/demand_od_audit.py --selftest

`--check` reads, without running any Swift,
`Sources/GameCore/World/MultiRegionDemandODSpec.swift`,
`Sources/GameCore/World/MultiRegionDemandODEngine.swift`, the portal
catalog of `Sources/GameCore/World/MultiRegionContracts.swift` and the
pinned cases of `Tests/GameCoreTests/MultiRegionDemandODTests.swift`, and
checks that:

- the two new Swift files use whole numbers only (no floating-point type
  or literal outside comments and strings);
- each of the three day profiles has 24 hours making exactly 10000, none
  below zero and hours 00-05 at 0;
- the ten corridor pairs cover every pair of the five regions once (twenty
  one-way corridors), their portals lead from one end to the other through
  the catalog, and their travellers keep the promised order;
- the share curve keeps the four-hour wall and stays within its floor and
  ceiling, never rising with time or changes;
- the largest remainder method, re-done here, keeps every traveller of 50
  prime day totals on each profile, with no one at night and every hour
  within one of its exact share;
- the schedules and shares the Swift tests pin are what this file reckons,
  so the two implementations are checked against each other once CI runs
  the tests.

It exits 1 and lists the problems when any check fails.
"""
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
SPEC = os.path.join('Sources', 'GameCore', 'World', 'MultiRegionDemandODSpec.swift')
ENGINE = os.path.join('Sources', 'GameCore', 'World', 'MultiRegionDemandODEngine.swift')
CONTRACTS = os.path.join('Sources', 'GameCore', 'World', 'MultiRegionContracts.swift')
TESTS = os.path.join('Tests', 'GameCoreTests', 'MultiRegionDemandODTests.swift')

SCALE = 10_000
HOURS = 24
REGIONS = ['fukuoka', 'jpSanyo', 'jpKansai', 'jpNagoya', 'jpTokyo']
RANKED = [('jpTokyo', 'jpKansai'), ('jpTokyo', 'jpNagoya'), ('jpKansai', 'jpSanyo'),
          ('jpKansai', 'fukuoka'), ('jpTokyo', 'jpSanyo'), ('jpTokyo', 'fukuoka')]
PROFILE_NAMES = ['weekdayBusiness', 'weekendLeisure', 'goldenWeekPeak']
FLOAT_WORDS = re.compile(r'\b(Double|Float|Float16|Float32|Float64|Float80|CGFloat|Decimal|NSNumber)\b')
FLOAT_LITERAL = re.compile(r'(?<![\w.])\d[\d_]*\.\d[\d_]*(?:[eE][+-]?\d+)?\b|\b\d[\d_]*[eE][+-]?\d+\b')


def number(text):
    return int(text.replace('_', ''))


def strip_comments_and_strings(source):
    """The Swift source with comments and string literals blanked out."""
    out = []
    i, n = 0, len(source)
    while i < n:
        if source.startswith('//', i):
            j = source.find('\n', i)
            i = n if j < 0 else j
        elif source.startswith('/*', i):
            j = source.find('*/', i + 2)
            i = n if j < 0 else j + 2
        elif source[i] == '"':
            j = i + 1
            while j < n and source[j] != '"' and source[j] != '\n':
                j += 2 if source[j] == '\\' else 1
            out.append('""')
            i = j + 1
        else:
            out.append(source[i])
            i += 1
    return ''.join(out)


def float_problems(name, source):
    code = strip_comments_and_strings(source)
    problems = []
    for word in sorted(set(FLOAT_WORDS.findall(code))):
        problems.append(f'{name}: uses the floating-point type {word}')
    for literal in sorted(set(FLOAT_LITERAL.findall(code))):
        problems.append(f'{name}: has the floating-point literal {literal}')
    return problems


# MARK: - Reading the Swift files

def read_weights(spec):
    code = re.sub(r'//[^\n]*', '', spec)
    tables = {}
    for match in re.finditer(r'static let (\w+)Weights: \[Int\] = \[(.*?)\]', code, re.S):
        tables[match.group(1)] = [number(v) for v in re.findall(r'-?[\d_]+', match.group(2))]
    return tables


def read_profiles(spec):
    return [(m.group(1), number(m.group(2)), m.group(3))
            for m in re.finditer(r'hourlyProfile\(\.(\w+), multiplier: ([\d_]+), (\w+)Weights\)', spec)]


def read_corridors(spec):
    pattern = re.compile(
        r'corridorPair\(\.(\w+), \.(\w+), base: ([\d_]+), rail: ([\d_]+), air: ([\d_]+), \[([^\]]*)\]\)')
    return [{'a': m.group(1), 'b': m.group(2), 'base': number(m.group(3)), 'rail': number(m.group(4)),
             'air': number(m.group(5)), 'path': re.findall(r'"([^"]+)"', m.group(6))}
            for m in pattern.finditer(spec)]


def read_curve(spec):
    match = re.search(r'public static let standard: RailAirShareCurve = \{(.*?)\}\(\)', spec, re.S)
    if not match:
        return None
    block = match.group(1)
    knots = [(number(a), number(b)) for a, b in re.findall(r'Knot\(minutes: ([\d_]+), bps: ([\d_]+)\)', block)]
    params = {key: number(value) for key, value in re.findall(
        r'(contestedFromMinutes|transferPenaltyMinutes|airAdjustmentBpsPerMinute|airAdjustmentCapBps): ([\d_]+)', block)}
    return {'knots': knots, **params}


def read_constant(spec, name):
    match = re.search(rf'static let {name}(?:: \w+)? = ([\d_]+)', spec)
    return number(match.group(1)) if match else None


def read_portals(contracts):
    return {m.group(1): (m.group(2), m.group(3))
            for m in re.finditer(r'portal\("([\w-]+)", \.(\w+), \.(\w+),', contracts)}


def read_pinned(tests):
    schedules = [(m.group(1), number(m.group(2)), [number(v) for v in re.findall(r'[\d_]+', m.group(3))])
                 for m in re.finditer(r'PinnedSchedule\(\.(\w+), ([\d_]+), \[([^\]]*)\]\)', tests)]
    shares = [tuple(number(v) for v in m.groups())
              for m in re.finditer(r'PinnedShare\(rail: ([\d_]+), air: ([\d_]+), transfers: ([\d_]+), bps: ([\d_]+)\)', tests)]
    return schedules, shares


# MARK: - The reckoning, as the engine does it

def time_share(curve, minutes):
    knots = curve['knots']
    if minutes <= knots[0][0]:
        return knots[0][1]
    if minutes >= knots[-1][0]:
        return knots[-1][1]
    for (m0, b0), (m1, b1) in zip(knots, knots[1:]):
        if minutes <= m1:
            return b0 - (b0 - b1) * (minutes - m0) // (m1 - m0)
    return knots[-1][1]


def clamp(value, lower, upper):
    return min(max(value, lower), upper)


def rail_share(curve, rail, air, transfers, maximum_minutes=10_000, maximum_transfers=9):
    effective = clamp(rail, 0, maximum_minutes) + clamp(transfers, 0, maximum_transfers) * curve['transferPenaltyMinutes']
    share = time_share(curve, effective)
    if effective <= curve['contestedFromMinutes']:
        return share
    ceiling = time_share(curve, curve['contestedFromMinutes'])
    cap = curve['airAdjustmentCapBps']
    adjustment = clamp((clamp(air, 0, maximum_minutes) - effective) * curve['airAdjustmentBpsPerMinute'], -cap, cap)
    return clamp(share + adjustment, curve['knots'][-1][1], ceiling)


def largest_remainder(daily, weights):
    hourly = [daily * w // SCALE for w in weights]
    remainders = [daily * w % SCALE for w in weights]
    left = daily - sum(hourly)
    order = sorted(range(len(weights)), key=lambda h: (-remainders[h], h))
    for hour in order[:left]:
        hourly[hour] += 1
    return hourly


def primes(count):
    """The first ten primes, then primes spread from 11 up to about 10^9."""
    def is_prime(value):
        if value < 2:
            return False
        k = 2
        while k * k <= value:
            if value % k == 0:
                return False
            k += 1
        return True
    found = [p for p in range(2, 30) if is_prime(p)][:10]
    start = 31
    while len(found) < count:
        value = start
        while not is_prime(value):
            value += 1
        found.append(value)
        start = value * 3 // 2 + 1
    return found


# MARK: - The checks

def check_weights(tables, profiles, first_service_hour):
    problems = []
    names = [p[0] for p in profiles]
    if sorted(names) != sorted(PROFILE_NAMES) or len(names) != len(set(names)):
        problems.append(f'the profiles are {names}, not one each of {PROFILE_NAMES}')
    for kind, multiplier, table in profiles:
        if kind != table:
            problems.append(f'{kind} reads the {table} weights')
        if not 1 <= multiplier <= 30_000:
            problems.append(f'{kind} multiplies a day by {multiplier}')
    for name in PROFILE_NAMES:
        weights = tables.get(name)
        if weights is None:
            problems.append(f'{name} has no weight table')
            continue
        if len(weights) != HOURS:
            problems.append(f'{name} has {len(weights)} hours, not {HOURS}')
        if sum(weights) != SCALE:
            problems.append(f'{name} makes {sum(weights)}, not {SCALE}')
        if any(w < 0 for w in weights):
            problems.append(f'{name} has an hour below zero')
        if any(weights[:first_service_hour]):
            problems.append(f'{name} has travellers before {first_service_hour:02d}:00')
    return problems


def check_corridors(corridors, portals):
    problems = []
    seen = set()
    for c in corridors:
        name = f"{c['a']}-{c['b']}"
        key = frozenset((c['a'], c['b']))
        if c['a'] == c['b']:
            problems.append(f'{name} joins a region to itself')
        if c['a'] not in REGIONS or c['b'] not in REGIONS:
            problems.append(f'{name} leaves the five regions')
        if key in seen:
            problems.append(f'{name} is listed twice')
        seen.add(key)
        if c['base'] <= 0 or c['rail'] <= 0 or c['air'] <= 0:
            problems.append(f'{name} has a value of 0 or less')
        current, visited = c['a'], [c['a']]
        for portal in c['path']:
            if portal not in portals:
                problems.append(f'{name} crosses {portal}, which the catalog does not have')
                break
            ends = portals[portal]
            if current not in ends:
                problems.append(f'{name} reaches {portal} from {current}, which it does not touch')
                break
            current = ends[1] if current == ends[0] else ends[0]
            visited.append(current)
        else:
            if current != c['b']:
                problems.append(f'{name} ends in {current}, not {c["b"]}')
            if len(set(visited)) != len(visited):
                problems.append(f'{name} comes back to a region')
            if len(c['path']) != len(set(c['path'])):
                problems.append(f'{name} crosses a portal twice')
    for i, a in enumerate(REGIONS):
        for b in REGIONS[i + 1:]:
            if frozenset((a, b)) not in seen:
                problems.append(f'{a}-{b} is missing')
    if len(corridors) * 2 != len(REGIONS) * (len(REGIONS) - 1):
        problems.append(f'{len(corridors)} pairs make {len(corridors) * 2} one-way corridors, not 20')
    bases = []
    for a, b in RANKED:
        match = [c['base'] for c in corridors if frozenset((c['a'], c['b'])) == frozenset((a, b))]
        bases.append(match[0] if match else None)
    if None in bases or any(x <= y for x, y in zip(bases, bases[1:])):
        problems.append(f'the travellers of {RANKED} are {bases}, not falling')
    return problems


def check_curve(curve):
    if curve is None or len(curve.get('knots', [])) < 2 or len(curve) != 5:
        return ['the standard curve cannot be read']
    problems = []
    knots = curve['knots']
    if knots[0][1] != 9_500 or knots[-1][1] != 1_500:
        problems.append(f'the curve runs from {knots[0][1]} to {knots[-1][1]}, not 9500 to 1500')
    for minutes, bps in ((180, 8_500), (240, 5_500)):
        if time_share(curve, minutes) != bps:
            problems.append(f'the curve is {time_share(curve, minutes)} at {minutes} minutes, not {bps}')
    for minutes in range(181, 241):
        if time_share(curve, minutes) != 8_500 - (minutes - 180) * 50:
            problems.append(f'the wall is not straight at {minutes} minutes')
            break
    for air in (60, 150, 180, 240, 300, 400):
        for transfers in range(3):
            previous = None
            for rail in range(60, 401):
                share = rail_share(curve, rail, air, transfers)
                if not 1_500 <= share <= 9_500:
                    problems.append(f'the share is {share} at {rail} minutes, air {air}, {transfers} changes')
                if previous is not None and share > previous:
                    problems.append(f'the share rises at {rail} minutes, air {air}, {transfers} changes')
                if transfers and share > rail_share(curve, rail, air, transfers - 1):
                    problems.append(f'a change raises the share at {rail} minutes, air {air}')
                if rail <= 180 and transfers == 0 and not 8_500 <= share <= 9_500:
                    problems.append(f'the share is {share} at {rail} minutes, below three hours')
                previous = share
    return problems


def check_conservation(tables, first_service_hour, count=50):
    problems = []
    for name in PROFILE_NAMES:
        weights = tables.get(name)
        if weights is None or len(weights) != HOURS or sum(weights) != SCALE:
            continue
        for daily in [1, 7, 997, 123_457] + primes(count):
            hourly = largest_remainder(daily, weights)
            if sum(hourly) != daily:
                problems.append(f'{name}: {daily} travellers become {sum(hourly)}')
            if any(hourly[:first_service_hour]):
                problems.append(f'{name}: {daily} travellers put someone at night')
            for hour, (value, weight) in enumerate(zip(hourly, weights)):
                exact = daily * weight
                ceiling = exact // SCALE + (1 if exact % SCALE else 0)
                if not exact // SCALE <= value <= ceiling:
                    problems.append(f'{name}: {daily} travellers give hour {hour} {value}, off its share')
    return problems


def check_pinned(schedules, shares, tables, curve):
    problems = []
    if not schedules or not shares:
        problems.append('the tests pin no schedule or no share')
    for kind, daily, hourly in schedules:
        weights = tables.get(kind)
        if weights is None:
            problems.append(f'a pinned schedule names {kind}, which has no table')
        elif largest_remainder(daily, weights) != hourly:
            problems.append(f'the pinned {kind} schedule of {daily} is not {largest_remainder(daily, weights)}')
    if curve is not None and 'transferPenaltyMinutes' in curve:
        for rail, air, transfers, bps in shares:
            if rail_share(curve, rail, air, transfers) != bps:
                problems.append(f'the pinned share at {rail}/{air}/{transfers} is {bps}, not {rail_share(curve, rail, air, transfers)}')
    return problems


def audit(spec, engine, contracts, tests):
    problems = float_problems('MultiRegionDemandODSpec.swift', spec) + float_problems('MultiRegionDemandODEngine.swift', engine)
    first_service_hour = read_constant(spec, 'firstServiceHour')
    boundary = read_constant(spec, 'externalBoundaryShareBps')
    if first_service_hour != 6:
        problems.append(f'the first service hour is {first_service_hour}, not 6')
        first_service_hour = 6
    if boundary is None or not 0 <= boundary <= SCALE:
        problems.append(f'the external boundary share is {boundary}')
    tables = read_weights(spec)
    curve = read_curve(spec)
    problems += check_weights(tables, read_profiles(spec), first_service_hour)
    problems += check_corridors(read_corridors(spec), read_portals(contracts))
    problems += check_curve(curve)
    problems += check_conservation(tables, first_service_hour)
    schedules, shares = read_pinned(tests)
    problems += check_pinned(schedules, shares, tables, curve)
    return problems


def read(path):
    with open(os.path.join(ROOT, path), encoding='utf-8') as handle:
        return handle.read()


def check():
    problems = audit(read(SPEC), read(ENGINE), read(CONTRACTS), read(TESTS))
    corridors = read_corridors(read(SPEC))
    print(f'demand_od_audit: {len(corridors)} pairs ({len(corridors) * 2} one-way corridors), '
          f'{len(read_weights(read(SPEC)))} day profiles, {len(primes(50))} primes per profile')
    for problem in problems:
        print(f'- {problem}')
    print(f'demand_od_audit: {len(problems)} problems')
    return 1 if problems else 0


# MARK: - Self-test

def selftest():
    weights = [0] * 6 + [500] * 18 + [0] * 0
    weights[-1] += SCALE - sum(weights)
    spec = f'''
    // A Double in a comment is fine, "and 1.5 in a string" too.
    static let firstServiceHour = 6
    static let externalBoundaryShareBps = 3_000
    static let weekdayBusinessWeights: [Int] = [{", ".join(map(str, weights))}]
    static let weekendLeisureWeights: [Int] = [{", ".join(map(str, weights))}]
    static let goldenWeekPeakWeights: [Int] = [{", ".join(map(str, weights))}]
    hourlyProfile(.weekdayBusiness, multiplier: 10_000, weekdayBusinessWeights),
    hourlyProfile(.weekendLeisure, multiplier: 9_200, weekendLeisureWeights),
    hourlyProfile(.goldenWeekPeak, multiplier: 14_000, goldenWeekPeakWeights),
    public static let standard: RailAirShareCurve = {{
        Knot(minutes: 60, bps: 9_500), Knot(minutes: 180, bps: 8_500), Knot(minutes: 240, bps: 5_500),
        Knot(minutes: 300, bps: 2_500), Knot(minutes: 420, bps: 1_500),
        contestedFromMinutes: 180, transferPenaltyMinutes: 15, airAdjustmentBpsPerMinute: 20, airAdjustmentCapBps: 1_000
    }}()
    '''
    pairs = [('jpTokyo', 'jpNagoya', 45_000, ['e']), ('jpTokyo', 'jpKansai', 60_000, ['e', 'c']),
             ('jpTokyo', 'jpSanyo', 14_000, ['e', 'c', 's']), ('jpTokyo', 'fukuoka', 12_000, ['e', 'c', 's', 'k']),
             ('jpNagoya', 'jpKansai', 28_000, ['c']), ('jpNagoya', 'jpSanyo', 8_000, ['c', 's']),
             ('jpNagoya', 'fukuoka', 6_000, ['c', 's', 'k']), ('jpKansai', 'jpSanyo', 30_000, ['s']),
             ('jpKansai', 'fukuoka', 16_000, ['s', 'k']), ('jpSanyo', 'fukuoka', 18_000, ['k'])]
    spec += '\n'.join(f'corridorPair(.{a}, .{b}, base: {base}, rail: 100, air: 200, [{", ".join(chr(34) + p + chr(34) for p in path)}]),'
                      for a, b, base, path in pairs)
    contracts = '\n'.join(['portal("k", .fukuoka, .jpSanyo,', 'portal("s", .jpSanyo, .jpKansai,',
                           'portal("c", .jpKansai, .jpNagoya,', 'portal("e", .jpNagoya, .jpTokyo,'])
    tests = (f'PinnedSchedule(.weekdayBusiness, 997, [{", ".join(map(str, largest_remainder(997, weights)))}])\n'
             f'PinnedShare(rail: 238, air: 235, transfers: 0, bps: 5_540)\n')
    assert audit(spec, 'let a: Int = 1...10_000', contracts, tests) == [], audit(spec, '', contracts, tests)

    assert float_problems('x', 'let a: Double = 1') == ['x: uses the floating-point type Double']
    assert float_problems('x', 'let a = 1.5') == ['x: has the floating-point literal 1.5']
    assert float_problems('x', 'let a = 0..<6; b = 1...9; c = x.0') == []
    assert float_problems('x', '/* Float */ let a = "2.5" // Double') == []

    bad = spec.replace('weekendLeisureWeights: [Int] = [0, 0', 'weekendLeisureWeights: [Int] = [1, 0')
    assert any('weekendLeisure makes 10001' in p for p in audit(bad, '', contracts, tests))
    assert any('weekendLeisure has travellers before 06:00' in p for p in audit(bad, '', contracts, tests))
    bad = spec.replace("corridorPair(.jpSanyo, .fukuoka, base: 18000, rail: 100, air: 200, [\"k\"]),", '')
    assert 'fukuoka-jpSanyo is missing' in audit(bad, '', contracts, tests), audit(bad, '', contracts, tests)
    bad = spec.replace('base: 60000', 'base: 1000')
    assert any('not falling' in p for p in audit(bad, '', contracts, tests))
    bad = spec.replace('["e", "c"]', '["c", "e"]')
    assert any('jpTokyo-jpKansai reaches c from jpTokyo' in p for p in audit(bad, '', contracts, tests))
    bad = spec.replace('Knot(minutes: 240, bps: 5_500)', 'Knot(minutes: 240, bps: 6_500)')
    assert any('at 240 minutes, not 5500' in p for p in audit(bad, '', contracts, tests))
    assert any('rises' in p for p in check_curve({'knots': [(60, 9_500), (180, 8_500), (240, 5_500), (420, 1_500)],
                                                  'contestedFromMinutes': 180, 'transferPenaltyMinutes': 15,
                                                  'airAdjustmentBpsPerMinute': -20, 'airAdjustmentCapBps': 1_000}))
    assert any('pinned share' in p for p in audit(spec, '', contracts, tests.replace('5_540', '5_541')))
    assert any('pinned weekdayBusiness' in p for p in audit(spec, '', contracts, tests.replace('997, [', '998, [')))
    assert audit(spec, 'let x: Float = 0', contracts, tests) == ['MultiRegionDemandODEngine.swift: uses the floating-point type Float']

    assert largest_remainder(7, [0] * 6 + [5_000, 5_000] + [0] * 16)[6:8] == [4, 3], 'a tie goes to the earlier hour'
    assert largest_remainder(1, weights) == [0] * 23 + [1], 'the heaviest hour takes the one traveller'
    assert sum(largest_remainder(123_457, weights)) == 123_457
    assert len(primes(50)) == 50 and primes(50)[:4] == [2, 3, 5, 7] and len(set(primes(50))) == 50
    assert rail_share({'knots': [(60, 9_500), (180, 8_500), (240, 5_500), (300, 2_500), (420, 1_500)],
                       'contestedFromMinutes': 180, 'transferPenaltyMinutes': 15, 'airAdjustmentBpsPerMinute': 20,
                       'airAdjustmentCapBps': 1_000}, 295, 175, 0) == 1_750
    print('demand_od_audit: self-test passed')
    return 0


if __name__ == '__main__':
    arguments = sys.argv[1:]
    if arguments == ['--selftest']:
        sys.exit(selftest())
    elif arguments == ['--check']:
        sys.exit(check())
    else:
        print(__doc__)
        sys.exit(2)
