@testitem "Default leaf map" setup = [Setup] begin
    x = [1:NN for NN in 1:5]
    y = [sum(1:NN) for NN in 1:5]
    C = MoreMaps.Chart()
    @test MoreMaps.leaf(C) === MoreMaps.All
    @test map(sum, C, x) == y
end
@testitem "Nested array map" setup = [Setup] begin
    x = [[1:n for n in 1:NN] for NN in 1:5]
    y = [[sqrt.(1:n) for n in 1:NN] for NN in 1:5]
    C = MoreMaps.Chart(Union{})
    @test map(sqrt, C, x) == y
end
@testitem "Nested array map" setup = [Setup] begin
    x = [[1:n for n in 1:NN] for NN in 1:5]
    y = [[extrema(1:n) for n in 1:NN] for NN in 1:5]
    C = MoreMaps.Chart(Union{})
    @test map(extrema, C, x) != y
    C = MoreMaps.Chart(UnitRange)
    @test map(extrema, C, x) == y
end

@testitem "Leaf types without reading values" setup = [Setup] begin
    struct CountReads{T} <: AbstractVector{T}
        n::Base.RefValue{Int}
    end
    Base.size(::CountReads) = (2,)
    Base.getindex(x::CountReads, i::Int) = (x.n[] += 1)

    for L in (Int, Union{}, MoreMaps.All)
        @test map((_, y) -> y, Chart(L), [1, 2], CountReads{Any}(Ref(0))) == [1, 2]
        @test map(identity, Chart(L), CountReads{Int}(Ref(0))) == [1, 2]
    end
    y = Vector{Any}(undef, 2)
    y[1] = 5
    @test_throws "first" map((a, b) -> error("first"), Chart(Int), [1, 2], y)
    @test map((a, b) -> (y[2] = 7; a + b), Chart(Int), [1, 2], y) == [6, 9]

    C = Chart(Int)
    x = [1, 2]
    for T in (Any, Union{Missing, Int})
        result = map(+, C, x, T[10, 20])
        @test result == [11, 22]
        @test result isa Vector{Int}
        @test map(+, C, [x], [T[10, 20]]) isa Vector{Vector{Int}}
        @test isequal(map(+, C, x, T[10, missing]), [11, missing])
    end
    @test map(+, C, x, Any[1, 2.5]) == [2, 4.5]
    @test @inferred(map(+, C, [x], [[1.0, 2.0]])) isa Vector{Vector{Float64}}
    @test map(+, C, [x], [Any[1, 2.5]]) == [[2, 4.5]]
    f(a, b) = length(a) + length(b)
    @test map(f, C, [x, x], Any[[5, 6], [7.5, 8.5]]) isa Vector{Vector{Int}}
end

@testitem "Instance eltype" setup = [Setup] begin
    struct Wrapped <: AbstractVector{Any}
        data::Vector
    end
    Base.size(x::Wrapped) = size(x.data)
    Base.getindex(x::Wrapped, i::Int) = x.data[i]
    Base.eltype(x::Wrapped) = eltype(x.data)
    @test map(identity, Chart(), Wrapped([1, 2])) isa Vector{Int}
    @test map(+, Chart(), [1, 2], Wrapped([1.5, 2.5])) isa Vector{Float64}
    @test map(identity, Chart(), Wrapped(Float64[])) isa Vector{Float64}
    @test map(identity, Chart(Int), Wrapped([1, 2])) == [1, 2]
    rows(x) = ((i,) for i in x)
    @test map(identity, Chart(Int, rows), Wrapped(Int[])) isa Vector{Int}
    @test_throws ArgumentError map(identity, Chart(Int, rows), Wrapped(Float64[]))
end

@testitem "Empty later inputs below a leaf" setup = [Setup] begin
    for y in ((), Union{}[])
        @test map(+, Chart(Int), [Int[]], y) == [Int[]]
        @test map(+, Chart(Int), [[Int[]]], y) == [[Int[]]]
        @test isempty(map(+, Chart(Union{}), Vector{Int}[], y))
    end
end

@testitem "Partly nested arrays" setup = [Setup] begin
    for E in (NoExpansion(), zip, Iterators.product)
        C = Chart(Union{}, E)
        @test map(-, C, Any[1, [2, 3]]) == Any[-1, [-2, -3]]
        @test map(-, C, Any[[1, 2], 3, Int[]]) == Any[[-1, -2], -3, Int[]]
        @test map(-, C, Any[1, Any[[2], 3]]) == Any[-1, Any[[-2], -3]]
    end
end

@testitem "Narrow completed leaves" setup = [Setup] begin
    using DimensionalData
    C = Chart(Int)
    @test map(*, Chart(Float64), [1.0, 2.0], Any[3.0, 4.0]) isa Vector{Float64}
    @test map(+, C, [1, 2], Any[3, 4], [5, 6]) isa Vector{Int}
    @test map(+, C, [1, 2], Any[3, 4], [5.5, 6.5]) == [9.5, 12.5]
    @test map(+, C, [[1], [2]], [Any[10], Any[2.5]]) == [[11], [4.5]]
    @test map(+, C, [[[1, 2]]], [[Any[10, 20]]]) isa Vector{Vector{Vector{Int}}}
    @test map(+, C, [1 2; 3 4], Any[2 3; 4 5]) isa Matrix{Int}
    @test map(+, C, Int[], Any[]) isa Vector{Any} # No evidence to narrow
    @test map(+, C, Int[], Float64[]) isa Vector{Float64}
    @test map(+, C, [Int[], [1]], [Any[], Any[2]]) isa Vector{Vector{Int}}
    f(x, y) = x == 1 ? missing : x + y
    @test isequal(map(f, C, [1, 2], Any[2, 3]), [missing, 5])
    @test map(+, Chart(), [1, 2], Any[10, 20]) isa Vector{Any}
    x = DimArray([1, 2], X(3:4); name = :x, metadata = Dict(:k => 1))
    y = map(+, C, x, Any[10, 20])
    @test eltype(y) == Int
    @test dims(y) == dims(x)
    expected = map(+, C, x, [10, 20])
    @test y == expected
    @test DimensionalData.name(y) == DimensionalData.name(expected)
    @test DimensionalData.metadata(y) == DimensionalData.metadata(x)
end

@testitem "Narrow only compatible results" setup = [Setup] begin
    C = Chart(Int)
    @test map(+, C, [1, 2], Any[3, 4], [5.5, 6.5]) isa Vector{Float64}
    @test map(tuple, C, [1, 2], Any[3, 4]) isa Vector{Tuple{Int, Int}}
    @test map((x, y) -> y, C, [1, 2], Any[1, 2.0]) isa Vector{Any}
    @test map(.+, Chart(Vector{Int}), [[1, 2]], Any[[1.0, 2.5]]) == [[2.0, 4.5]]
    f(x, y) = x > 0 ? x + y : missing
    @test map(f, C, [1, 2], Union{Missing, Int}[1, 2]) isa Vector{Union{Missing, Int}}
end

@testitem "Narrow from the completed output" setup = [Setup] begin
    x = [[1], [2]]
    function f(a, b)
        x[2] = Int[] # The views already refer to the original inner arrays
        return a + b
    end
    @test map(f, Chart(Int), x, [Any[10], Any[20]]) == [[11], [22]]
end

@testitem "Narrow uneven containers" setup = [Setup] begin
    using DimensionalData
    C = Chart(Int)
    y = map(+, C, AbstractVector{Int}[1:2, [3]], [Any[1, 2], Any[3]])
    @test y == [[2, 4], [6]]
    @test y isa Vector{Vector{Int}}
    y = map(+, C, [[Int[], [1]], Vector{Int}[]], [[Any[], Any[1]], []])
    @test y == [[Int[], [2]], Vector{Int}[]]
    @test y isa Vector{Vector{Vector{Int}}}
    x = DimArray([1, 2], X(3:4))
    y = only(map(+, C, [x], [Any[3, 4]]))
    @test y == map(+, C, x, [3, 4])
    @test dims(y) == dims(x)
    @test map((a, b) -> nothing, C, [1, 2], Any[3, 4]) isa Vector{Nothing}
    @test map(+, C, (1, 2), Any[3, 4]) === (4, 6)

    # The type depends on the results, so Julia can only infer the two options
    T = Base.promote_op(map, typeof(+), typeof(C), Vector{Int}, Vector{Any})
    @test Vector{Int} <: T <: Union{Vector{Any}, Vector{Int}}
end
