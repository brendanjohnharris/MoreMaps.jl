using Logging

export LogLogger
"""
    LogLogger(; nlogs::Int = 10, level::LogLevel=Info)
    LogLogger(nlogs::Int = 10, level::LogLevel=Info)

A progress logger that displays progress information using `@info` messages.
The first message, `Progress: 0 / 100 (??s / ??s)`, has no times. Each later one gives the elements
done, the elapsed time, and the estimated total time, e.g. `Progress: 20 / 100 (2s / 10s)`. If
elements finish out of order, the number of elements done is approximate, unless `nlogs = 0`.

In threaded maps, messages can be late if the map starts on a thread that it also uses: if Julia
has no interactive thread (`julia -t 4,0`, or `-t 4` before Julia 1.12), or in `Threads.@spawn`.

## Arguments
- `nlogs::Int`: Approximate number of messages after the first (default: 10); `0` logs every element

## Usage

```julia-repl
julia> using MoreMaps

julia> C = Chart(LogLogger(3))

julia> data = [1, 2, 3, 4, 5, 6];

julia> result = map(x -> (sleep(0.5); x^2), C, data); # Will show progress messages during execution

julia> result

julia> using Logging # Choose a log level

julia> C = Chart(LogLogger(4, Warn));

julia> map(x -> (sleep(0.5); x + 1), C, [1, 2, 3, 4]);
```
"""
Base.@kwdef mutable struct LogLogger <: ChannelProgress
    nlogs::Int = 10
    level::LogLevel = Info
    current::Atomic{Int} = Atomic{Int}(0)
    total::Int = 0
    started_at::Float64 = 0.0
    lck::AbstractLock = ReentrantLock()
    channel::Union{Nothing, RemoteChannel{Channel{Bool}}} = nothing
    consumer::Union{Nothing, Task} = nothing
    function LogLogger(
            nlogs::Int,
            level::LogLevel = Info,
            current = Atomic{Int}(0),
            total = 0,
            started_at = 0.0,
            lck = ReentrantLock(),
            channel = nothing,
            consumer = nothing
        )
        new(nlogs, level, current, total, started_at, lck, channel, consumer)
    end
end

function _format_elapsed_total(elapsed::Real, estimated_total::Real)
    return "$(_format_human_time(elapsed)) / $(_format_human_time(estimated_total))"
end

function init_log!(P::LogLogger, total)
    P.total = total
    P.current = Atomic{Int}(0)
    P.started_at = time()
    _open_channel!(P, Bool, max(P.nlogs, 1) + 1)
    P.lck = ReentrantLock()

    @logmsg P.level "Progress: 0 / $(P.total) (??s / ??s)"

    every = _progress_every(P.total, P.nlogs)
    ch = P.channel::RemoteChannel{Channel{Bool}}
    return P.consumer = @async while take!(ch)
        Threads.lock(P.lck) do
            Threads.atomic_add!(P.current, 1)
            done = min(P.current[] * every, P.total)
            elapsed = max(time() - P.started_at, eps())
            estimated_total = if done > 0
                elapsed * P.total / done
            else
                Inf
            end
            @logmsg P.level "Progress: $(done) / $(P.total) ($(_format_elapsed_total(elapsed, estimated_total)))"
        end
    end
end
function log_log!(P::LogLogger, i)
    every = _progress_every(P.total, P.nlogs)
    return (i % every == 0 || i == P.total) && put!(P.channel::RemoteChannel{Channel{Bool}}, true) # Last log reaches total
end
close_log!(P::LogLogger) = _close_consumer!(P, false)
