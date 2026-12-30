"""Replay every example, enumerate the minimal length and verify all placement edits."""
from __future__ import annotations

import json
import subprocess
from itertools import combinations
from pathlib import Path

from cover_baseline import changes

ROOT = Path(__file__).resolve().parents[1]
EXPECTED = {
    'first': (['cmake', 'g++', 'gradle'], None, 1),
    'paths': (['integration-cli/docker_api_network_test.go',
               'integration/network/network_linux_test.go'], None, 1),
    'runner-focus': (['CMake%203.31.6', 'GNU%20C++%2014.x', 'Gradle%209.9.1'], None, 1),
    'runner-full': (['Ansible%202.21.6', 'Lerna%2010.1.1'], ['AzCopy%2010.34.2'], 14),
    'runner-day': (['AzCopy%2010.34.1'], ['Ansible%202.22.0'], 42),
    'wheel-focus': (None, ['pywin32', 'pyyaml-ft', 'ray'], 0),
    'wheel-exact': (['pytest-codspeed', 'snowflake-connector-python'],
                    ['coverage', 'pyyaml-ft', 'ray'], 1),
    'wheel-broad': (None, ['pywin32', 'pyyaml-ft', 'ray'], 0),
}


def check(ok, label):
    if not ok:
        raise ValueError(label)


def audit(value, status):
    proc = subprocess.run(['node', 'tools/batchwitness.mjs', '--fail-on-loss', '-'],
                          cwd=ROOT, input=json.dumps(value).encode(), capture_output=True, timeout=30)
    check(proc.returncode == status and not proc.stderr, (value['domain'], 'CLI', proc.stderr[:80]))
    report = json.loads(proc.stdout)
    check(report['witnessesVerified'] and report['placementChecked'], 'missing check')
    return report


def direct(source, target, limit=3):
    """Ascending request tuples only. No search when full rows prove inclusion."""
    src = [set(r['items']) for r in source]
    dst = [set(r['items']) for r in target]
    if all(not s or any(s <= t for t in dst) for s in src):
        return None
    names = sorted(set().union(*src))

    def bitset(rows):
        return {x: sum(1 << i for i, r in enumerate(rows) if x in r) for x in names}

    left, right = bitset(src), bitset(dst)
    for size in range(1, limit + 1):
        for request in combinations(names, size):
            a, b = -1, -1
            for name in request:
                a &= left[name]
                b &= right[name]
            if a and not b:
                return list(request)
    raise AssertionError('witness exceeds the explicit fixture search limit')


def minimum(before, after):
    """Independent branch and bound on concrete (destination, name) cells.

    Each row forces at least one of its candidate sets to be present. Branch
    on the most restrictive unmet row. Monotone set union bounds the cost.
    A witness or the production plan is never used to seed the search.
    """
    need = [set(r['items']) for r in before if r['items']]
    dst = [set(r['items']) for r in after]
    if not need:
        return 0
    if not dst:
        return None
    choices = []
    for row in need:
        options = [frozenset((i, n) for n in row - d) for i, d in enumerate(dst)]
        if all(options):
            choices.append(options)
    best = sum(min(map(len, options)) for options in choices)

    def visit(paid):
        nonlocal best
        branch = None
        for options in choices:
            if any(delta <= paid for delta in options):
                continue
            possible = [paid | s for s in options if len(paid | s) < best]
            if not possible:
                return
            if branch is None or len(possible) < len(branch):
                branch = possible
        if branch is None:
            best = len(paid)
            return
        for option in sorted(branch, key=len):
            if len(option) < best:
                visit(option)

    visit(frozenset())
    return best


def routes(src, dst):
    output = []
    for r in sorted(src, key=lambda x: x['id']):
        targets = sorted(x['id'] for x in dst if r['items'] and set(r['items']) <= set(x['items']))
        status = 'vacant' if not r['items'] else 'fits' if targets else 'stranded'
        output.append(dict(source=r['id'], status=status, targets=targets))
    return output


def validate(name, value, out, edits=None, *, advisory=False):
    before, after = value['before'], value['after']
    src = {r['id']: set(r['items']) for r in before}
    dst = {r['id']: set(r['items']) for r in after}
    a, b = routes(before, after), routes(after, before)
    check(a == out['forward'] and b == out['backward'], (name, 'routes'))
    loss, gain = [any(r['status'] == 'stranded' for r in group) for group in (a, b)]
    relation = [['equivalent', 'expanded'], ['reduced', 'incomparable']][loss][gain]
    check(relation == out['relation'], (name, 'relation'))
    plan = out['restoration']
    optimal = minimum(before, after)
    if optimal is None:
        check(plan == {'status':'no_destination'}, (name, 'nonexistent target'))
        return None
    check(plan['additions'] == optimal and (edits is None or edits == optimal), (name, 'minimum'))
    check(sum(len(p['add']) for p in plan['placements']) == optimal, (name, 'cell count'))
    check([p['target'] for p in plan['placements']] == sorted(dst), (name, 'one patch per target'))
    assigned = {}
    for patch in plan['placements']:
        d = patch['target']
        required = set()
        for row in patch['assigned']:
            check(row not in assigned, (name, 'repeated source'))
            assigned[row] = d
            required.update(src[row])
        check(sorted(required - dst[d]) == patch['add'], (name, d, 'delta'))
        dst[d].update(patch['add'])
    check(assigned.keys() == {k for k in src if src[k]}, (name, 'lost source'))
    check(all(src[k] <= dst[d] for k, d in assigned.items()), name)
    check(max(map(len, dst.values()), default=0) == plan['maxItems'], (name, 'width'))
    size = 2 * len(value['domain']) + sum(len(i) + sum(map(len, v))
        for table in (src, dst) for i, v in table.items())
    check(size == plan['normalizedPairBytes'], (name, 'bytes'))
    check(plan['fitsRows'] == (plan['maxItems'] <= 4096) and
          plan['fitsBytes'] == (size <= 1048576), (name, 'capacity'))
    check(plan['fitsLimits'] == (plan['fitsRows'] and plan['fitsBytes']), (name, 'joint cap'))
    if advisory:
        check(not plan['fitsLimits'], (name, 'expected advisory'))
        return optimal
    check(plan['fitsLimits'], (name, 'replay capacity'))
    norm = lambda table: [{'id': k, 'items': sorted(v)} for k, v in table.items()]
    replay = audit(dict(value, before=norm(src), after=norm(dst)), 0)
    check(replay['lost'] is None and replay['restoration']['additions'] == 0, (name, 'replay'))
    return optimal


def test(name):
    entry = ROOT / 'examples' / (name + '.json')
    value = json.loads(entry.read_bytes())
    lost, gained, edits = EXPECTED[name]
    out = audit(value, int(bool(lost)))
    before, after = value['before'], value['after']
    backward = audit(dict(value, before=after, after=before), int(bool(gained)))
    baseline = changes(value)
    for side, reverse, src, dst, want in (
        ('lost', 'gained', before, after, lost), ('gained', 'lost', after, before, gained)
    ):
        claim = out[side]
        check(claim == backward[reverse], (name, 'orientation'))
        check((claim and claim['request']) == direct(src, dst) == baseline[side] == want, (name, side))
        if claim:
            check(sorted(r['id'] for r in src if set(want) <= set(r['items'])) == claim['origins'], name)
            gaps = [{'target': r['id'], 'missing': sorted(set(want) - set(r['items']))} for r in sorted(dst, key=lambda x: x['id'])]
            check(gaps == claim['rejected'], (name, 'omitted gap'))

    first = validate(name, value, out, edits)
    other = validate(name + ' reverse', dict(value, before=after, after=before), backward)
    print('PASS', name, out['relation'], 'edits', first, 'reverse', other)


def controls():
    def test_table(names, rows):
        return dict(format='batchwitness/1', domain='test', semantics='independent',
                    before=[dict(id='s', items=names)],
                    after=[dict(id=str(i), items=r) for i, r in enumerate(rows)])
    a = ['d', 'b', '%25', 'a']
    cases = [
        (test_table(a, [[s for s in a if s != i] for i in a]), sorted(a), 1),
        (test_table(a, [[], a[::-1]]), None, 0),
        (test_table(a, []), ['%25'], None),
        (test_table([], []), None, 0),
        (test_table(['a', 'a'], [[]]), ['a'], 1),
    ]
    # Paying the nearest gap for each row independently would cost 2 + 3.
    shared = test_table([], [])
    shared['before'] = [dict(id='B', items=list('abdef')), dict(id='A', items=list('abcf'))]
    shared['after'] = [dict(id='Y', items=list('de')), dict(id='X', items=list('cf'))]
    cases.append((shared, ['a'], 4))
    # Two independent shared-name clusters. Their own targets are cheaper.
    grouped = test_table([], [])
    grouped['before'] = [dict(id=i, items=[i, 'p' if i in 'ab' else 'q']) for i in 'dcba']
    grouped['after'] = [dict(id='Y', items=['d','c']), dict(id='X', items=['b','a'])]
    cases.append((grouped, ['p'], 2))
    # Neither row's nearest target appears in the unique optimum.
    joint = test_table([], [])
    common = ['u1','u2','u3','u4']
    joint['before'] = [dict(id=c, items=[c+'1', c+'2', c+'3'] + common) for c in 'ba']
    joint['after'] = [dict(id='Y', items=['b1','b2','b3']), dict(id='X', items=['a1','a2','a3']),
                      dict(id='Z', items=['a1','a2','b1','b2'])]
    cases.append((joint, ['u1'], 6))
    for value, lost, edits in cases:
        result = audit(value, int(bool(lost)))
        check(direct(value['before'], value['after'], limit=4) == lost, 'control size')
        check((result['lost'] and result['lost']['request']) == lost, 'control loss')
        check(validate('control', value, result) == edits, 'control edits')
        if value is joint:
            check(result['restoration']['placements'][2] ==
                  dict(target='Z', assigned=['a', 'b'], add=['a3','b3',*common]), 'non-nearest target')
        reverse = dict(value, before=value['after'], after=value['before'])
        baseline = changes(value)
        other = audit(reverse, int(bool(baseline['gained'])))
        validate('control reverse', reverse, other)
        for key, swap, spec in [('lost', 'gained', value), ('gained', 'lost', reverse)]:
            claim = result[key]
            check(claim == other[swap], 'control symmetry')
            check((claim and claim['request']) == baseline[key], 'control baseline')
            if claim:
                need = set(claim['request'])
                check(claim['origins'] == sorted(r['id'] for r in spec['before']
                      if need <= set(r['items'])), 'origin list')
                check(claim['rejected'] == [dict(target=r['id'], missing=sorted(need-set(r['items'])))
                    for r in sorted(spec['after'], key=lambda x: x['id'])], 'missing list')
    for n, width, rows_fit, bytes_fit in [(2049, 9, False, True), (2040, 128, True, False),
                                          (2700, 96, False, False)]:
        def row(i):
            return dict(id=i, items=[(i+str(nr)).ljust(width, i) for nr in range(n)])
        v = test_table([], [[]])
        v['before'] = [row('a'), row('b')]
        if not bytes_fit:
            v['after'] = [row('x'), row('y')]
        r = audit(v, 1)
        check(validate('oversize', v, r, advisory=True) == 2*n, 'oversize minimum')
        plan = r['restoration']
        check((plan['fitsRows'], plan['fitsBytes']) == (rows_fit, bytes_fit), 'oversize flags')
    print('PASS', len(cases), 'bidirectional controls, 3 advisory-only capacity checks')


if __name__ == '__main__':
    included = {p.stem for p in (ROOT / 'examples').glob('*.json')} - {'sources'}
    check(included == EXPECTED.keys(), 'unexamined examples')
    for key in EXPECTED:
        test(key)
    controls()
