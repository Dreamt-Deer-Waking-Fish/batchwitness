"""Same synthetic input as cmd/measure. No I/O or validation in timed rounds."""
from time import perf_counter
from cover_baseline import changes


def sample():
    names = [str(10000 + i) + "0123456789" for i in range(4096)]
    before = [{"id": str(i), "items": names} for i in range(8)]
    after = [{"id": str(i), "items": names.copy()} for i in range(8)]
    for i, row in enumerate(after):
        row["items"][i] = f"other-{i}"
    return {"before": before, "after": after}


if __name__ == "__main__":
    data = sample()
    expected = {"lost": data["before"][0]["items"][:8], "gained": ["other-0"]}
    if changes(data) != expected:
        raise ValueError("unexpected baseline result")
    rounds = 12
    start = perf_counter()
    results = [changes(data) for _ in range(rounds)]
    elapsed = perf_counter() - start
    if results != [expected] * rounds:
        raise ValueError("unstable baseline")
    print(f"rounds={rounds} lengths=8,1 solve_ms={1000 * elapsed:.1f}")
