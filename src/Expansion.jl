"""
    expand(f, L, itrs)

Combine the inputs `itrs` with the expansion `f`, and return one array for each argument of the
mapped function. Each element of `f(itrs...)` holds the arguments of one call. If the first of
them is an array, but not a leaf of type `L`, they are expanded in turn.
"""
function expand(f::Function, ::Type{L}, itrs::Tuple) where {L}
    itr = f(itrs...)
    if itr isa AbstractArray{<:Union{Missing, Number}}
        return (map(identity, itr),) # Transposed columns can't hold tuples
    elseif itr isa AbstractMatrix && !isconcretetype(eltype(itr))
        itr = map(identity, itr) # Read once; before Julia 1.11, the type of an adjoint can stay `Any`
        !isempty(itr) && all(x -> x isa Union{Missing, Number}, itr) && return (itr,)
    end
    if itr isa PlainRows && isconcretetype(eltype(itr))
        E = fieldtype(eltype(itr), 1)
        (L === All || E <: L || !(E <: AbstractArray)) && return columns(itr)
    end
    itr isa Union{Tuple, NamedTuple, AbstractSet, AbstractDict} && (itr = collect(itr)) # `map` gives no array for these
    calls = map(itr) do args # Read once: an iterator can be stateful
        t = rowtuple(args, length(itrs))
        isleaf(L, t) && return t
        nested = expand(f, L, t)
        first(nested) isa L && throw(ArgumentError("Leaf type $L matches the arrays made by the expansion"))
        return nested
    end
    if isempty(calls) && !isconcretetype(eltype(calls)) && eltype(itr) <: Tuple # Often more precise
        return unzip(similar(calls, eltype(itr)), itrs)
    end
    return unzip(calls, itrs)
end
expand(C::Chart, itrs) = hasexpansion(C) ? expand(expansion(C), leaf(C), itrs) : itrs

isleaf(::Type{All}, args::Tuple) = true
isleaf(::Type{L}, args::Tuple) where {L} = !(first(args) isa AbstractArray) || first(args) isa L

nth(::Val{i}) where {i} = x -> x[i]
columns(calls, n::Val) = ntuple(i -> map(nth(Val(i)), calls), n)
unzip(calls::AbstractArray{<:NTuple{N, Any}}, itrs) where {N} = columns(calls, Val(N))
unzip(calls::AbstractArray{Union{}}, itrs) = columns(calls, Val(length(itrs)))
function unzip(calls::AbstractArray, itrs) # The type doesn't tell the number of arguments
    isempty(calls) && return columns(calls, Val(length(itrs)))
    throw(ArgumentError("An expansion must give the same number of arguments for every call"))
end

rowtuple(row::Tuple, n) = row
function rowtuple(row, n)
    if row isa AbstractDict && all(k -> k isa Integer, keys(row))
        return Tuple(row[k] for k in sort!(collect(keys(row))))
    elseif !applicable(iterate, row) && applicable(getindex, row, 1)
        return ntuple(i -> row[i], applicable(length, row) ? length(row) : n)
    end
    return Tuple(row)
end

# Fill concrete columns in one pass, without a table of tuples. Other arrays may carry axes.
const PlainInputs = Tuple{Vararg{Union{Array, UnitRange, Base.OneTo, StepRange, Base.StepRangeLen, LinRange}}}
const PlainRows = Union{Iterators.ProductIterator{<:PlainInputs}, Iterators.Zip{<:PlainInputs}}
function columns(rows::PlainRows)
    shape = Base.IteratorSize(rows) isa Base.HasShape ? size(rows) : (length(rows),)
    cols = map(T -> Array{T}(undef, shape), fieldtypes(eltype(rows)))
    for (j, row) in enumerate(rows)
        map((col, v) -> (col[j] = v), cols, row)
    end
    return cols
end
