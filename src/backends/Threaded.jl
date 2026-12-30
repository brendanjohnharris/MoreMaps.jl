# * Threaded map
"""
    Threaded()

Maps concurrently over elements of an array using `Threads.@threads`.
Each free thread takes the next few elements: one at a time if they are slow, up to 8 if they are fast.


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
Elements must not wait for each other, since one thread can hold both.
Performance depends on the number of threads available. Start Julia with `julia -t auto` or set the `JULIA_NUM_THREADS` environment variable.

See also: [`Sequential`](@ref), [`Chart`](@ref)
"""
Threaded
export Threaded
const ThreadedChart = Chart{L, B} where {L, B <: Threaded}
function MoreMaps._map(f, C::ThreadedChart, itrs...)
    return MoreMaps._run_map(f, C, itrs) do g, ys, idxs, xs
        MoreMaps._foreach_chunk(length(idxs)) do i
            @inbounds ys[i][] = g(i, map(Base.Fix2(getindex, i), xs)...)
        end
    end
end

"""
Call `work(i)` for each `i` in `1:n` on all threads. Free threads take the next chunk of elements,
which starts at one element and doubles, up to 8, while chunks finish within 10 µs.
"""
function _foreach_chunk(work::F, n) where {F}
    nt = Threads.threadpoolsize()
    most = clamp(n ÷ 8nt, 1, 8) # Larger chunks are hardly faster, and balance uneven elements worse
    next = Threads.Atomic{Int}(1)
    Threads.@threads for _ in 1:nt
        len = 1
        while (first = Threads.atomic_add!(next, len)) <= n
            started = time_ns()
            foreach(work, first:min(first + len - 1, n))
            len = time_ns() - started < 10_000 ? min(2len, most) : max(len ÷ 2, 1)
        end
    end
    return
end
