# Minimum additions for complete inclusion

A loss is a useful diagnosis. Fixing only that request can still strand another one. `restore(before, after)` minimizes the total count of inserted **(existing destination row, name)** cells required to preserve *every* previously accepted request. There is no penalty for extra requests that become possible. Removing names, creating new rows, real-world cost and compatibility constraints are out of scope.

For example, the old rows {linux, ssl} and {bsd, ssl} can both move to {linux, bsd} after adding just ssl once. In contrast, changing {a, c} and {b, d} to {a, b} and {c, d} needs at least two cells. Fixing one missing pair leaves another loss.

## Optimality

1. Each nonempty source row is a request. In any valid augmented table choose one accepting destination for each such row. Conversely any assignment works after adding the missing union of the assigned rows to each destination. No other additions help this assignment. Thus searching assignments covers the optimum even if one source could be placed in many destinations.
2. Index nonempty sources in ASCII order. For each distinct source name store its source membership mask. Count names per mask, subtract names already present at the current destination, and sum counts over subsets. For an assigned subset S the count of absent names it actually requires is the total absent count minus the count whose ownership lies entirely in the complement of S. Common missing names cost one unit per destination.
3. Starting with zero cost for an empty assignment and infinity elsewhere, process destinations in ASCII order. To cover subset X put any subset S of X here and add its cost to the previous optimum for X minus S. Include the empty subset. Record the winning subset and unwind from the full set. Use the lexicographic cost (insertions, number of oversized destinations, inserted identifier bytes). These quantities add over distinct destinations, so one optimal prefix per state suffices. Equal costs prefer numerically smaller masks at the last destination first, then the second-to-last, and so forth. Bit zero names the first nonempty source. Reordering raw input therefore cannot change the output.
4. The cost computation per destination uses O(q + a × 2^a) work after building the name index, for q target items and a nonempty sources, counting expected constant-time map operations. The table considers 3^a subset pairs per destination. Parent storage takes b × 2^a cells for b destinations. Emitting sorted additions also scans the source names against each assigned target and orders the missing names.

## Using the result

Because any minimum insertion repair can be represented by an assignment, these tie breaks find a replayable normalized minimum whenever one exists. Any extra cells outside the assigned union could be deleted, contradicting minimum insertion count. Among minimum plans one with zero oversized rows wins over any with a violation. The smallest byte increase among those then wins. Input costs common to all assignments do not change this ranking.

An empty target list yields `NoDestination` if the source has any nonempty row. Otherwise the minimum is zero. An empty row with an ID can receive additions. The plan assigns every nonempty source exactly once, includes destinations with zero edits, and does not mutate inputs. Validate `fits_limits()` before replay. It tests the largest augmented target and the combined **normalized** identifier bytes, including both domains and all IDs.

This is an unconstrained minimum on a finite table. If it exceeds the input limits, treat it as advice only. A more expensive plan may still fit. The result does not decide that constrained problem. Call `fits_rows()` and `fits_bytes()` to distinguish the limits. For example, two disjoint 2,049-item sources and two empty destinations use 4,098 edits whether placed together or split. The split wins. If the sources share a name, placing them together takes 4,097 edits but exceeds the row limit. Splitting still costs 4,098 edits. The first objective takes precedence. No reported addition is evidence that a package exists or that a configuration can run.

See [the public checks](../repair_test.mbt), including a direct enumeration of absent cells on every three-name source family with two destinations.
