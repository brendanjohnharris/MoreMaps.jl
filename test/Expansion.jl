@testitem "Expansion" setup = [Setup] begin
    x = 1:2
    y = 3:4
    f = identity
    C = Chart(Iterators.product)
    @test_throws "return type" (@inferred map(f, C, x))
    @test map(f, C, x) == map(f, x)

    f = +
    @test map(f, C, x, y) == [4 5; 5 6]

    C = Chart(MoreMaps.Sequential(), Float64) # Wrong leaf gives error
    @test_throws ArgumentError map(f, C, x)

    C = Chart(MoreMaps.Sequential(), Integer)
    y = @inferred map(f, C, x)
    @test y == map(f, x)

    C = Chart(MoreMaps.Sequential(), Union{}) # * Generic map. Must specify a leaf other than Union{} for type stability
    @test_throws "return type" (@inferred map(f, C, x))
    @test map(f, C, x) == map(f, x)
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
