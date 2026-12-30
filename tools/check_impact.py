"""Independent exact oracle for the release fixtures and downstream examples.

Instead of inclusion-exclusion over row subsets, carry a distribution over
the rows that still accept a request. Grouping names with identical support
keeps this check small even for the large fixtures. No MoonBit output is
used to seed the search.
"""

from collections import defaultdict
from itertools import combinations
from math import comb
from random import Random

from report_checks import same_report


def support_distribution(rows, names):
    groups = defaultdict(list)
    for name in sorted(names):
        owners = frozenset(key for key, items in rows.items() if name in items)
        groups[owners].append(name)
    states = {}
    for owners, group in groups.items():
        # Index 0 counts all nonempty sizes, 1..8 count a single size each.
        ways = [(1 << len(group)) - 1] + [comb(len(group), k) for k in range(1, 9)]
        following = dict(states)  # Take none of this group. Values are never mutated.

        def merge(key, counts, candidate):
            if key in following:
                previous, first = following[key]
                counts = [x + y for x, y in zip(counts, previous, strict=True)]
                candidate = min(candidate, first, key=lambda seq: (len(seq), seq))
            following[key] = counts, candidate

        # Taking any nonempty subset has exactly the same effect on support.
        # Its best representative is a singleton containing the first name.
        merge(owners, ways, [group[0]])
        for support, (counts, first) in states.items():
            combined = [counts[0] * ways[0]]
            for k in range(1, 9):
                combined.append(sum(counts[k - i] * ways[i] for i in range(1, k)))
            merge(support & owners, combined, sorted(first + [group[0]]))
        states = following
    return states


def partition(rows, names):
    categories = ('neither', 'lost', 'gained', 'kept')
    totals = {category: [0] * 9 for category in categories}
    best = {}
    for support, (counts, first) in support_distribution(rows, names).items():
        sides = {side for side, _ in support}
        key = categories[('before' in sides) + 2 * ('after' in sides)]
        for i, n in enumerate(counts):
            totals[key][i] += n
        if key not in best or (len(first), first) < (len(best[key]), best[key]):
            best[key] = first
    expected = [(1 << len(names)) - 1] + [comb(len(names), k) for k in range(1, 9)]
    if [sum(v[i] for v in totals.values()) for i in range(9)] != expected:
        raise AssertionError("support oracle failed to conserve the request universe")
    return totals, best


def direct_cases():
    rng = Random(7843)
    vocab = list("!AB") + ["a", "aa", "ab", "x", "y", "~"]
    for left in range(9):
        for right in range(9):
            rows = {(side, str(i)): {v for v in vocab if rng.randrange(3)}
                    for side, size in (("before", left), ("after", right)) for i in range(size)}
            yield rows
    # Several nonzero sizes beyond eight. Keep the 81 seeded cases above.
    full = set("abcdefghijkl")
    short = set("abcdefgh")
    for a, b in [([full], [short]), ([short], [full]),
                 ([full - {"a"}, full - {"b"}], [full - {"c"}, full - {"d"}]),
                 ([full, full], [full, set()])]:
        yield {(side, str(i)): items for side, seq in (("before", a), ("after", b))
               for i, items in enumerate(seq)}


def check_oracle():
    """Check grouping, convolution and lexical tie breaks without grouping."""
    runs = 0
    for rows in direct_cases():
        a, b = ([s for (tag, _), s in rows.items() if tag == side] for side in ("before", "after"))
        for names in (set().union(*a, *b), set().union(*a) & set().union(*b)):
            count = {k: [0] * 9 for k in ("neither", "lost", "gained", "kept")}
            first = {}
            for size in range(1, len(names) + 1):
                for request in combinations(sorted(names), size):
                    old = any(set(request) <= r for r in a)
                    new = any(set(request) <= r for r in b)
                    key = ("kept" if new else "lost") if old else ("gained" if new else "neither")
                    first.setdefault(key, list(request))
                    count[key][0] += 1
                    if size <= 8:
                        count[key][size] += 1
            if partition(rows, names) != (count, first):
                raise AssertionError(("support oracle vs enumeration", rows, names))
            runs += 1
    print(f"PASS support oracle vs direct enumeration for {runs} scopes")


def evidence(rows, side, request):
    if not request:
        return None
    source, rejected = [], []
    for (owner, key), items in sorted(rows.items()):
        missing = sorted(set(request) - items)
        if owner != side:
            if not missing:
                raise AssertionError("the oracle's rejection was actually supported")
            rejected.append({"target": key, "missing": missing})
        elif not missing:
            source.append(key)
    if not source:
        raise AssertionError("the oracle's request lacks an origin")
    return {"request": request, "origins": source, "rejected": rejected}


def check_impact(label, manifest, report, audit):
    """Check counts, canonical requests, gap proofs and every larger sample."""
    def equal(actual, expected, field):
        if not same_report(actual, expected):
            raise ValueError((label, field, str(actual)[:200], str(expected)[:200]))

    rows = {(side, r['id']): set(r['items'])
            for side in ('before', 'after') for r in manifest[side]}
    if len(rows) != len(manifest['before']) + len(manifest['after']):
        raise ValueError((label, "same-side duplicate ID"))
    left, right = (set().union(*(items for (s, _), items in rows.items() if s == side))
                   for side in ('before', 'after'))
    expected = {"format": "batchwitness/impact/1", "domain": manifest["domain"],
                "status": "ok", "semantics": "independent"}
    for scope, names in (("full", left | right), ("retained", left & right)):
        counts, first = partition(rows, names)
        view = {"names": len(names), "bySize": [],
                "totals": {k: str(counts[k][0]) for k in ("kept", "lost", "gained")}}
        expected[scope] = view
        for direction, side in (("lost", "before"), ("gained", "after")):
            view[direction] = evidence(rows, side, first.get(direction))
            if scope == "full":
                equal(audit[direction], view[direction], "audit." + direction)
        for k in range(1, 9):
            row = {"size": k, "possible": str(comb(len(names), k)),
                   **{key: str(v[k]) for key, v in counts.items()}}
            for direction, side in (("lost", "before"), ("gained", "after")):
                key = direction + "Example"
                sample = report[scope]["bySize"][k - 1][key]
                if not counts[direction][k]:
                    row[key] = None
                elif len(first[direction]) == k:
                    row[key] = first[direction]
                else:
                    # Only the first nonzero size promises a canonical choice.
                    if (not isinstance(sample, list) or sample != sorted(set(sample))
                            or len(sample) != k or not set(sample) <= names):
                        raise ValueError((label, scope, k, key, "invalid example"))
                    evidence(rows, side, sample)
                    row[key] = sample
            view["bySize"].append(row)
        equal(report[scope], view, scope)
    equal(report, expected, "impact")
