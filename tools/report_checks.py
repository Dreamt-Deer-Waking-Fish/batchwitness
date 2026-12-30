"""Compare complete reports without losing duplicate keys or JSON scalar types."""

import json


def _object(pairs):
    out = {}
    for name, value in pairs:
        if name in out:
            raise ValueError("duplicate output key: " + name)
        out[name] = value
    return out


def _invalid(value):
    raise ValueError("non-standard number: " + value)


def read_report(raw):
    data = json.loads(raw, object_pairs_hook=_object, parse_constant=_invalid)
    if type(data) is not dict:
        raise ValueError("report must be an object")
    return data


def same_report(left, right):
    # Python considers True == 1 and False == 0. The wire format does not.
    def key(obj):
        return json.dumps(obj, sort_keys=True, allow_nan=False, separators=(",", ":"))
    return key(left) == key(right)


def check_comparator():
    for raw in [r'{"a":0,"\u0061":1}', '{"child":{"x":1,"x":2}}', '{"x":NaN}', '[]']:
        try:
            read_report(raw)
        except ValueError:
            continue
        raise RuntimeError("invalid report accepted")
    first = read_report('{"n":[1,0],"b":true}')
    if not same_report(first, read_report('{"b":true,"n":[1,0]}')):
        raise RuntimeError("changed key order should be immaterial")
    for other in ['{"n":[1,0],"b":1}', '{"n":[true,false],"b":true}', '{"n":[0,1],"b":true}']:
        if same_report(first, read_report(other)):
            raise RuntimeError("report comparison ignored types or array order")
