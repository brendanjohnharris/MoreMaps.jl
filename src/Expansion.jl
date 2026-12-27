"""
    expand(f, L, itrs)

Combine the inputs `itrs` with the expansion `f`, and return one array for each argument of the
mapped function. Each element of `f(itrs...)` holds the arguments of one call. If the first of
them is an array, but not a leaf of type `L`, they are expanded in turn.
"""
function expand(f::Function, ::Type{L}, itrs::Tuple) where {L}
    itr = f(itrs...)
    itr isa AbstractArray{<:Number} && return (map(identity, itr),) # `transpose` can't hold tuples
    itr isa Union{Tuple, NamedTuple, AbstractSet, AbstractDict} && (itr = collect(itr)) # `map` gives no array for these
    calls = map(itr) do args # Read once: an iterator can be stateful
        t = Tuple(args)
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
