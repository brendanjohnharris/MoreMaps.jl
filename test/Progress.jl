@testitem "ProgressLogging" setup = [Setup] begin
    x = randn(10)

    N = 10
    name = "testname"
    C = Chart(MoreMaps.ProgressLogger(N; name))
    f = x -> (sleep(0.3); x^2)

    logger = TestLogger(; min_level = ProgressLogging.ProgressLevel)
    y = with_logger(logger) do
        @inferred map(f, C, x)
    end
    @test sum(map(x -> x.message.done, logger.logs)) == 1
    map(logger.logs) do l
        @test l.level == ProgressLogging.ProgressLevel
        @test l.message isa ProgressLogging.Progress
        @test l.message.name == name
        @test l.message.id == C.progress.Progress.id
    end
    # @test length(logger.logs) == N + 1
    @test y == map(f, x)

    N = 4 # Not divisible
    C = Chart(MoreMaps.ProgressLogger(N; name))
    logger = TestLogger(; min_level = ProgressLogging.ProgressLevel)
    y = with_logger(logger) do
        @inferred map(f, C, x)
    end
    @test sum(map(x -> x.message.done, logger.logs)) == 1
    map(logger.logs) do l
        @test l.level == ProgressLogging.ProgressLevel
        @test l.message isa ProgressLogging.Progress
        @test l.message.name == name
        @test l.message.id == C.progress.Progress.id
    end
    @test y == map(f, x)
    # @test length(logger.logs) ≥ N + 1
end
@testitem "LogLogger" setup = [Setup] begin
    x = randn(10)

    N = 10
    C = Chart(MoreMaps.LogLogger(N))
    f = x -> (sleep(0.1); x^2)

    logger = TestLogger()
    y = with_logger(logger) do
        map(f, C, x)
    end
    @test y == map(f, x)
    @test map(logger.logs) do l
        occursin("Progress: ", string(l))
    end |> all

    @test length(logger.logs) == N + 1

    N = 4 # Not divisible
    C = Chart(MoreMaps.LogLogger(N))
    logger = TestLogger()
    y = with_logger(logger) do
        map(f, C, x)
    end
    @test y == map(f, x)
    @test length(logger.logs) ≥ N + 1

    N = 3 # Last log still reaches the total
    logger = TestLogger()
    with_logger(logger) do
        map(f, Chart(MoreMaps.LogLogger(N)), x)
    end
    @test occursin("Progress: 10 / 10", string(last(logger.logs).message))

    # * Different log level
    N = 10
    C = Chart(MoreMaps.LogLogger(N, Warn))
    f = x -> (sleep(0.1); x^2)

    logger = TestLogger()
    y = with_logger(logger) do
        map(f, C, x)
    end
    @test y == map(f, x)
    @test map(logger.logs) do l
        occursin("Progress: ", string(l)) && l.level == Warn
    end |> all
    @test length(logger.logs) == N + 1

    # nlogs = 0 means log every iteration
    C = Chart(MoreMaps.LogLogger(0))
    logger = TestLogger()
    y = with_logger(logger) do
        map(identity, C, x)
    end
    @test y == map(identity, x)
    @test length(logger.logs) == length(x) + 1
    @test occursin(
        "Progress: 0 / $(length(x)) (??s / ??s)",
        string(first(logger.logs).message)
    )

    # * Test passing progress only, no Chart
    @test map(f, MoreMaps.LogLogger(), x) == map(f, x)
end

@testitem "LogLogger Pmap backend" setup = [Setup] begin
    using Distributed

    workers = Int[]
    try
        addprocs(2)
        @everywhere using MoreMaps

        x = randn(10)
        C = Chart(MoreMaps.Pmap(), MoreMaps.LogLogger(0))

        logger = TestLogger()
        y = with_logger(logger) do
            map(identity, C, x)
        end

        @test y == map(identity, x)
        @test length(logger.logs) == length(x) + 1
        @test map(logger.logs) do l
            occursin("Progress: ", string(l))
        end |> all
        @test occursin(
            "Progress: 0 / $(length(x)) (??s / ??s)",
            string(first(logger.logs).message)
        )
    finally
        nprocs() > 1 && rmprocs(Distributed.workers())
    end
end

@testitem "ProgressLogger nlogs=0" setup = [Setup] begin
    # Regression: nlogs = 0 used to throw DivideError in the extension's init_log!
    x = randn(10)
    C = Chart(MoreMaps.ProgressLogger(0))

    logger = TestLogger(; min_level = ProgressLogging.ProgressLevel)
    y = with_logger(logger) do
        map(identity, C, x)
    end
    @test y == map(identity, x)
    @test sum(map(x -> x.message.done, logger.logs)) == 1
end

@testitem "CallbackLogger" setup = [Setup] begin
    x = randn(10)
    f = x -> x^2

    infos = []
    C = Chart(CallbackLogger(info -> push!(infos, info)))
    y = @inferred map(f, C, x)

    @test y == map(f, x)
    @test length(infos) == length(x)
    @test map(info -> info.done, infos) == 1:length(x)
    @test all(info -> info.total == length(x), infos)
    @test all(info -> info.elapsed >= 0, infos)
    @test sort(map(info -> info.y, infos)) == sort(map(f, x))
    @test sort(map(info -> info.i, infos)) == 1:length(x)
end

@testitem "CallbackLogger Pmap backend" setup = [Setup] begin
    using Distributed

    try
        addprocs(2)
        @everywhere using MoreMaps

        x = randn(10)
        infos = [] # Mutated on the driver only; callback runs on the consumer task
        C = Chart(MoreMaps.Pmap(), CallbackLogger(info -> push!(infos, info)))
        y = map(identity, C, x)

        @test y == map(identity, x)
        @test length(infos) == length(x)
        @test map(info -> info.done, infos) == 1:length(x)
        @test sort(map(info -> info.i, infos)) == 1:length(x)
    finally
        nprocs() > 1 && rmprocs(Distributed.workers())
    end
end

@testitem "CompositeLogger" setup = [Setup] begin
    x = randn(10)
    N = 10

    # * LogLogger and CallbackLogger children both fire
    count = Ref(0)
    C = Chart(CompositeLogger(MoreMaps.LogLogger(0), CallbackLogger(_ -> count[] += 1)))
    logger = TestLogger()
    y = with_logger(logger) do
        map(identity, C, x)
    end
    @test y == map(identity, x)
    @test length(logger.logs) == length(x) + 1
    @test count[] == length(x)

    # * QualityLogger child receives the produced value y
    io = IOBuffer()
    q = MoreMaps.QualityLogger(; io = io, width = 3)
    C = Chart(CompositeLogger(q, CallbackLogger(_ -> nothing)))
    out = map(x -> NaN, C, x)
    @test all(isnan, out)
    @test q.done == length(x)
    @test occursin("█", String(take!(io)))
end

@testitem "LogLogger Daggermap backend" setup = [Setup] begin
    using Distributed
    using Dagger

    try
        addprocs(2)
        @everywhere using MoreMaps, Dagger

        x = randn(10)
        C = Chart(MoreMaps.Daggermap(; batchsize = 3), MoreMaps.LogLogger(0))

        logger = TestLogger()
        y = with_logger(logger) do
            map(identity, C, x)
        end

        @test y == map(identity, x)
        @test length(logger.logs) == length(x) + 1
        @test map(logger.logs) do l
            occursin("Progress: ", string(l))
        end |> all
    finally
        nprocs() > 1 && rmprocs(Distributed.workers())
    end
end

@testitem "Expansion progress" setup = [Setup] begin
    x = randn(10)
    y = randn(10)
    N = 10
    C = Chart(MoreMaps.LogLogger(N), Iterators.product)
    f = (x...) -> (sleep(0.01); +(x...))

    logger = TestLogger()
    z = with_logger(logger) do
        map(f, C, x, y)
    end
    @test z == map(sum, Iterators.product(x, y))
    @test map(logger.logs) do l
        occursin("Progress: ", string(l))
    end |> all
    @test length(logger.logs) ≥ N - 1
end

@testitem "Reports during a computation" setup = [Setup] begin
    using Term

    function ontime(P, reported)
        n = map(Chart(P), 1:10) do _
            t = time_ns() + 10^6 # Compute for 1 ms, without yielding
            while time_ns() < t
            end
            return reported()
        end
        return length(unique(n)) > 7
    end

    done = Ref(0)
    slow(e) = (foreach(_ -> yield(), 1:20); done[] = e.done) # Takes several turns, as printing does
    @test ontime(CallbackLogger(slow), () -> done[])

    io = IOBuffer()
    @test ontime(QualityLogger(; io), () -> position(io))

    P = MoreMaps.TermLogger()
    @test redirect_stdout(() -> ontime(P, () -> last(P.Progress.jobs).i), devnull)

    for P in (LogLogger(10), MoreMaps.ProgressLogger(10))
        logger = TestLogger(; min_level = Logging.BelowMinLevel)
        @test with_logger(() -> ontime(P, () -> length(logger.logs)), logger)
    end
end

@testitem "Reports without a value" setup = [Setup] begin
    infos = []
    P = CompositeLogger(CallbackLogger(info -> push!(infos, info)), QualityLogger(; io = devnull))

    MoreMaps.init_log!(P, 2)
    foreach(i -> MoreMaps.log_log!(P, i), 1:2)
    MoreMaps.close_log!(P)

    @test map(info -> (info.i, info.y), infos) == [(1, nothing), (2, nothing)]
    @test last(P.loggers).done == 2
end

@testitem "Term" setup = [Setup] begin
    using Term
    x = randn(10)

    C = Chart(MoreMaps.TermLogger())
    f = x -> (sleep(0.3); x^2)
    map(f, C, x)

    N = 10
    name = "testname"
    C = Chart(MoreMaps.TermLogger(N))
    f = x -> (sleep(0.3); x^2)
end

@testitem "Term Pmap" setup = [Setup] begin
    using Term
    using Distributed

    try
        workers = addprocs(2)
        @everywhere using MoreMaps, Term
        x = randn(10)
        C = Chart(MoreMaps.Pmap(), MoreMaps.TermLogger())
        y = map(abs, C, x)
        @test y == map(abs, x)

        C = Chart(MoreMaps.Pmap(), MoreMaps.TermLogger(5))
        y = map(abs, C, x)
        @test y == map(abs, x)
    finally
        nprocs() > 1 && rmprocs(Distributed.workers())
    end
end

@testitem "QualityLogger" setup = [Setup] begin
    x = randn(1000)
    _f(x) = (y = sqrt(complex(x)); real(y) > 0 ? NaN : y)
    f(x) = (sleep(0.01); _f(x))
    y = map(_f, x)

    io = IOBuffer()
    q = MoreMaps.QualityLogger(; io = io, width = 3, quality = z -> imag(z) == 0)
    C = Chart(q)

    out = map(f, C, x)
    out = map(f, Chart(QualityLogger()), x)

    @test filter(!isnan, out) == filter(!isnan, y)
    @test q.done == length(x)

    printed = String(take!(io))
    @test occursin("█", printed)
end

@testitem "QualityLogger default score" setup = [Setup] begin
    q = QualityLogger().quality
    @test all(==(0), map(q, Any[NaN, NaN32, complex(NaN, 1.0), complex(1.0, NaN)]))
    @test all(==(1), map(q, Any[1.0, Inf, 2, 1 // 2, true, 1.0 + 2im, missing, "a"]))
    @test q([complex(NaN, 0.0), 1.0 + 0im]) == 0.5
    @test q((NaN, 1.0)) == 0.5
    @test q([[NaN], [1.0, 2.0, 3.0]]) == 0.5 # The mean of the scores 0 and 1

    blocks(f) = (io = IOBuffer(); map(f, Chart(QualityLogger(; io)), 1:4); String(take!(io)))
    count_black(s) = count(MoreMaps._QL_BLACK * MoreMaps._QL_BLOCK, s)
    @test count_black(blocks(x -> complex(NaN, x))) == count_black(blocks(x -> complex(x, x))) + 4
end

@testitem "QualityLogger 6-color bands" setup = [Setup] begin
    x = randn(1000)

    q = MoreMaps.QualityLogger(; width = 16, quality = z -> z)
    out = map(identity, Chart(q), x)

    io = IOBuffer()
    q = MoreMaps.QualityLogger(; io = io, width = 16, quality = z -> z)
    C = Chart(q)

    out = map(identity, C, x)

    @test filter(!isnan, out) == filter(!isnan, x)
    @test q.done == length(x)

    printed = String(take!(io))
    @test occursin("█", printed)
end

@testitem "QualityLogger Pmap" setup = [Setup] begin
    using Distributed
    x = rand(1000)

    try
        workers = addprocs(3)
        @everywhere using MoreMaps

        out = map(abs, Chart(Pmap(), QualityLogger()), x)

        io = IOBuffer()
        q = MoreMaps.QualityLogger(; io = io, width = 16, quality = z -> z)
        C = Chart(q)

        out = map(identity, C, x)

        @test filter(!isnan, out) == filter(!isnan, x)
        @test q.done == length(x)

        printed = String(take!(io))
        @test occursin("█", printed)
    finally
        nprocs() > 1 && rmprocs(Distributed.workers())
    end
end

@testitem "Shared progress loggers" setup = [Setup] begin
    using Term
    for B in (Asyncmap(), Threaded())
        io = IOBuffer()
        infos = []
        lck = ReentrantLock()
        cb = CallbackLogger(e -> lock(() -> push!(infos, (e.y, e.done, e.total)), lck))
        q = QualityLogger(; io, use_color = false)
        p = MoreMaps.ProgressLogger(0)
        bar = MoreMaps.TermLogger()
        C = Chart(CompositeLogger(LogLogger(0), cb, q, p, bar))
        logs = TestLogger(; min_level = ProgressLogging.ProgressLevel)
        job = redirect_stdout(devnull) do
            t = @async with_logger(logs) do
                map(Chart(B), 3:5) do n
                    map(i -> (yield(); (n, i)), C, 1:n)
                end
            end
            timedwait(() -> istaskdone(t), 15) == :ok ? t : nothing
        end
        @test job !== nothing
        job === nothing && continue
        @test fetch(job) == [[(n, i) for i in 1:n] for n in 3:5]
        @test sort(infos) == [((n, i), i, n) for n in 3:5 for i in 1:n]
        @test sort([j.i for j in bar.Progress.jobs]) == [3, 4, 5]
        @test q.done == q.total in 3:5
        @test cb.done == cb.total in 3:5
        text = String(take!(io))
        @test count('█', text) == 12 + 3 * sum(length, ("0%", "<25%", "<50%", "<75%", "<100%", "100%"))
        msgs = [l.message for l in logs.logs if l.message isa ProgressLogging.Progress]
        @test length(msgs) == 12 + 2 * 3
        @test count(m -> m.done, msgs) == 3
        active = Set()
        for m in msgs
            if m.fraction == 0
                @test m.id ∉ active # Sequential jobs may reuse an id
                push!(active, m.id)
            else
                @test m.id in active
                m.done && delete!(active, m.id)
            end
        end
        @test isempty(active)
        for n in 3:5
            @test count(l -> occursin(" / $n (", string(l.message)), logs.logs) == n + 1
        end
    end
end

@testitem "Nested progress loggers" setup = [Setup] begin
    seen = []
    p = CallbackLogger(identity)
    p.callback = e -> begin
        push!(seen, (e.y, e.done, e.total))
        e.y == 1 && map(identity, p, [9])
    end
    t = @async map(identity, p, 1:3)
    status = timedwait(() -> istaskdone(t), 5)
    @test status == :ok
    if status == :ok
        @test fetch(t) == 1:3
        @test seen == [(1, 1, 3), (9, 1, 1), (2, 2, 3), (3, 3, 3)]
        @test p.done == p.total == 3
        empty!(seen)
        p.callback = e -> push!(seen, e.total)
        t = @async map(i -> sum(map(identity, p, 1:300)), p, 1:2)
        status = timedwait(() -> istaskdone(t), 5)
        @test status == :ok
        if status == :ok
            @test fetch(t) == fill(sum(1:300), 2)
            @test seen == repeat([fill(300, 300); 2], 2)
            @test p.done == p.total == 2
        end
    end
end

@testitem "Reports without unrelated task switches" setup = [Setup] begin
    with_logger(NullLogger()) do
        buf = Ref(0)
        for logger in (LogLogger, () -> CallbackLogger(identity), () -> QualityLogger(; io = devnull))
            y = map(Chart(Asyncmap(; ntasks = 2)), 1:2) do i
                buf[] = i
                map(_ -> buf[], Chart(logger()), 1:4)
            end
            @test y == [fill(1, 4), fill(2, 4)]
        end
        order = Int[]
        t = @async push!(order, 100)
        map(i -> push!(order, i), Chart(LogLogger()), 1:3)
        wait(t)
        @test order == [1, 2, 3, 100]
    end
    x = collect(1:4)
    @test map(identity, CallbackLogger(_ -> fill!(x, 0)), x) == [1, 0, 0, 0]
end

@testitem "Callback errors" setup = [Setup] begin
    err = ErrorException("callback failed")
    for B in (Sequential(), Threaded(), Asyncmap())
        p = CallbackLogger(_ -> throw(err))
        q = QualityLogger(; io = devnull)
        C = Chart(B, CompositeLogger(p, q))
        t = @async try
            map(identity, C, 1:600)
        catch e
            e
        end
        status = timedwait(() -> istaskdone(t), 5)
        @test status == :ok
        if status == :ok
            @test fetch(t) === err
            p.callback = identity
            @test map(identity, C, 1:3) == 1:3
            @test p.done == q.done == 3
        end
    end
end

@testitem "Sequential callback order and task" setup = [Setup] begin
    for cb in (identity, _ -> sleep(0.002))
        C = Chart(CallbackLogger(cb))
        Random.seed!(1)
        expected = map(_ -> rand(), 1:6)
        Random.seed!(1)
        @test map(_ -> rand(), C, 1:6) == expected
        caller = current_task()
        @test all(map(_ -> current_task() === caller, C, 1:6))
        @test task_local_storage(:key, 7) do
            map(_ -> get(task_local_storage(), :key, 0), C, 1:6) == fill(7, 6)
        end

        order = Int[]
        p = CallbackLogger(e -> (cb(e); push!(order, -e.i)))
        map(i -> push!(order, i), p, 1:3)
        @test order == [1, -1, 2, -2, 3, -3]

        lck = ReentrantLock()
        t = @async lock(lck) do
            map(i -> lock(() -> i, lck), C, 1:3)
        end
        status = timedwait(() -> istaskdone(t), 5)
        @test status == :ok
        status == :ok && @test fetch(t) == 1:3
    end
end

@testitem "Live logger state" setup = [Setup] begin
    p = CallbackLogger(identity)
    q = QualityLogger(; io = devnull)
    l = LogLogger(0)
    r = MoreMaps.ProgressLogger(0)
    m = Monitor()
    C = Chart(CompositeLogger(l, r, q, m, p))
    seen = []
    p.callback = e -> push!(seen, (p.total, p.done, q.done, l.current[], r.info.current[]))
    with_logger(NullLogger()) do
        for n in (3, 2)
            empty!(seen)
            totals = map(_ -> (p.total, q.total, l.total, r.info.total, m.n, m.backend), C, 1:n)
            @test totals == fill((n, n, n, n, n, Sequential()), n)
            @test seen == [(n, i, i, i, i) for i in 1:n]
        end
    end

    # A nested job must leave the visible outer counts intact.
    p.callback = e -> e.total == 3 && e.i == 1 && map(identity, p, 1:5)
    @test map(_ -> (p.total, p.done), p, 1:3) == [(3, 0), (3, 1), (3, 2)]
    @test p.total == p.done == 3
end

@testitem "Overlapping logger completion" setup = [Setup] begin
    p = CallbackLogger(identity)
    started, release = Channel{Nothing}(1), Base.Event()
    p.callback = e -> e.total == 3 && e.i == 1 && (put!(started, nothing); wait(release))
    t = @async map(identity, p, 1:3)
    try
        @test timedwait(() -> isready(started), 5) == :ok
        @test (p.total, p.done) == (3, 1)
        @test map(identity, p, 1:2) == 1:2
        @test (p.total, p.done) == (3, 1)
    finally
        notify(release)
    end
    status = timedwait(() -> istaskdone(t), 5)
    @test status == :ok
    if status == :ok
        @test fetch(t) == 1:3
        @test p.total == p.done == 3
    end
end

@testitem "Custom channel logger" setup = [Setup] begin
    mutable struct Counter <: MoreMaps.ChannelProgress
        channel::Union{Nothing, RemoteChannel{Channel{Int}}}
        consumer::Union{Nothing, Task}
        seen::Vector{Int}
    end
    function MoreMaps.init_log!(P::Counter, total)
        ch = MoreMaps._open_channel!(P, Int)
        return P.consumer = @async while true
            i = take!(ch)
            iszero(i) && break
            push!(P.seen, i)
        end
    end
    MoreMaps.log_log!(P::Counter, i) = MoreMaps._report!(P, i)
    MoreMaps.close_log!(P::Counter) = MoreMaps._close_consumer!(P, 0)
    p = Counter(nothing, nothing, Int[])
    @test map(identity, Chart(CompositeLogger(p, CallbackLogger(identity))), 1:3) == 1:3
    @test p.seen == 1:3
    @test istaskdone(p.consumer)
end

@testitem "Distributed callbacks" setup = [Setup] begin
    using Dagger
    w = only(addprocs(1))
    try
        @everywhere using MoreMaps, Dagger
        ctx = Dagger.Sch.eager_context() # Other tests may have started the scheduler
        if Dagger.OSProc(w) ∉ Dagger.procs(ctx)
            Dagger.addprocs!(ctx, [w])
            fetch(Dagger.@spawn identity(1))
        end
        for B in (Pmap(), Daggermap(; batchsize = 300, scope = Dagger.scope(worker = w)))
            seen = []
            p = CallbackLogger(e -> push!(seen, (myid(), e.done, e.y.worker_id)))
            C = Chart(B, p)
            map(MoreMaps.cpu_intensive_task, C, 1:4)
            @test seen == [(myid(), i, w) for i in 1:4]
            err = ErrorException("driver callback")
            p.callback = _ -> throw(err)
            t = @async try
                map(identity, C, 1:300)
            catch e
                e
            end
            status = timedwait(() -> istaskdone(t), 20)
            @test status == :ok
            status == :ok && @test fetch(t) === err
        end
    finally
        Dagger.rmprocs!(Dagger.Sch.eager_context(), [w])
        rmprocs(w)
    end
end

@testitem "Reuse loggers after errors" setup = [Setup] begin
    loggers = (CallbackLogger(identity), QualityLogger(; io = devnull), Monitor())
    C = Chart(CompositeLogger(loggers))
    @test_throws "mapped" map(_ -> error("mapped"), C, 1:3)
    @test isempty(MoreMaps._active)

    started = Channel{Nothing}(Inf)
    t = @async map(_ -> (put!(started, nothing); sleep(0.05)), C, 1:200)
    take!(started)
    schedule(t, InterruptException(); error = true)
    @test timedwait(() -> istaskdone(t), 5) == :ok
    @test istaskfailed(t)
    @test isempty(MoreMaps._active)

    p, q, m = loggers
    @test map(identity, C, 1:2) == 1:2
    @test (p.total, p.done, q.total, q.done, m.n) == (2, 2, 2, 2, 2)
end

@testitem "One logger twice in a composite" setup = [Setup] begin
    seen = Int[]
    p = CallbackLogger(e -> push!(seen, e.i))
    @test map(identity, CompositeLogger(p, p), 1:3) == 1:3
    @test seen == [1, 1, 2, 2, 3, 3]
    @test p.done == p.total == 3
    @test isempty(MoreMaps._active)
end

@testitem "Many overlapping maps on one logger" setup = [Setup] begin
    p = LogLogger(0)
    t = @async with_logger(NullLogger()) do
        [map(i -> sum(map(identity, p, 1:i)), Chart(Threaded()), 1:20) for _ in 1:50]
    end
    status = timedwait(() -> istaskdone(t), 30)
    @test status == :ok
    if status == :ok
        @test all(==(cumsum(1:20)), fetch(t))
        @test p.current[] == p.total in 1:20
        @test isempty(MoreMaps._active)
    end
end

@testitem "Locks with concurrent callbacks" setup = [Setup] begin
    using OhMyThreads
    for B in (Threaded(), Asyncmap(), OhMyThreaded()), cb in (identity, _ -> sleep(0.001))
        lck = ReentrantLock()
        t = @async map(i -> lock(() -> i, lck), Chart(B, CallbackLogger(cb)), 1:20)
        status = timedwait(() -> istaskdone(t), 10)
        @test status == :ok
        status == :ok && @test fetch(t) == 1:20
    end
end
