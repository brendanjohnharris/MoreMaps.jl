# * Threaded map
"""
    Threaded()

Maps concurrently over elements of an array using `Threads.@threads`.
Each free thread takes the next element, so elements of uneven cost are balanced.


Best for:
- Medium to large arrays
- Single-machine parallelism

## Usage

```jldoctest
julia> using MoreMaps

julia> C = Chart(Threaded())
Chart{MoreMaps.All, Threaded, NoProgress, NoExpansion}(Threaded(), NoProgress(), NoExpansion())

julia> data = [1, 2, 3, 4, 5];

julia> result = map(x -> x^2, C, data)
5-element Vector{Int64}:
  1
  4
  9
 16
 25

julia> nested_data = [[1, 2], [3, 4], [5, 6]]; # Works with nested arrays

julia> C_nested = Chart(Vector{Int}, Threaded());

julia> result = map(sum, C_nested, nested_data)
3-element Vector{Int64}:
  3
  7
 11
```

**Note**: Elements run in no fixed order (results keep the input order); use `Sequential()`
if `f` has order-dependent side effects, or for debugging.
Performance depends on the number of threads available. Start Julia with `julia -t auto` or set the `JULIA_NUM_THREADS` environment variable.

See also: [`Sequential`](@ref), [`Chart`](@ref)
"""
Threaded
export Threaded
const ThreadedChart = Chart{L, B} where {L, B <: Threaded}
function MoreMaps._map(f, C::ThreadedChart, itrs...)
    return MoreMaps._run_map(f, C, itrs) do g, ys, idxs, xs
        next = Threads.Atomic{Int}(1) # As `@threads :greedy`, but without a channel
        Threads.@threads for _ in 1:Threads.threadpoolsize()
            while (i = Threads.atomic_add!(next, 1)) <= length(idxs)
                @inbounds ys[i][] = g(i, map(Base.Fix2(getindex, i), xs)...)
            end
        end
    end
end
