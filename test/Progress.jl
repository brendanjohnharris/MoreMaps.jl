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
