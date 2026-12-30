# Which requests moved?

A row is a named finite set. A catalog accepts a nonempty request if some **single** row contains every requested name. Every subset is allowed. Features are independent predicates fixed by the caller. The same token must mean the same thing across the two catalogs.

### Coverage

If a row is contained in another, every request on the first works on the second. Conversely, a nonempty row is itself a valid request. Thus comparing each nonempty source row with all target rows decides inclusion. An empty source row is recorded as vacant even if the destination has no rows. This argument fails when a row cannot legally be requested in full, for example if two entries are mutually exclusive.

Rows are sorted at construction. Testing one pair uses a merge scan in O(p+q) string comparisons for row lengths p and q. The returned routes keep every accepting row ID, including duplicate inventories under distinct IDs.

### One smallest change

First take a single source row. For each name x, mark the target rows missing x. A request fails everywhere exactly when its masks together mark every target. The problem on this row is minimum set cover over target indices. Source names can number in the thousands, but the mask width only counts target rows.

1. Skip a covered row. A vacant source cannot witness change. With no target rows, choose the first name of a nonempty source. An empty request is never a witness.
2. Visit names in ascending ASCII order. Ignore zero masks. Retain only the first name for each mask. Two equal masks in a shortest request would make one name redundant. Replacing the later name with the earlier one preserves feasibility and improves the tie break.
3. The table for mask s holds the shortest, then lexicographically first, tuple whose union equals s. Start with an empty tuple at zero. Extend a tuple only when the union gains a bit. Descending numeric order visits the new state before its predecessor, preventing same-pass reuse. Future choices are independent of how the same mask was reached. Appending the same later names preserves cardinality and equal-length lexical order.
4. Every useful step gains a bit, so the tuple has at most b entries with b target rows. Compare the best full-mask tuple across **all** source rows. A length-one solution is final for its row only. Replay the final request against both original catalogs and return every origin and each destination's full set of missing names.

For one source with m names, b nonempty or empty targets, and longest target length q, constructing masks uses O(m b + b q) bounded string comparisons with one monotone cursor per destination row. At most d = min(m, 2^b − 1) different nonzero masks survive. The table uses O(b 2^b) live entries including stored names and up to O(d b 2^b) work including copies and tie breaks, plus scans to test coverage and replay the answer. This is exponential in the number of target rows. Adding a row limit is part of the contract.

### A counterexample to greedy selection

For five targets let the missing-row sets of e1, e2, e3, e4 and e5 be 124, 123, 45, 3 and 5. Choosing e1 on the first tie leaves both 3 and 5 to cover. The triple e1/e4/e5 is irreducible under deletion, yet e2/e3 suffice. See [the executable test](../difference_test.mbt).

### Rechecking an untrusted claim

Run `verify(before, after, changes.lost)` and `verify(after, before, changes.gained)` separately. The verifier recomputes the optimum. It also checks a claim of no change. It trusts the validated snapshot representation. It does not call the primary solver, its mask construction, its binary search, or its tie comparator.

Fix a source row. Partition the destination rows into blocks, assigning each row to a requested name that it lacks. A block is possible when a common absent name belongs to the source. Conversely, selecting a name for each possible block gives a witness. If two blocks use the same name, they can be merged, so repetition never survives in a minimum partition. The empty destination needs one name under the nonempty-request rule.

A superset minimum transform finds the smallest possible representative of every block. For a set of destinations choose its lowest bit as a pivot, try every sub-block containing the pivot, and solve the complement. Inserting the same name into two equal-length sorted tuples preserves lexical order. The dynamic program considers O(3^b) block choices per row with additional bounded tuple work. It is a full recheck, not a constant-time certificate.

The [small-domain oracle](../verify_test.mbt) instead represents every nonempty request directly as a bit. It compares every ordered pair of the distinct-row families, including empty families and empty rows. Separate tests attempt to forge targets, omit missing names, and supply a longer irreducible request or an equally short but noncanonical request.

### Bound on the optimized table

A destination count b needs at most b positions because every extension marks a previously unmarked destination. For b = 8 the path table contains 2,048 integer cells. Unreachable states have length b + 1, so unused cells never participate in a comparison. The ranks follow one source row's sorted names exactly. If equal-length paths share the complete candidate prefix, the newly scanned last item cannot be earlier than the stored one. Paths from different source rows are compared as names, never as ranks from separate rows.

The forward cursor consumes a matching item immediately since the next source name is strictly greater. Only validated catalogs reach this loop. The verifier uses a separate membership map and a partition recurrence on the same validated snapshots.

If a full answer of length k already exists on this source row, a partial state of length at least k cannot help. It needs another item to finish. The loop still checks all transitions to the full state, including equal-length ties.
