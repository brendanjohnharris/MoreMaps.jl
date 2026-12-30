@testitem "Sequential" setup = [Setup] begin
    x = randn(10)
    f = Base.Fix1(^, 2)
    C = Chart(MoreMaps.Sequential())
    y = @inferred map(f, C, x)
    @test y == map(f, x)

    C = Chart(MoreMaps.Sequential(), Float64)
    y = @inferred map(f, C, x)
    @test y == map(f, x)

    C = Chart(MoreMaps.Sequential(), Union{}) # * Generic map
    @test @inferred(map(f, C, x)) == map(f, x)

    # * Test passing jus ta backend, no Chart
    @test map(f, MoreMaps.Sequential(), x) == map(f, x)

    # * Output eltype comes from the inputs' eltype, not their first element
    @test map(f, Chart(), Float64[]) == Float64[]
    @test map(identity, Chart(), Any[1, 2.5])[2] === 2.5
end

@testitem "Threaded" setup = [Setup] begin
    x = randn(10)
    C = Chart(MoreMaps.Threaded())
    f = Base.Fix1(^, 2)
    @inferred map(f, C, x) # Regular map.
    @test map(f, C, x) == map(f, x)

    C = Chart(MoreMaps.Threaded(), Float64)
    y = @inferred map(f, C, x)
    @test y == map(f, x)

    C = Chart(MoreMaps.Threaded(), Union{}) # * Generic map
    @test @inferred(map(f, C, x)) == map(f, x)

    @test map(x -> 2x, Chart(MoreMaps.Threaded()), Any[1, 2.5])[2] === 5.0 # was narrowed to Int
end

@testitem "Distributed" setup = [Setup] begin
    using Distributed

    try
        addprocs(2)
        @everywhere using MoreMaps

        x = randn(10)
        C = Chart(MoreMaps.Pmap())
        f = Base.Fix1(^, 2)
        @inferred map(f, C, x) # Regular map.
        @test map(f, C, x) == map(f, x)

        C = Chart(MoreMaps.Pmap(), Float64)
        y = @inferred map(f, C, x)
        @test y == map(f, x)

        C = Chart(MoreMaps.Pmap(), Union{}) # * Generic map
        @test @inferred(map(f, C, x)) == map(f, x)
    catch e
        rethrow(e)
    finally
        nprocs() > 1 && rmprocs(Distributed.workers())
    end
end

@testitem "Daggermap" setup = [Setup] begin
    using Distributed
    using MoreMaps
    using Dagger

    try
        addprocs(4)
        @everywhere using MoreMaps
        @everywhere using Dagger

        x = randn(10)
        C = Chart(MoreMaps.Daggermap())
        f = Base.Fix1(^, 2)
        @inferred map(f, C, x) # Regular map.
        @test map(f, C, x) == map(f, x)

        C = Chart(MoreMaps.Daggermap(), Float64)
        y = @inferred map(f, C, x)
        @test y == map(f, x)

        C = Chart(MoreMaps.Daggermap(), Union{}) # * Generic map
        @test @inferred(map(f, C, x)) == map(f, x)

        # * Batch size edge cases
        x10 = randn(10)
        for bs in (0, 1, 3, 100) # auto, minimal, non-divisible, > N
            C = Chart(MoreMaps.Daggermap(; batchsize = bs))
            @test map(f, C, x10) == map(f, x10)
        end

        # * Options take effect: pin all tasks to a single worker. Use a named function;
        #   testitem-local closures cannot deserialize on workers.
        w = first(Distributed.workers())
        C = Chart(MoreMaps.Daggermap(; scope = Dagger.scope(worker = w), batchsize = 2))
        ids = getfield.(map(MoreMaps.cpu_intensive_task, C, fill(10, 6)), :worker_id)
        @test all(==(w), ids)

        x = 1:1000:1000000
        C = Chart(MoreMaps.Daggermap(), LogLogger(10))
        @inferred map(MoreMaps.cpu_intensive_task, C, x)
        y_dagger = map(MoreMaps.cpu_intensive_task, C, x)
        y_seq = map(MoreMaps.cpu_intensive_task, x)

        # Worker assignment is backend-dependent; only numeric results must match.
        @test getfield.(y_dagger, :result) == getfield.(y_seq, :result)
        @test all(r -> r.worker_id > 0, y_dagger)

        c = Chart(Sequential())
        tc = @timed map(MoreMaps.cpu_intensive_task, c, x)
        C = Chart(MoreMaps.Daggermap())
        tC = @timed map(MoreMaps.cpu_intensive_task, C, x)
        if Threads.nthreads() > 3
            @test tC.time < tc.time / 2
        end
    catch e
        rethrow(e)
    finally
        nprocs() > 1 && rmprocs(Distributed.workers())
    end
end

@testitem "Asyncmap" setup = [Setup] begin
    x = randn(10)
    f = Base.Fix1(^, 2)
    C = Chart(MoreMaps.Asyncmap())
    y = @inferred map(f, C, x)
    @test y == map(f, x)

    C = Chart(MoreMaps.Asyncmap(; ntasks = 2), Float64)
    y = @inferred map(f, C, x)
    @test y == map(f, x)

    C = Chart(MoreMaps.Asyncmap(), Union{}) # * Generic map
    @test @inferred(map(f, C, x)) == map(f, x)

    # * Concurrency: 20 sleeps of 50 ms should overlap, not serialize (~1 s serialized)
    map(_ -> sleep(0.05), Chart(MoreMaps.Asyncmap()), 1:20) # warmup: exclude compilation
    t = @elapsed map(_ -> sleep(0.05), Chart(MoreMaps.Asyncmap()), 1:20)
    @test t < 20 * 0.05 / 2

    # * Loggers work (single process, channel put! yields fine)
    logger = TestLogger()
    y = with_logger(logger) do
        map(f, Chart(MoreMaps.Asyncmap(), MoreMaps.LogLogger(0)), x)
    end
    @test y == map(f, x)
    @test length(logger.logs) == length(x) + 1
end

@testitem "OhMyThreaded" setup = [Setup] begin
    using OhMyThreads
    x = randn(10)
    f = Base.Fix1(^, 2)
    C = Chart(MoreMaps.OhMyThreaded())
    y = @inferred map(f, C, x)
    @test y == map(f, x)

    C = Chart(MoreMaps.OhMyThreaded(; ntasks = 2), Float64) # tforeach options
    y = @inferred map(f, C, x)
    @test y == map(f, x)

    C = Chart(MoreMaps.OhMyThreaded(), Union{}) # * Generic map
    @test @inferred(map(f, C, x)) == map(f, x)

    logger = TestLogger()
    y = with_logger(logger) do
        map(f, Chart(MoreMaps.OhMyThreaded(), MoreMaps.LogLogger(0)), x)
    end
    @test y == map(f, x)
    @test length(logger.logs) == length(x) + 1
end

@testitem "Polyestered" setup = [Setup] begin
    using Polyester
    x = randn(10)
    f = Base.Fix1(^, 2)
    C = Chart(MoreMaps.Polyestered())
    y = @inferred map(f, C, x)
    @test y == map(f, x)

    C = Chart(MoreMaps.Polyestered(), Float64)
    y = @inferred map(f, C, x)
    @test y == map(f, x)

    # * Channel-backed loggers are rejected (Polyester tasks must not yield)
    @test_throws ArgumentError map(f, Chart(MoreMaps.Polyestered(), MoreMaps.LogLogger()), x)

    # * Monitor is allowed (per-element no-op)
    M = Monitor()
    y = map(f, Chart(MoreMaps.Polyestered(), M), x)
    @test y == map(f, x)
    @test M.n == length(x)
end

@testitem "Tuples" setup = [Setup] begin
    x = (1, 2, 3)
    y = (4, 5, 6)

    _z = map(+, x, y)
    z = @inferred map(+, Chart(), x, y)
    @test z == _z
end
@testitem "NamedTuples" setup = [Setup] begin
    x = (; a = 1, b = 2, c = 3)
    y = (; a = 4, b = 5, c = 6)

    _z = map(+, x, y)
    z = @inferred map(+, Chart(), x, y)
    @test z == _z
end

@testitem "As Base.map for every backend, logger and leaf" setup = [Setup] begin
    using OffsetArrays, OhMyThreads, Polyester
    struct AnyWrapper <: AbstractVector{Any} # Only the instance knows its element type
        data::Vector
    end
    Base.size(x::AnyWrapper) = size(x.data)
    Base.getindex(x::AnyWrapper, i::Int) = x.data[i]
    Base.eltype(x::AnyWrapper) = eltype(x.data)

    flat = [
        (+, [1, 2], [3, 4], Int), (+, [1, 2], Any[3, 4], Int), (+, [1, 2], Any[3, 4.5], Any),
        (+, [1, 2], Union{Missing, Int}[3, missing], Union{Missing, Int}), (+, [1, 2], AnyWrapper([3, 4]), Int),
        (+, [1 2; 3 4], [5 6; 7 8], Int), (+, Int[], Int[], Int),
        (+, OffsetArray([1, 2], 0:1), OffsetArray([3, 4], 0:1), Int),
    ]
    loggers = (NoProgress(), LogLogger(0), CallbackLogger(identity), QualityLogger(; io = devnull))
    loggers = (loggers..., CompositeLogger(loggers[2:end])) # Shared by all maps below
    with_logger(NullLogger()) do
        for B in (Sequential(), Threaded(), Asyncmap(), Pmap(), OhMyThreaded(), Polyestered()), P in loggers
            B isa Polyestered && !(P isa NoProgress) && continue # Not supported
            for (f, x, y, T) in flat, L in (Int, Union{}, MoreMaps.All)
                z = map(f, Chart(L, B, P), x, y)
                @test isequal(z, map(f, x, y))
                @test axes(z) == axes(x)
                L === Int && @test eltype(z) == T
            end
            @test map(+, Chart(Int, B, P), (1, 2), (3, 4)) === (4, 6)
            @test isequal(map(-, Chart(Int, B, P), [[1, 2], Int[]]), [[-1, -2], Int[]])
            @test map(+, Chart(Int, B, P, Iterators.product), [1, 2], Any[3, 4]) == [4 5; 5 6]
        end
    end
end

@testitem "As fast as Base for elements of 100 µs" setup = [Setup] begin
    function spin(i)
        t = time_ns() + 100_000
        while time_ns() < t
        end
        return i
    end
    function threaded(f, x)
        out = similar(x)
        Threads.@threads for i in eachindex(x)
            out[i] = f(x[i])
        end
        return out
    end
    limit = Sys.isapple() ? 3 : 1.5 # Switching tasks is slow on macOS, also in `@threads :greedy`
    function ratio(base, ours) # Best times so far; tries again if the machine was busy
        base(), ours()
        b = o = Inf
        for _ in 1:20
            b, o = min(b, @elapsed base()), min(o, @elapsed ours())
            o < limit * b && break
        end
        return o / b
    end
    x = collect(1:100)
    quiet = QualityLogger(; io = devnull)
    with_logger(NullLogger()) do
        @testset "$(nameof(typeof(P)))" for P in (NoProgress(), LogLogger(0), CallbackLogger(identity), quiet)
            @test ratio(() -> map(spin, x), () -> map(spin, Chart(P), x)) < limit
            @test ratio(() -> threaded(spin, x), () -> map(spin, Chart(Threaded(), P), x)) < limit
            @test ratio(() -> asyncmap(spin, x), () -> map(spin, Chart(Asyncmap(), P), x)) < limit
            @test ratio(() -> pmap(spin, x), () -> map(spin, Chart(Pmap(), P), x)) < limit
        end
        late = CallbackLogger(_ -> foreach(spin, 1:4)) # The check itself must notice a slow map
        @test ratio(() -> map(spin, x), () -> map(spin, Chart(late), x)) > limit
    end
end

@testitem "Threads take one element at a time" setup = [Setup] begin
    using Distributed: remotecall_eval
    for n in (0, 1, 2, 7, 1001)
        counts = [Threads.Atomic{Int}(0) for _ in 1:n]
        @test map(i -> (Threads.atomic_add!(counts[i], 1); -i), Chart(Threaded()), 1:n) == -(1:n)
        @test all(c -> c[] == 1, counts)
    end
    @test_throws "element 60" map(i -> i == 60 ? error("element 60") : i, Chart(Threaded()), 1:100)

    w = only(addprocs(1; exeflags = "--threads=4")) # The tests can run with a single thread
    try
        @everywhere using MoreMaps
        @test remotecall_fetch(Threads.nthreads, w) == 4
        # Slow elements after many cheap ones; `Main` since the worker lacks the test module
        tasks = remotecall_eval(
            Main, w, quote
                map(i -> (i > 1000 && sleep(0.2); objectid(current_task())), Chart(Threaded()), 1:1004)
            end
        )
        @test allunique(tasks[1001:1004])
        finished = remotecall_eval( # An element can wait for the next one
            Main, w, quote
                map(1:20) do _
                    c = Channel{Int}(1)
                    f(i) = i == 1000 ? take!(c) : i == 1001 ? (put!(c, i); i) : i
                    t = Threads.@spawn map(f, Chart(Threaded()), 1:2000)
                    done = timedwait(() -> istaskdone(t), 5) == :ok
                    done || close(c)
                    done && fetch(t)[1000] == 1001
                end
            end
        )
        @test all(finished)
    finally
        rmprocs(w)
    end
end

@testitem "Threaded maps of cheap elements" setup = [Setup] begin
    function spin(i)
        t = time_ns() + 1000
        while time_ns() < t
        end
        return i
    end
    x = 1:20_000
    best(f) = (f(); minimum(@elapsed(f()) for _ in 1:10))
    @test best(() -> map(spin, Chart(Threaded()), x)) < 1.3 * best(() -> map(spin, Chart(), x))
end
