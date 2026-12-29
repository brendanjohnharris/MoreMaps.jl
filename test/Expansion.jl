@testitem "Expansion" setup = [Setup] begin
    x = 1:2
    y = 3:4
    f = identity
    C = Chart(Iterators.product)
    @test @inferred(map(f, C, x)) == map(f, x)

    f = +
    @test map(f, C, x, y) == [4 5; 5 6]

    C = Chart(MoreMaps.Sequential(), Float64) # Wrong leaf gives error
    @test_throws ArgumentError map(f, C, x)

    C = Chart(MoreMaps.Sequential(), Integer)
    y = @inferred map(f, C, x)
    @test y == map(f, x)

    C = Chart(MoreMaps.Sequential(), Union{}) # * Generic map
    @test @inferred(map(f, C, x)) == map(f, x)
end

@testitem "Expansion of tuples" setup = [Setup] begin
    using Dagger, DimensionalData, OhMyThreads, Polyester

    x, y = (1, 2), (10, 20, 30)
    z = [11 21 31; 12 22 32]
    backends = [
        Sequential(), Threaded(), Pmap(), Asyncmap(),
        Daggermap(), OhMyThreaded(), Polyestered(),
    ]
    @testset "$(nameof(typeof(B)))" for B in backends
        C = Chart(B, Iterators.product)
        @testset "$(nameof(typeof(ys)))" for ys in (y, collect(y), 10:10:30, Y(10:10:30), (; a = 10, b = 20, c = 30))
            @test map(+, C, x, ys) == z
            @test map(+, C, collect(x), ys) == z
        end
        @test map(+, C, x, y, (100, 200)) == [i + j + k for i in x, j in y, k in (100, 200)]
        @test map(+, C, (a = 1, b = 2), (a = 10, b = 20)) == [11 21; 12 22]
        @test map(+, C, (a = 1, b = 2), y) == z
    end

    # * An array even if there are as many results as elements in the first tuple
    C = Chart(Iterators.product)
    @test map(-, C, x) == [-1, -2]
    @test map(-, C, (a = 1, b = 2)) == [-1, -2]
    @test map(+, C, x, (10,)) == [11; 12;;]
    @test map(+, C, x, Int[]) == zeros(Int, 2, 0)

    # * Other expansions
    C = Chart(zip)
    @test map(+, C, x, y) == [11, 22]
    @test map(+, C, y, x) == [11, 22]
    triangle(a, b) = [(i, j) for i in a for j in b if i <= j]
    @test map(tuple, Chart(triangle), (1, 2, 3), (1, 2, 3)) == triangle(1:3, 1:3)

    # * Without an expansion, still a tuple
    @test map(+, Chart(), x, (10, 20)) === (11, 22)
    @test map(+, Chart(), (a = 1, b = 2), (a = 10, b = 20)) === (a = 11, b = 22)
    struct CustomChart <: MoreMaps.AbstractChart end
    MoreMaps._map(f, ::CustomChart, xs...) = map(f, xs...)
    @test map(-, CustomChart(), x) === (-1, -2)
    @test map(-, CustomChart(), (a = 1, b = 2)) === (a = -1, b = -2)
end

@testitem "Expansion arguments" setup = [Setup] begin
    using Dagger, DimensionalData, OhMyThreads, Polyester

    square(x) = Iterators.product(x, x)
    lazy(a, b) = zip(a, Iterators.Stateful(b)) # Can be read only once
    sums(a, b) = ((x, y, x + y) for x in a, y in b)
    firsts(a, b) = ((x,) for x in a, _ in b)
    adjacent(x) = ((x[1], x[2]), (x[2], x[3]))
    x = [1, 2, 3]
    backends = [
        Sequential(), Threaded(), Pmap(), Asyncmap(),
        Daggermap(), OhMyThreaded(), Polyestered(),
    ]
    @testset "$(nameof(typeof(B)))" for B in backends
        @test map(+, Chart(B, square), [1, 2]) == [2 3; 3 4]
        @test map(+, Chart(B, square), (1, 2)) == [2 3; 3 4]
        @test map(tuple, Chart(B, enumerate), ["a", "b"]) == [(1, "a"), (2, "b")]
        @test map(tuple, Chart(B, sums), [1, 2], [10, 20]) == [(1, 10, 11) (1, 20, 21); (2, 10, 12) (2, 20, 22)]
        @test map(tuple, Chart(B, firsts), [1, 2], [10, 20]) == [(1,) (1,); (2,) (2,)]
        @test map(tuple, Chart(B, lazy), [1, 2], [10, 20, 30, 40]) == [(1, 10), (2, 20)]
        @test map(+, Chart(B, adjacent), x) == [3, 5]
    end
    @test map(+, Chart(NamedTuple{(:a, :b)} ∘ adjacent), x) == [3, 5]
    @test sort(map(+, Chart(Set ∘ adjacent), x)) == [3, 5]
    @test dims(map(+, Chart(square), X(1:2))) == (X(1:2), X(1:2))

    # * Elements that aren't tuples
    @test map(-, Chart(reverse), [1, 2, 3]) == [-3, -2, -1]
    @test map(-, Chart(transpose), [1, 2]) == transpose([-1, -2])
    @test map(-, Chart(transpose), [1, 2]) isa typeof(transpose([1, 2]))
    @test map(+, Chart((a, b) -> ([x, y] for x in a, y in b)), [1, 2], [10, 20]) == [11 21; 12 22]
    @test map(+, Chart((a, b) -> CartesianIndices((a, b))), 1:2, 1:2) == [2 3; 3 4]

    # * Any number of arguments, but the same for each call
    @test_throws "same number of arguments" map(+, Chart(x -> [ntuple(identity, n) for n in x]), [1, 2])
    @test_throws "same number of arguments" map(+, Chart(x -> ((x[1],), (x[2], x[3]))), x)
    @test map(+, Chart(_ -> ()), x) == []
    @test map(+, Chart(square), Int[]) == zeros(Int, 0, 0)
    @test map(+, Chart((a, b) -> Any[]), [1], [2]) == []
end

@testitem "Expansion stability" setup = [Setup] begin
    using Dagger, DimensionalData, OhMyThreads, Polyester

    x, y = [1, 2], [1.5, 2.5, 3.5]
    C = Iterators.product
    @testset "$(nameof(typeof(B)))" for B in [
            Sequential(), Threaded(), Pmap(), Asyncmap(),
            Daggermap(), OhMyThreaded(), Polyestered(),
        ]
        @test @inferred(map(+, Chart(B, C), x, y)) == x .+ y'
        @test @inferred(map(+, Chart(B, C), X(1:2), Y(1:3))) == (1:2) .+ (1:3)'
    end
    @test @inferred(map(-, Chart(C), x)) == -x
    @test @inferred(map(tuple, Chart(C), x, y, x)) == [(i, j, k) for i in x, j in y, k in x]
    @test @inferred(map(+, Chart(C), (1, 2), (10, 20, 30))) == [11 21 31; 12 22 32]
    @test @inferred(map(+, Chart(C), (a = 1, b = 2), (a = 10, b = 20))) == [11 21; 12 22]
    @test @inferred(map(+, Chart(zip), x, y)) == [2.5, 4.5]
    @test @inferred(map(+, Chart(Real, C), x, x)) == x .+ x'
    @test map(tuple, Chart(C), (1, 2.5), x) == [(i, j) for i in (1, 2.5), j in x] # Types known only at run time
end

@testitem "Expansion of nested arrays" setup = [Setup] begin
    using Dagger, OhMyThreads, Polyester

    x = [[1, 2], [3, 4]]
    y = [[5, 6], [7, 8]]
    z = [[1.5, 2.5], [3.5, 4.5]]
    outer(xs, ys) = [tuple.(a, b') for a in xs, b in ys]
    P = Iterators.product
    @testset "$(nameof(typeof(B)))" for B in [
            Sequential(), Threaded(), Pmap(), Asyncmap(),
            Daggermap(), OhMyThreaded(), Polyestered(),
        ]
        @test map(-, Chart(B, Union{}, P), x) == -x
        @testset "$L" for L in (Union{}, Int)
            @test map(+, Chart(B, L, Tuple ∘ zip), x, y) == x .+ y
            @test map(tuple, Chart(B, L, P), x, y) == outer(x, y)
            @test map(tuple, Chart(B, L, P), x, z) == outer(x, z)
        end
        @testset "$L" for L in (Vector{Int}, Vector, AbstractVector)
            @test map(tuple, Chart(B, L, P), x, y) == [(a, b) for a in x, b in y]
            @test map(tuple, Chart(B, L, P), x, z) == [(a, b) for a in x, b in z]
            @test map((a, b) -> a .* b, Chart(B, L, P), x, z) == [a .* b for a in x, b in z]
        end
    end

    C = Chart(Union{}, P)
    @test map(+, C, [x], [y]) == fill([[a + b for a in i, b in j] for i in x, j in y], 1, 1)
    @test map(tuple, C, [[1], [2, 3, 4]], [[5, 6]]) == outer([[1], [2, 3, 4]], [[5, 6]])
    @test map(+, Chart(Union{}, zip), x, y) == x .+ y
    @test map(+, C, x, [10, 20]) == [a .+ b for a in x, b in (10, 20)]
    @test size.(map(+, C, x, [Int[]])) == fill((2, 0), 2, 1)
    @test map(tuple, Chart(Vector{Int}, P), x, [10, 20]) == [(a, b) for a in x, b in (10, 20)]
    @test_throws "not found" map(tuple, Chart(Vector{Int}, P), z, x) # The leaf is found in the first input
end

@testitem "Empty inputs" setup = [Setup] begin
    using Dagger, OhMyThreads, Polyester
    P = Iterators.product
    for B in (Sequential(), Threaded(), Asyncmap(), Pmap(), Daggermap(), OhMyThreaded(), Polyestered())
        @test map(sqrt, Chart(B), ()) === ()
        @test map(sqrt, Chart(B, Union{}), ()) === ()
        @test isempty(map(sqrt, Chart(B), Union{}[]))
        @test size(map(+, Chart(B, Union{}, P), (1, 2), ())) == (2, 0)
        @test size(map(+, Chart(B, P), (), (1, 2))) == (0, 2)
        @test size(map(+, Chart(B, P), (1, 2), ())) == (2, 0)
    end
    x = Union{Missing, Int}[]
    @test map(tuple, Chart(P), Int[], ["a"]) isa Matrix{Tuple{Int, String}}
    @test map((a, b) -> a, Chart(P), x, 1:2) isa Matrix{Union{Missing, Int}}
    @test map((a, b) -> b, Chart((a, b) -> [[i, j] for i in a, j in b]), Int[], 1:2) isa Matrix{Int}
    g(x) = zip(abs(i) for i in x) # `eltype` is `Tuple{Any}`
    @test map(identity, Chart(g), Int[]) isa Vector{Int}
    @test map(identity, Chart(Int, g), Int[]) isa Vector{Int}
    for C in (Chart(Int), Chart(Int, P)) # A leaf below the empty input
        @test map(identity, C, Vector{Int}[]) isa Vector{Vector{Int}}
    end
end

@testitem "Leaves of several types" setup = [Setup] begin
    using Dagger, OhMyThreads, Polyester
    x = [[1, 2], [3, 4]]
    y = [[1.5, 2.5], [3.5, 4.5]]
    for B in (Sequential(), Threaded(), Asyncmap(), Pmap(), Daggermap(), OhMyThreaded(), Polyestered())
        for L in (Vector{Int}, Vector, Any) # Leaves of the first input
            @test map(.+, Chart(B, L), x, y) == map(.+, x, y)
        end
        @test map(+, Chart(B, Int), x, y) == map(.+, x, y)
        @test map(sum, Chart(B, Any), x) == [3, 7]
        @test map(tuple, Chart(B, Any, Iterators.product), x, y) == [(i, j) for i in x, j in y]
    end
    @test @inferred(map(.+, Chart(Vector{Int}), x, y)) == map(.+, x, y)
    for L in (Union{}, Int, Vector{Int}) # An input of element type `Any`
        @test map(.+, Chart(L), x, Any[[1.5, 2.5], [3.5, 4.5]]) == map(.+, x, y)
        @test map(.+, Chart(L), x, Any[[10, 20], [30, 40]]) isa Vector{Vector{Int}}
    end
    @test_throws "not found" map(tuple, Chart(Matrix{Int}), x, x)
    for L in (Matrix{Int}, Union{Int, Matrix{Int}}) # The expansion makes such matrices
        @test_throws "Leaf type" map(*, Chart(L, Iterators.product), x, x)
    end
    @test_throws "Leaf type" map(tuple, Chart(Matrix{Int}, Iterators.product), [Int[]], [Int[]])
    for C in (Chart(Vector), Chart(Vector, Iterators.product)) # A leaf that contains leaves
        @test map(length, C, [[[1, 2]], [[3], [4]]]) == [1, 2]
    end
    for C in (Chart(Union{}), Chart(Union{}, Iterators.product))
        @test map(identity, C, [[1], ["a"]]) == [[1], ["a"]]
    end
    n = 2^24 + 1 # Not a `Float32`
    f(_, y) = y isa Int ? y : 0.0f0
    @test map(f, Chart(Union{}, zip), [[[1]], [["a"]]], [[[n]], [[2]]]) == [[[n]], [[2]]]
end

@testitem "Transpose and adjoint expansions" setup = [Setup] begin
    for E in (transpose, adjoint), T in (Union{Missing, Int}, Any)
        for x in (T[1, 2], T[1, missing], T[1 2; missing 4], T[1 2; 3 4])
            @test isequal(map(-, Chart(E), x), E(-x))
        end
    end
    @test map(identity, Chart(adjoint), Any[1 + 2im, 3]) == [1 - 2im 3]
    @test isequal(map(identity, Chart(x -> transpose(x)), Any[missing, 1]), transpose([missing, 1]))
    @test isequal(map(identity, Chart(x -> adjoint(x)), Union{Int, Missing}[1, missing]), adjoint([1, missing]))
end

@testitem "Empty expansion leaf types" setup = [Setup] begin
    rows(x) = ((i,) for i in x)
    for L in (Real, Union{Float64, Int}, Union{Missing, Int}), E in (rows, reverse)
        @test map(identity, Chart(L, E), L[]) isa Vector{L}
    end
    for E in (rows, reverse, Iterators.product, zip)
        @test_throws ArgumentError map(identity, Chart(Int, E), Float64[])
    end
end

@testitem "Indexed expansion rows" setup = [Setup] begin
    struct Entry
        a::Int
        b::Int
    end
    Base.getindex(r::Entry, i::Int) = getfield(r, i)
    @test map(+, Chart((a, b) -> Entry.(a, b)), [1, 2], [3, 4]) == [4, 6]
    row(a, b) = Dict(2 => b, 1 => a)
    @test map(tuple, Chart((a, b) -> row.(a, b)), [1], [3]) == [(1, 3)]
    @test map(tuple, Chart(x -> row.(x, x)), [1, 2]) == [(1, 1), (2, 2)]
    @test map(tuple, Chart((a, b) -> [Dict(1 => a[1])]), [1], [3]) == [(1,)]
    @test map(tuple, Chart(x -> [Dict(4 => x[1], -2 => x[2])]), [1, 2]) == [(2, 1)]
    @test map(tuple, Chart(x -> [Dict(:a => x[1])]), [1]) == [(:a => 1,)]
end

@testitem "One pass over a wide product" setup = [Setup] begin
    args = ntuple(_ -> 1:3, 8)
    C = Chart(Iterators.product)
    @test map(+, C, args...) == map(sum, Iterators.product(args...))
    bytes(c, x) = @allocated MoreMaps.expand(c, x)
    bytes(C, args)
    @test map(+, Chart(zip), [1 2; 3 4], 1:4) == [2, 5, 5, 8]
    @test map(+, Chart(zip), fill(1), [2, 3]) == [3]
    columns = length(args) * 3^8 * sizeof(Int)
    @test bytes(C, args) < 3columns ÷ 2 # No second copy of the product
    n = Ref(0)
    rows(x) = ((i, (n[] += 1; i)) for i in x)
    @test map(+, Chart(rows), 1:3) == [2, 4, 6]
    @test n[] == 3
end

@testitem "Offset axes" setup = [Setup] begin
    using OffsetArrays
    x = OffsetArray([1, 2, 3], -1:1)
    for B in (Sequential(), Threaded(), Asyncmap())
        y = map(-, Chart(B), x)
        @test y == -x
        @test axes(y) == axes(x)
    end
    @test map(+, Chart(Int), x, OffsetArray(Any[1, 2, 3], -1:1)) == 2x
    @test only(map(-, Chart(Int), [x])) == -x
    m = OffsetArray([1 2; 3 4], 0:1, 2:3)
    @test map(-, Chart(), m) == -m
    @test_throws BoundsError map(+, Chart(), x, [1, 2, 3])

    r = Base.IdentityUnitRange(2:3) # A range, but its axes don't start at 1
    for (f, y) in ((Iterators.product, 1:2), (Iterators.product, x), (zip, r))
        rows = collect(f(r, y))
        z = map(+, Chart(f), r, y)
        @test axes(z) == axes(rows)
        @test z == map(sum, rows)
    end
    @test_throws DimensionMismatch map(+, Chart(zip), r, 1:2)
end
