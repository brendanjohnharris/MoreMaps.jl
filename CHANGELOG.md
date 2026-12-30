# Changelog

## [Unreleased]

### Changed
- `Threaded` hands out up to 8 cheap elements at a time, and expensive ones singly. The overhead per element falls from about 2 to 5 µs to 0.1 µs. On Julia 1.10, elements of uneven cost are now balanced between threads. Elements of a map must not wait for each other.
- With a leaf type and an abstract later input, a map can narrow the result after computing every element. For example, `map(+, Chart(Int), [1, 2], Any[10, 20])` returns a `Vector{Int}`.
- Products and zips of ordinary ranges and arrays with concrete element types can fill the argument arrays in one pass without a second array of tuples.

### Fixed
- Concurrent and nested maps can share a built-in logger. Before, they could hang or lose reports. This includes maps started by a callback.
- `Sequential` computes and reports in the calling task, in order. IO and callbacks that wait can still let other tasks run. A callback that waits for a later element of its own map now deadlocks.
- A callback error reaches the caller even when more than 256 elements remain. Before, the map could hang.
- Preallocation uses element types without sampling the leaves. Before, a later input could be read twice or throw an `UndefRefError`. Arrays that define `eltype` on instances keep that type.
- `transpose` and `adjoint` expansions work on numeric vectors and matrices with `Any` or nullable elements.
- A nested map with no leaves accepts `()` and `Union{}[]` as later inputs.
- Empty expansions accept a matching leaf type even if the expansion widened the first column.
- Vectors with offset axes work as inputs, also from products and zips. Before, they threw a `BoundsError`.
- Expansion rows can be dictionaries with integer keys or have `getindex` without `iterate`.
- With `Union{}`, a map over `Any[1, [2, 3]]` visits all three elements and keeps the nesting, with or without an expansion.

## [0.4.2] - 2026-12-27

### Changed
- With an expansion, maps over tuples or named tuples return an array, as for other inputs. This includes the maps that returned a complete tuple before, e.g. over one tuple. Without an expansion, they still return a tuple or named tuple.
- Julia can infer the result type of maps with `Iterators.product` or `zip` if the inputs have a concrete element type, except for nested arrays that are expanded at several levels. The same holds for maps with the leaf type `Union{}` (for nested arrays, on Julia 1.12 or newer).
- If the leaves of a later input have another type than `leaf`, they count with their own type: `map(+, Chart(Int), [[1, 2]], [[1.0, 2.0]])` returns a `Vector{Vector{Float64}}`. Before, results were converted as if all leaves had the type `leaf`, or the map threw an `InexactError`.
- With an expansion, empty results have another element type. It is more precise with `Iterators.product` or `zip`: over a `Float64[]` and a vector of `Int`s, `Tuple{Float64, Int64}` instead of `Tuple{Real, Real}`. With other expansions, it can be `Any` if an input can hold `missing`.
- With an expansion, a leaf type that is not in the first input throws an error for empty arrays too, as it does without an expansion.

### Fixed
- An expansion can return more or fewer elements than the number of inputs for each call of the function. Before, with `square(x) = Iterators.product(x, x)`, `map(+, Chart(square), [1, 2])` returned `[1 1; 2 2]` instead of `[2 3; 3 4]`.
- An expansion is read only once, so stateful iterators give the right pairs. Before, with `lazy(a, b) = zip(a, Iterators.Stateful(b))`, `map(tuple, Chart(lazy), [1, 2], [10, 20, 30, 40])` returned `[(1, 30), (2, 40)]` instead of `[(1, 10), (2, 20)]`.
- An expansion can return any iterator, including tuples, named tuples and sets. Before, `map(+, Chart(x -> ((x[1], x[2]), (x[2], x[3]))), [1, 2, 3])` threw a `MethodError` instead of returning `[3, 5]`.
- Expansions work with nested arrays. Before, `Union{}` lost or mixed up values, and other leaf types threw an error or overflowed the stack if the inputs had different types.
- Maps over empty tuples return an empty result instead of an error.
- Leaf types that match arrays and also the elements of these arrays, e.g. `Any` for nested arrays, work for every function. Before, maps threw an error unless each result was an array. Results that are arrays are no longer converted: `map(x -> x .+ 1, Chart(Any), [[1, 2]])` returns a `Vector{Any}` that holds a `Vector{Int64}` (was a `Vector{Vector{Any}}`).
- With an expansion, maps return every result if the first input is a tuple, or if all inputs are named tuples. Since 0.3.0, they returned at most as many as the first input has elements, without an error: `map(+, Chart(Iterators.product), (1, 2), (10, 20, 30))` gave 2 of the 6 sums. With fewer results than that, they threw an error.

## [0.4.1] - 2026-12-26

### Added
- Docstrings for `Chart` and `NoExpansion`.
- `MoreMaps._report!(P, event)` for custom loggers that subtype `MoreMaps.ChannelProgress`: sends an event, and lets the consumer run if it is tied to the same thread.

### Changed
- Maps yield after each report (about 1 µs), even if the function only computes. Maps that run at the same time, e.g. in an outer `Asyncmap`, therefore need their own logger (or they can hang) and work buffers (or results can be wrong).

### Fixed
- With `Sequential`, loggers report while the function computes. Before, `LogLogger` printed its messages at the end, with wrong numbers.
- By default, `QualityLogger` scores `NaN`s of any number type as 0, including complex numbers and quantities with units (was only floats).
- Docstrings and README: `OhMyThreaded` is not load-balanced by default. For uneven elements above ~1 µs, use `OhMyThreaded(; scheduler = :greedy)`.
- Docstrings: `nlogs` is approximate, `ProgressLogger` does not work with `Polyestered`, the callback of `CallbackLogger` must not throw, and the default `batchsize` of `Daggermap` does not count threads.

### Maintenance
- Dependabot replaces CompatHelper.
- Bumped `codecov/codecov-action` from 6 to 7 (#9) and `actions/checkout` from 4 to 7 (#10).

## [0.4.0] - 2026-10-25

### Breaking
- `Daggermap` now stores options as a `NamedTuple` (was `Base.Pairs`) and gains a `batchsize` field; the positional constructor signature changed. Keyword construction (`Daggermap(; scope = Dagger.scope(worker = 1))`) is unchanged.

### Added
- `Asyncmap` backend (`Base.asyncmap`): single-process concurrency for IO-bound work.
- `OhMyThreaded` backend (extension, weakdep OhMyThreads): `tforeach` with chunked, load-balanced scheduling; keyword options forwarded to `tforeach`.
- `Polyestered` backend (extension, weakdep Polyester): `@batch` threading with very low per-iteration overhead; supports only `NoProgress`/`Monitor` (Polyester tasks must not yield, and channel-backed loggers yield on `put!`).
- `Monitor`: a progress-slot component that cheaply records each job's wall time, driver-side allocation bytes/count, GC time, element count, and backend; zero per-element cost. Compose with loggers via `CompositeLogger`.
- README table of backends and when each is useful, based on the unified benchmark.
- `CallbackLogger`: calls a user function per completed element with `(; i, done, total, y, elapsed)`, always on the driver process.
- `CompositeLogger`: forwards progress events to multiple child loggers.
- `Daggermap` batching: elements are grouped into `batchsize` chunks (default auto: four batches per process), one Dagger task per chunk, amortizing scheduler overhead.
- `Daggermap` options are passed via `Dagger.Options` (the documented function-form API) instead of splatting into `Dagger.@spawn`, and are now covered by tests.

### Changed
- Channel-holding loggers now share a `ChannelProgress` abstract type with common channel setup, consumer shutdown, and `Serialization.serialize` (removes four copies of the same plumbing).
- `QualityLogger` and `TermLogger` progress channels are bounded (were sized to the full input length).
- `Dagger` compat `0.19 - 0.22`; examples use `scope` instead of the deprecated `single`.
- `benchmark/backend_benchmark.jl` reworked into a unified sweep (per-element overhead, CPU-bound and IO-bound grids across all seven backends).

### Fixed
- Output element type comes from the inputs' `eltype`, not the first element (`Any[1, 2.5]` threw `InexactError` or was narrowed to `Int`).
- `map` over an empty array no longer throws `BoundsError`.
- `LogLogger` and `ProgressLogger` report completion when the length is not a multiple of `nlogs`.
- Extension docstrings are doctested; the `Daggermap`, `ProgressLogger` and `TermLogger` examples are fixed.
- `Threaded` docstring: results keep input order. `QualityLogger` docstring: default width formula.
- `ProgressLogger` with `nlogs = 0` no longer throws `DivideError`.
- `ProgressLogger` now stores its consumer task, so `close_log!` waits for pending progress events (fixes a shutdown race).

### Maintenance
- Tests remove their workers (`rmprocs()` with no arguments removed none).
- README recordings link to the `v0.3.0` release that hosts them, not the latest tag.
- Removed dead `src/Threaded.jl` (the real backend lives in `src/backends/Threaded.jl`).
- Moved `test/backend_benchmark.jl` to `benchmark/` with its own `Project.toml` (it needs CairoMakie, which the test suite does not declare).

## [0.3.0] - 2026-05-10

### Added
- `QualityLogger` backend: a four-color, terminal-rendered progress logger that reports per-iteration completion state in addition to overall progress.
- `Tuple` and `NamedTuple` support in `map` calls, with improved type stability for tuple inputs.
- Ability to pass a `Progress` or `Backend` directly to `map` (e.g. `map(f, Threaded(), x)`) without wrapping it in a `Chart`.
- `LogLogger` now accepts `nlogs = 0` to log every iteration.
- README visualizations (animated GIFs) demonstrating each progress backend.
- Monthly scheduled run added to the CI workflow.
- Breaking: logging internals were generalized so progress backends share a common execution path.

### Changed
- Generalized the logging machinery so progress backends share a common path through the extensions.
- `QualityLogger` reworked for vector inputs and made more robust on irregular iteration counts.
- Loggers in general made more robust around channel sizing and edge cases.

### Fixed
- `DimensionalData` mapping: corrected behaviour when mapping over `Dim{}` arguments (a small test was added clarifying that `Iterators.product` is required for this case).
- Channel-length bug in the progress channel used by `LogLogger`.
- Compat fixes for `DimensionalData` and related extensions.
- Multiple test-suite fixes for backend and logger edge cases.

### CI / Maintenance
- Bumped `actions/checkout` from 4 to 6 (#5).
- Tightened CI workflow configuration.
- Bumped project compat bounds.

## [0.2.1] - 2025-09-11

### Added
- Tests covering the `Distributed` and `Dagger` backends.

### Changed
- Switched to the newer `ProgressLogging` API.

### Fixed
- Docstring fix so `Documenter` builds cleanly.

## [0.2.0] - 2025-09-04

### Added
- Optional `level` argument for `LogLogger`, allowing callers to choose the log level used for progress messages.
- Docstrings across the public API, the backends (`Sequential`, `Threaded`, `Pmap`), and the `Dagger`, `ProgressLogging`, and `Term` extensions.

### Changed
- Renamed `InfoProgress` to `LogLogger` to better reflect that it is a generic logging backend rather than an info-only progress reporter.
- Removed the catch-all `All` export from `MoreMaps`.
- Tweaks and polish to the `Dagger` extension.

### Fixed
- Method-resolution fix in `LogLogger`.
- Doctest fixes across the extensions and backends.

## [0.1.0] - 2025-08-30

First tagged release.

### Added
- Package renamed from `Cartographer` to `MoreMaps`; this is the first release under the new name.
- Core mapping API with pluggable execution backends:
  - `Sequential`
  - `Threaded` (with a scheduler fix for Julia 1.10)
  - `Pmap` (Distributed)
  - `Daggermap` (via the `Dagger` weak-dep extension)
- `InfoProgress` progress backend, plus `ProgressLogging` and `Term` extensions for richer progress display.
- `DimensionalData` extension for mapping over dimensional arrays.
- `Expansion` utilities and `Leaves` handling.
- Initial test suite, including backend benchmarks and ambiguity checks.
- README with usage examples.

### Notes
- Generated from `PkgTemplates`.

[Unreleased]: https://github.com/brendanjohnharris/MoreMaps.jl/compare/v0.4.2...HEAD
[0.4.2]: https://github.com/brendanjohnharris/MoreMaps.jl/compare/v0.4.1...v0.4.2
[0.4.1]: https://github.com/brendanjohnharris/MoreMaps.jl/compare/v0.4.0...v0.4.1
[0.4.0]: https://github.com/brendanjohnharris/MoreMaps.jl/compare/v0.3.0...v0.4.0
[0.3.0]: https://github.com/brendanjohnharris/MoreMaps.jl/compare/v0.2.1...v0.3.0
[0.2.1]: https://github.com/brendanjohnharris/MoreMaps.jl/compare/v0.2.0...v0.2.1
[0.2.0]: https://github.com/brendanjohnharris/MoreMaps.jl/compare/v0.1.0...v0.2.0
[0.1.0]: https://github.com/brendanjohnharris/MoreMaps.jl/releases/tag/v0.1.0
