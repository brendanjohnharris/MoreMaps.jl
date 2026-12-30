module ProgressLoggingExt

import ProgressLogging as PLG
import ProgressLogging: @logmsg, Progress
import MoreMaps
import MoreMaps: LogLogger, init_log!, log_log!, close_log!
using UUIDs
import Base.Threads: Atomic

"""
    ProgressLogger(nlogs::Int = 10; id = UUIDs.uuid4(), kwargs...)

A progress logger that integrates with the ProgressLogging.jl ecosystem.
Combines `LogLogger` functionality with ProgressLogging.jl's structured progress reporting.
Useful for applications that need standardized progress reporting (e.g., Pluto.jl notebooks, IDEs).

## Arguments
- `nlogs::Int`: Approximate number of progress updates (default: 10); `0` reports every element
- `id`: Identifier for the first job (default: auto-generated UUID). Overlapping jobs get fresh IDs
- `kwargs...`: Additional keyword arguments passed to `ProgressLogging.Progress`

## Usage

```jldoctest
julia> using MoreMaps, ProgressLogging

julia> P = ProgressLogger(5);

julia> C = Chart(P);

julia> data = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10];

julia> result = map(x -> x^2, C, data); # Will emit ProgressLogging.jl messages

julia> result
10-element Vector{Int64}:
   1
   4
   9
  16
  25
  36
  49
  64
  81
 100

julia> C_threaded = Chart(Threaded(), ProgressLogger(3)); # Works with any backend but `Polyestered`
```

Best with:
- VSCode's progress indicator
- Jupyter notebooks
- Pluto.jl notebooks
- [TerminalLoggers.jl](https://github.com/JuliaLogging/TerminalLoggers.jl)

**Note**: Requires ProgressLogging.jl to be loaded. Progress messages are emitted as structured logs
that can be captured by compatible logging systems. Use `LogLogger` for simple console output
or `NoProgress` to disable progress reporting entirely.

See also: [`MoreMaps.LogLogger`](@ref), [`MoreMaps.NoProgress`](@ref), [`MoreMaps.Chart`](@ref)
"""
function MoreMaps.ProgressLogger(args...; id = UUIDs.uuid4(), kwargs...)
    return MoreMaps.ProgressLogger(
        MoreMaps.LogLogger(args...),
        PLG.Progress(id; kwargs...)
    )
end

function MoreMaps._job(P::MoreMaps.ProgressLogger)
    info = MoreMaps._job(P.info)
    info === P.info && return P
    return MoreMaps.ProgressLogger(info, Progress(uuid4(); name = P.Progress.name))
end
MoreMaps._publish!(P::MoreMaps.ProgressLogger, job) = MoreMaps._publish!(P.info, job.info)

function init_log!(P::MoreMaps.ProgressLogger, total, C = nothing)
    P.info.total = total
    P.info.current = Atomic{Int}(0)
    P.info.started_at = time()
    @lock P.info.lck @logmsg PLG.ProgressLevel Progress(P.Progress.id, 0.0; name = P.Progress.name)
    return MoreMaps._listen!(P.info, C, Bool, false, P)
end

function MoreMaps._update!(P::MoreMaps.ProgressLogger, event)
    Threads.atomic_add!(P.info.current, 1)
    every = MoreMaps._progress_every(P.info.total, P.info.nlogs)
    progress = min(P.info.current[] * every, P.info.total) / P.info.total
    return @lock P.info.lck @logmsg PLG.ProgressLevel Progress(P.Progress.id, progress; name = P.Progress.name)
end

function log_log!(P::MoreMaps.ProgressLogger, i)
    every = MoreMaps._progress_every(P.info.total, P.info.nlogs)
    return (i % every == 0 || i == P.info.total) && MoreMaps._emit!(P.info, true, P)
end

function close_log!(P::MoreMaps.ProgressLogger)
    close_log!(P.info)
    return @lock P.info.lck @logmsg PLG.ProgressLevel Progress(P.Progress.id; name = P.Progress.name, done = true)
end

end
