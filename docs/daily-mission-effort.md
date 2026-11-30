# Daily mission effort, policy 3

## Acceptance target

**The complete daily crate (all three missions), median completion at most 10 runs; policy 3
aims at a median of about four runs (six to eight before the halving of 2026-11-30, see below).**
This is not a ten-run sampling-window requirement and not a guarantee for every player/day.
Missions advance in parallel. Total runs played in a day are a different metric: a player can
keep playing after earning the crate. In particular, the observed 26.5 daily runs on 2026-11-09
were NOT a measured 26.5-run median time to the crate. There are no play limits, caps or
cooldowns: playing on after the crate is wanted, it just earns no second crate that day.

## Policy 3 (2026-11-30): day totals

### Why

`mission-report.mjs` for 2026-11-16 to 2026-11-29 (20 players, 367 missions, policy 2):

- The crate was full after a median of **1–3 runs**, far below the budget of ten.
- Easy and medium were mostly done in the **first** run, hard after a median of **2** (77 %).
- Single-run missions advance in parallel: one good run ticks off several. Only the cumulative
  types cost noticeable effort: `dailyDistance` (easy only, three median runs) took a median of
  3 runs at 65 % completion, the series `runs` 3 runs.
- Flagged "zu leicht?": `noPickup` in every slot, `ceiling` easy and medium.

### What changed (for newly made mission days only)

- **Day totals in every slot** (`missionEffort.dayFactor`): the person's median recent run of
  a dimension (lower order statistic of up to ten samples) times **1 / 2 / 3.5** (easy / medium /
  hard; 2 / 4 / 7 before the halving below), rounded with `nice()` (e.g. a 1,000 m median run:
  1,000 / 2,000 / 3,500 m). Types, all `scope: 'day'` in the view:
  - `dailyDistance` „Lauf heute insgesamt 2.000 m“ and `dailyPoints` „Hol heute insgesamt
    3.000 Punkte“: checkable without statistics (`basic`, older apps too).
  - `dailyCollect` (rose/mask/star) „Sammle heute insgesamt 40 Rosen“, `dailyPass` (each
    obstacle, debuts included) „Spring heute insgesamt über 30 Requisitenkisten“, `dailyGround`
    „Bleib heute insgesamt 1.200 m am Boden“ and `dailyCeiling` „Flieg heute insgesamt 250 m
    unter der Decke“: only for apps that send run statistics; a run without (plausible)
    statistics adds nothing to them, its metres and points still count.
  - A dimension whose median run is 0 is not offered (as before), nor one with fewer than five
    measured samples. Cold start (fewer than five recent runs): `ofBest` 0.5 / 0.75 / 1.25 of the
    record per run, capped by conservative `start` values (day distance 150 / 250 / 400 m, day
    points 180 / 300 / 500, the specialties' starts halved as well); specialties only with a
    measured non-zero record or none yet. The minimums (`min`) are halved too, which puts them at
    the single-run type's minimum or a little above (day distance 30 m, roses 3, masks 2, stars 1,
    obstacles 2, floor 20 m, fly loft 10 m): the same people are offered a day total as before.
- **Series** (`missionEffort.seriesCount`): **2** qualifying median runs in every slot (2 / 3 / 4
  before the halving; halving would make easy a single run, which is no series). The minimum
  distance per run (the median run) is unchanged.
- **Weights by slot** (`weight` in `missionRules.types`): medium and hard draw about three
  quarters of their weight from day totals and the series; easy keeps mostly single-run missions
  (about a third day totals/series). Yesterday's types still get `repeatWeight`.
- **"Too easy" single runs**: `noPickup` asks p60 / p80 / p90 (was p40 / p60 / p80) and comes up
  half as often or less; `ceiling` asks p60 / p75 at easy / medium (was p40 / p60) with lower
  weight. Other single-run quantiles are unchanged.
- Rewards (450 / 900 / 1,500 crate points, the Missionskiste) are unchanged.
- A day total rerolled in counts today's runs so far (`todayTotals` of the record, `todayMeters`
  for the day distance, as before) and may complete at once.

### Halved on request (2026-11-30, before going live)

The person who plays found the first draft (2 / 4 / 7, series 2 / 3 / 4, simulated median seven
runs to the crate) too strenuous: „mach entspannter, also alles /2“. Halved, still policy 3 (the
draft never went live, so there is no version bump and no rebalance in between):

- Day-total factors 2 / 4 / 7 → **1 / 2 / 3.5**; cold-start `ofBest` 1 / 1.5 / 2.5 →
  **0.5 / 0.75 / 1.25**; cold-start `start` values and day-total minimums halved (rounded to
  figures `nice()` keeps, e.g. day points 175 → 180).
- Series 2 / 3 / 4 → **2 / 2 / 2** (not 1 / 2 / 2: a series of one run is none), minimum metres
  per run unchanged.
- Weights, single-run percentiles and rewards unchanged.

Example, day distance for a steady player (median run = typical run):

| Typical run | easy | medium | hard | before the halving |
|---|---|---|---|---|
| 150 m | 150 m | 300 m | 525 m | 300 / 600 / 1,050 m |
| 1,000 m | 1,000 m | 2,000 m | 3,500 m | 2,000 / 4,000 / 7,000 m |
| 2,500 m | 2,500 m | 5,000 m | 8,800 m | 5,000 / 10,000 / 17,500 m |

Easy now asks one median run in total for the day, so it is usually done in one or two runs.

### Simulation

Seeded synthetic person-days, players keep playing until the crate (failures stay in the
denominator, capped at 100 runs). Model: median run 60 / 150 / 400 / 1,000 / 2,500 m,
log-normal spread σ 0.3 / 0.6 / 0.9 (steady to erratic), 12 % instant exits, personal pickup,
floor and fly-loft styles, obstacles per metre as on the course; with and without statistics.
Ten recent runs form the basis, future runs come from the same distribution.

| Rules | Runs to crate p25 | p50 | p75 | crate by run 10 |
|---|---|---|---|---|
| policy 2 (before) | 2 | 4 | 7 | 88 % |
| policy 3, first draft (2 / 4 / 7, series 2 / 3 / 4) | 5 | 7 | 9 | 87 % |
| policy 3, halved (now) | 3 | 4 | 5 | 96 % |

9,000 person-days each. Every one of the 30 fixtures has a halved policy-3 median of 3–4 (first
draft 5–8). The model is slightly harsher than the live data under policy 2 (median 4 against
the reported 1–3; its day distance took 3 runs like the live one), so live medians are likely
about one run lower. Per mission (halved, model): easy single runs 1–2 runs, easy day totals
1–2, medium day totals 2, hard day totals 4, the series (2 runs at the median run) 4 in every
slot. `runner-mission-effort.test.mjs` asserts an overall median of 3–5, p75 at most 10, at
least 90 % by run 10 and every fixture's median 2–10 on this model (6,000 person-days; result
p25 3, p50 4, p75 5, 95 % by run 10) and at most 10 on the older uniform fixture with 20 %
instant exits (medians 4–5 now).
**Check live with `mission-report.mjs` after a week** (section "Nach Umfang" and the crate's
p25–p75 in "Missionskiste je Tag"); the simulation is no proof of live attainment.

### Compatibility

- All app versions with the missions (released from 0.11.3 on) show unknown types with the
  server's text, unit, progress bar and „Heute gesamt“ (from `scope`), and simply do not check
  them live during a run; the server still counts them and the run's reply announces them.
  Older apps do not theme `dailyCollect` with the backdrop's pickup names (server text).
- Apps without run statistics only get `basic` types (`dailyDistance`, `dailyPoints`, the series
  and the single-run basics), decided when the day's missions are made, as before.
- Missions already made keep their targets. Bumping the policy version to 3 runs the existing
  one-time balance for today's open policy-2 missions, which can only **lower** (e.g. an easy day
  distance of three median runs becomes one; a policy-2 series of two stays two). Nothing is raised.

## Policy 2 (2026-11-11), still in force where not changed above

## Generation

- Keep the latest 10 timestamped accepted **ordinary** runs of at least 20 m, at most 30 days old.
  No per-run identifiers, client timestamps or indefinite trace. Retry responses are deduplicated
  before recording; weekly/training runs still progress missions but do not enter the ordinary basis.
- At least five comparable measurements enable per-dimension empirical quantiles: easy p40,
  medium p60, hard p80 (lower order statistic, rounded down rather than beyond the quantile).
  Of ten recent runs about seven reach the easy target, five the medium and three the hard one.
  Until 2026-11-11 the quantiles were p50/p60/p70 (six, five and four of ten): hard was hardly
  harder than easy for more than three times the reward. The spread rests on that reasoning and
  on two players' samples, not on measured completion under policy 2 (the log of 2026-11-08 to
  2026-11-10 is from the record-fraction rules before). With independent runs the crate still has
  a median of about three runs; check with `mission-report.mjs` after a few days. Series and day
  distance keep the median run (`missionEffort.median`). Missions already made keep their targets.
  Real zero measurements count. Missing statistics do not masquerade as zero or a measured record.
  Unsupported/too-rare specialties are omitted instead of forced up to an unattainable minimum.
- `noPickup` uses only its own before-first-pickup measurements (older checked statistics: a
  wholly pickup-free run), never 60% of normal distance. Its minimum is 5 m, not 80 m.
- `runs` requires **two** median-threshold successes, not three record-fraction successes.
  `dailyDistance` budgeted three recent median runs (policy 3: day totals by slot, see above). Reaching/passing late obstacles must be
  supported by that dimension's samples, not a normal-distance record from a different run.
- Allocate hard, medium, then easy, returning the usual easy/medium/hard order. This reserves
  scarce eligible types so beginners/older clients still receive three distinct missions.
- Before sufficient timestamped samples exist, lifetime fractions may LOWER conservative start
  targets, never exceed them. Distance starts 100/150/200 m, points 120/200/300, day distance
  at most 300 m, series two runs of at most 60/80 m, no-pickup at most 10/15/20 m and only with
  its own measured record. The old timestamp-less retry buffer is not fabricated into recent history.
- Freeze the generation basis for the Berlin day, including rerolls. Retain best records separately;
  administrative leaderboard scores cannot inflate the adaptive basis. Sustained lower performance
  can lower future targets; intentional sandbagging cannot be fully distinguished from real decline.

The quantiles deliberately leave slack below the ten-run median budget. With stable representative
performance, each offered single-run target has a substantial success rate; three parallel slots
are not three sequential ten-run tasks. Ten samples still have sampling error, and deliberate
specialty choices/change of play style break a stationary-performance assumption.

## Compatibility and rollout

No schema migration or historical-day rewrite. On the next authenticated mission fetch, reroll or
accepted run after server rollout, **already-generated open missions of the current Berlin day**
are balanced once (policy-version marker), inside the existing serialized SQLite transaction:

- Lower target numbers and series minimum distances only; never harden an existing goal.
- Preserve mission identity/type/kind/slot, actual progress (including series counts), rewards,
  completed missions, reroll usage, best records and every other person's data. Do not reconstruct
  previously failed lower-threshold runs from retry buffers. A series may therefore still need
  a new qualifying run even if an earlier unrecorded run would have qualified under the new minimum.
- Use recent timestamped measurements if available; otherwise capped cold-start goals. Existing
  specialties no longer eligible for generation retain their kind and get their conservative start
  cap. Types without a meaningful same-kind option (e.g. legacy `debut`, an unreachable `reach`)
  stay unchanged, with an explicit `unsupported-or-ineligible` reason in `effortRebalance.changes`.
- Explicit server-written per-mission `targetOverride.source=admin` for the same day is respected.
  This is not client-settable and does not establish a global floor or affect future days.
- If preserved progress meets the lowered target, the shared normal completion rules award the
  original points and, when all three are done, one crate. Existing done/crate flags and the policy
  marker prevent double grants, including retries. No payouts for previous days.
- Freeze the new basis for subsequent rerolls. Record before/after targets, progress, policy version
  and observation timestamp in the current log row and `runner.mission.rebalance` audit, without
  incrementing runs or fabricating historical completion times. Rebalance-earned crates have
  `crateCompletionSource=effortRebalance`, not an invented `crateRuns`/time-to-crate measurement.

Timestamped samples accumulate prospectively. First-day generation uses capped cold-start goals
until five comparable samples exist. No manual production-wide migration is needed or authorized
by merging. Rollout is lazy; merging alone is not evidence that all accounts have been adjusted.

### Rollback

Roll back server code through the documented deployer to the previous release. Do not restore a
whole database over later gameplay. Existing lowered targets, completed flags and granted rewards
must remain; reverting code does not claw back legitimate rewards. Any per-record rollback needs
a fresh backup, explicit approval and a compare-and-set review of `effortRebalance` against current
progress/rewards. Before any separately authorized live override, take an integrity-checked online
SQLite backup, rehearse on a disposable copy, then use a guarded transaction and verify unrelated
entities/history remain byte-for-byte unchanged. Store backups privately, outside the repository.

**A push to `main` currently triggers the workflow's Google Play release job.** For a code/push-only
request with no deployment authorization, push the feature branch; do not trigger that release
or alter/disable its workflow to bypass the restriction. Deployment is a separate operation.

## Verification and limits

- Regression tests exercise record outliers, sustained decline, specialty zeros/missing statistics,
  no-pickup domain separation, day freezing, stale samples, retry/weekly exclusion, full three-slot
  allocation, reward compatibility and the whole-crate completion metric.
- Seeded **synthetic**, independent future-run simulation: five skill fixtures × two client modes ×
  1,000 person-days = 10,000 simulated person-days, including 20% instant exits in future attempts.
  Under policy 2 each fixture's whole-crate median was **3–4 runs**; 887–983 of 1,000 completed by run 10 (policy 3 halved: 4–5, see above).
  Failures remain in the denominator. Reproduce with:
  `cd server && node --test test/runner-mission-effort.test.mjs`.
- Pure, read-only generation against the investigated actual saved bests gives 100 m easy distance
  and 2 × 80 m medium series for the reported high-record/low-typical case (previously 575 m and
  3 × 625 m). The reported no-pickup outlier is capped at 20 m hard, rather than 210 m.
  These are **cold-start policy comparisons**, not changed live missions or a historical replay.
- The 87 saved targets and timestamp-less last-ten retry results cannot reconstruct full historical
  per-run specialty traces or prove a counterfactual production completion median <=10.
- On earning a new crate, log `data.crateRuns` as the absolute day-run count at that instant,
  including runs before a reroll. Do not replace it with later total `dayRuns` or the replacement's
  relative `runs_to_done`. The read-only `server/scripts/mission-report.mjs` reports completion p50,
  measurement count and crates by run 10 alongside played days. Old unknown completion times
  remain unknown. Interpret completion-only medians with the played/unfinished denominator,
  missing measurements and sample size; do not claim live target attainment from simulation.
