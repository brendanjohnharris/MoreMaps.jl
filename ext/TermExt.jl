module TermExt
using Term
import MoreMaps
import MoreMaps: init_log!, log_log!, close_log!

const DEFAULT_TERM_PROGRESS = (; columns = :detailed, width = 92, transient = true)

"""
    TermLogger(nlogs::Int = 0; kwargs...)

A progress logger that creates rich terminal progress bars using Term.jl.

## Arguments
- `nlogs::Int`: Number of update intervals for progress rendering (default: 0, which updates every iteration)
- `kwargs...`: Additional keyword arguments passed to `Term.ProgressBar`

## Usage

```jldoctest; output = false
using MoreMaps, Term

P = TermLogger(5)
C = Chart(P)
data = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10]
result = redirect_stdout(devnull) do # the bar is drawn on the terminal; keep it out of the test
    map(x -> (sleep(0.1); x^2), C, data)
end
result == data .^ 2

# output

true
```

**Note**: Requires Term.jl to be loaded. Creates visual progress bars in the terminal with customizable
appearance. Set `nlogs = 0` for maximum update frequency, or higher values to reduce rendering overhead.
The progress bar will be transient by default (disappears when complete).
A shared `TermLogger` keeps one bar per map, including overlapping maps.

See also: [`MoreMaps.LogLogger`](@ref), [`MoreMaps.ProgressLogger`](@ref), [`MoreMaps.NoProgress`](@ref), [`MoreMaps.Chart`](@ref)
"""
function MoreMaps.TermLogger(N = 0, args...; kwargs...)
    return MoreMaps.TermLogger(
        N, Term.ProgressBar(; DEFAULT_TERM_PROGRESS..., kwargs...),
        nothing, Ref(0), ReentrantLock(), nothing, nothing
    )
end

function MoreMaps._fork(P::MoreMaps.TermLogger)
    return MoreMaps.TermLogger(P.nlogs, P.Progress, nothing, P.active, P.lck, nothing, nothing)
end

function MoreMaps._save!(P::MoreMaps.TermLogger, job)
    return P.job, P.channel, P.consumer = job.job, job.channel, job.consumer
end

function init_log!(P::MoreMaps.TermLogger, N, C = nothing)
    @lock P.lck begin
        P.job = Term.Progress.addjob!(P.Progress; N)
        P.active[] == 0 && Term.Progress.start!(P.Progress)
        P.active[] += 1
    end
    return MoreMaps._listen!(P, C, Bool, false)
end

function MoreMaps._update!(P::MoreMaps.TermLogger, event)
    return @lock P.lck begin
        Term.Progress.update!(P.job)
        every = MoreMaps._progress_every(P.job.N, P.nlogs)
        P.job.i % every == 0 && Term.Progress.render(P.Progress)
    end
end

log_log!(P::MoreMaps.TermLogger, i) = MoreMaps._emit!(P, true)

function close_log!(P::MoreMaps.TermLogger)
    return try
        MoreMaps._finish!(P, false)
    finally
        @lock P.lck begin
            P.active[] -= 1
            P.active[] == 0 && Term.Progress.stop!(P.Progress)
        end
    end
end

end # module
