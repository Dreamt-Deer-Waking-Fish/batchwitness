"""Reconstruct the derived examples from pinned public data. No network by default."""
from __future__ import annotations

import argparse
import hashlib
import json
import re
import sys
import tomllib
from collections import Counter
from pathlib import Path
from urllib.parse import quote, unquote, urlsplit
from urllib.request import urlopen

EXAMPLES = Path(__file__).resolve().parents[1] / 'examples'
TAGS = [os + str(v) for os in 'LW' for v in range(11, 15)]
FOCUS = {'CMake 3.31.6', 'GNU C++ 14.x', 'Gradle 9.9.1'}
WHEELS = {'pywin32', 'pyyaml-ft', 'ray'}


def check(condition, message):
    if not condition:
        raise ValueError(message)


def source(cache, repo, pin, platform, fetch):
    rev = pin['ref']
    check(re.fullmatch('[0-9a-f]{40}', rev), 'invalid commit')
    if repo == 'actions/runner-images':
        check(platform in ('2204', '2404', '2604'), 'platform')
        tail = f'images/ubuntu/Ubuntu{platform}-Readme.md'
        key = f'runner-history/{platform}-{rev[:9]}.md'
        digest = pin['sha256'][platform]
    else:
        check(repo == 'PrefectHQ/prefect', 'repository')
        tail, key, digest = 'uv.lock', 'locks/' + rev[:12] + '.lock', pin['sha256']
    path = cache / key
    if not path.exists() and fetch:
        url = f'https://raw.githubusercontent.com/{repo}/{rev}/{tail}'
        with urlopen(url, timeout=60) as r:
            raw = r.read(16 * 1024 * 1024 + 1)
        check(hashlib.sha256(raw).hexdigest() == digest, 'upstream mismatch ' + key)
        path.parent.mkdir(parents=True, exist_ok=True)
        with path.open('xb') as f:
            f.write(raw)
    raw = path.read_bytes()
    check(hashlib.sha256(raw).hexdigest() == digest, 'local mismatch ' + key)
    return raw.decode('utf-8')


def tools(markdown):
    """Selected hyphen bullets with two- or three-component numeric versions."""
    part = title = ''
    values = set()
    for line in markdown.splitlines():
        if re.match(r'^#{1,2} ', line):
            title = part = ''
        if line.startswith('### '):
            title, part = line[4:], ''
        if line.startswith('#### '):
            part = line[5:]
        if re.match(r'^#{5,} ', line):
            part = ''
        if not line.startswith('- '):
            continue
        if title == 'Cached Tools' and part:
            name, versions = 'cache ' + part, line[2:]
        elif title in ('Language and Runtime', 'Tools', 'Project Management', 'Package Management'):
            match = re.fullmatch(r'- (.*?):? (\d+.*)', line)
            if not match:
                continue
            name, versions = match.groups()
        else:
            continue
        for value in versions.split(', '):
            match = re.fullmatch(r'(\d+\.\d+(?:\.\d+)?)(?: .*)?', value)
            if match:
                version = match[1]
                if name in ('GNU C++', 'GNU Fortran', 'Clang'):
                    version = version.split('.')[0] + '.x'
                values.add(name + ' ' + version)
    return values


def targets():
    from packaging.tags import Tag, cpython_tags, compatible_tags
    exact, broad = {}, {}
    linux = [f'manylinux_2_{x}_x86_64' for x in range(39, 4, -1)]
    linux.extend(['manylinux2014_x86_64', 'manylinux2010_x86_64', 'manylinux1_x86_64'])
    for dest in TAGS:
        v = int(dest[1:])
        cp = f'cp3{v}'
        platforms = ['win_amd64'] if dest[0] == 'W' else linux
        direct = ['win_amd64'] if dest[0] == 'W' else ['manylinux2014_x86_64', 'manylinux_2_17_x86_64']
        exact[dest] = {Tag(cp, cp, p) for p in direct}
        broad[dest] = set(cpython_tags((3, v), abis=[cp], platforms=platforms))
        broad[dest].update(compatible_tags((3, v), interpreter=cp, platforms=platforms))
    return exact, broad


def wheel_inventory(text):
    from packaging.utils import canonicalize_name, parse_wheel_filename
    from packaging.version import Version
    from packaging.specifiers import SpecifierSet
    lock = tomllib.loads(text)
    requirement = SpecifierSet(lock['requires-python'])
    check(all(f'3.{v}.3' in requirement for v in range(11, 15)), 'version range')
    counts = Counter(canonicalize_name(x['name']) for x in lock['package'])
    versions = {}
    rows = {}
    for entry in lock['package']:
        name = canonicalize_name(entry['name'])
        if counts[name] != 1 or not entry.get('version'):
            continue
        tags = set()
        for file in entry.get('wheels', []):
            filename = unquote(urlsplit(file['url']).path.rsplit('/', 1)[-1])
            distribution, version, _, wheel_tags = parse_wheel_filename(filename)
            check(distribution == name and version == Version(entry['version']), 'wheel identity ' + filename)
            tags.update(wheel_tags)
        versions[name] = entry['version']
        rows[name] = tags
    return rows, versions


def paths_for_example(cache, pin, fetch):
    """Pin only the sorted path and blob pairs, not mutable PR metadata."""
    check(pin['number'] == 53643 and re.fullmatch('[0-9a-f]{40}', pin['head']), 'Moby pin')
    path = cache / 'moby-p53643-files.json'
    if not path.exists() and fetch:
        url = 'https://api.github.com/repos/moby/moby/pulls/53643/files?per_page=100'
        with urlopen(url, timeout=60) as r:
            raw = r.read(2 * 1024 * 1024 + 1)
        files = json.loads(raw)
    else:
        files = json.loads(path.read_bytes())
    check(isinstance(files, list) and len(files) == 2, 'Moby files response')
    pairs = sorted([[item['filename'], item['sha']] for item in files])
    digest = hashlib.sha256(json.dumps(pairs, separators=(',', ':')).encode()).hexdigest()
    check(digest == pin['path_blob_sha256'] and [p[0] for p in pairs] == pin['paths'], 'Moby path change')
    if not path.exists():
        path.parent.mkdir(parents=True, exist_ok=True)
        with path.open('xb') as f:
            f.write(raw)
    return set(pin['paths'])


def manifest(domain, before, after):
    def serialize(rows):
        result = []
        for k, names in sorted(rows.items()):
            tokens = sorted(quote(n, safe='-._~+/') for n in names)
            check(all(0 < len(t) <= 128 for t in tokens), 'invalid length ' + k)
            check({unquote(t) for t in tokens} == set(names), 'encoding ' + k)
            result.append({'id': k, 'items': tokens})
        return result
    return {'format': 'batchwitness/1', 'domain': domain, 'semantics': 'independent',
            'before': serialize(before), 'after': serialize(after)}


def build(cache, fetch=False):
    from importlib.metadata import version
    check(sys.version_info[:2] == (3, 11), 'use Python 3.11 for extraction')
    check(version('packaging') == '26.2', 'use packaging==26.2')
    pinned = json.loads((EXAMPLES / 'sources.json').read_bytes())
    repo = 'actions/runner-images'
    images = [{p: tools(source(cache, repo, pin, p, fetch)) for p in ('2204', '2404', '2604')}
              for pin in pinned[repo]]
    check([len(set.union(*r.values())) for r in images] == [158, 173], 'tool scope')
    focused = [{p: items & FOCUS for p, items in rows.items()} for rows in images]
    yield 'runner-focus', manifest('runner/three-v1', *focused)
    yield 'runner-full', manifest('runner/version-bullets-v1', *images)

    # Same starting point. Include the two other Ubuntu updates later that UTC day.
    close = images[1].copy()
    for p, pin in pinned['later_that_day'].items():
        close[p] = tools(source(cache, repo, pin, p, fetch))
    yield 'runner-day', manifest('runner/version-bullets-v1', images[0], close)

    repo = 'PrefectHQ/prefect'
    (a, old), (b, new) = [wheel_inventory(source(cache, repo, pin, None, fetch)) for pin in pinned[repo]]
    check([(n, old[n], new[n]) for n in sorted(WHEELS)] == [
        ('pywin32', '311', '312'), ('pyyaml-ft', '8.0.0', '8.0.0'), ('ray', '2.56.0', '2.59.0')
    ], 'versions')
    check([len(a), len(b)] == [352, 357], 'unique versioned names')
    common = a.keys() & b.keys()
    check(len(common) == 346, 'lock scope')
    exact, broad = targets()
    for mode, tags, names in [('focus', exact, WHEELS), ('exact', exact, common),
                              ('broad', broad, common)]:
        rows = [{p: {n for n in names if items[n] & tags[p]} for p in TAGS} for items in (a, b)]
        count = {'focus': 3, 'exact': 37, 'broad': 343}[mode]
        check([len(set.union(*s.values())) for s in rows] == [count, count], 'wheel predicate')
        check(set.union(*rows[0].values()) == set.union(*rows[1].values()), 'wheel name set')
        yield 'wheel-' + mode, manifest('wheel/' + mode + '-v1', *rows)

    # An explicit policy thought experiment on two known paths, not glob evaluation.
    paths = paths_for_example(cache, pinned['moby/moby'], fetch)
    groups = {p: {x for x in paths if x.startswith(p + '/')} for p in ('integration', 'integration-cli')}
    check(len(paths) == 2 and all(len(r) == 1 for r in groups.values()), 'path scope')
    yield 'paths', manifest('path/two-groups-v1', {'combined': paths}, groups)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('cache', type=Path, help='raw source directory')
    parser.add_argument('--fetch', action='store_true', help='fetch only missing pinned public text files')
    parser.add_argument('--write', action='store_true', help='create missing examples, never overwrite')
    args = parser.parse_args()
    for name, value in build(args.cache, args.fetch):
        path = EXAMPLES / (name + '.json')
        if args.write and not path.exists():
            with path.open('xb') as f:
                f.write((json.dumps(value, indent=2) + '\n').encode())
        check(json.loads(path.read_bytes()) == value, name)
        print('matched', name)
