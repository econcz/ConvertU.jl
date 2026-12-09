# the keys of every dictionary in `x` as strings (`string(k)`, e.g.,
# "regex" for :regex), so that the checks, the conversion, and the writer
# see the same keys: dictionaries are searched for through dictionaries,
# arrays, sets, tuples, and named tuples. A dictionary whose keys change, or
# from which such a dictionary can be reached, is replaced by a
# `JSON.Object` with its keys and values in the same order, and a container
# from which one can be reached is copied; a container from which none can
# be reached is kept as it is (so is `x` if it needs no change), and `x` is
# never changed. A mutable copy is registered before its contents are
# converted, so a container that contains itself (directly or through
# others) gives a copy that contains the copy. Two keys
# of one dictionary that give the same string (e.g., :x and "x", or "x"
# given twice to a `Base.ImmutableDict` or a `JSON.Object`) throw a
# `ConvertUError`. The fields of structs are not searched: a dictionary
# reached only through a field of a struct keeps its keys, and a reference
# through such a field keeps its original target
const _Container = Union{AbstractDict, AbstractArray, AbstractSet, Tuple,
                         NamedTuple}
function _strkeys(x)
    x isa _Container || return x
    redo, read = _tochange(x)
    isempty(redo) && return x                          # nothing to change
    return _strkeys(x, redo, IdDict{Any, Any}(), read)
end

# the types of values that hold no dictionary: numbers, strings, characters,
# symbols, `nothing`, `missing`, and tuples and named tuples of them (an
# array of another bits type can hold one, e.g., of a user-defined
# `AbstractDict`)
const _NoDict = Union{Number, AbstractString, AbstractChar, Symbol, Nothing,
                      Missing}
_nodict(T::Type) = T <: _NoDict ||
    (isconcretetype(T) && (T <: Tuple || T <: NamedTuple) &&
     all(_nodict, fieldtypes(T)))

# the containers that hold their elements, so that reading them again gives
# the same objects; any other container (e.g., an `AbstractVector` whose
# `getindex` builds a new dictionary on every call) is read once, by
# `_read!()` in `_tochange()`, and `_strkeys()` copies that reading, so that
# the dictionaries found to change are the ones copied
const _Stored = Union{Array, Dict, JSON.Object, Base.ImmutableDict, Set,
                      Base.IdSet, Tuple, NamedTuple}

# the elements of the container `c`, the pairs of a dictionary (`c` itself
# if it is `_Stored`, else its reading, memoized in `read`)
_read!(read, c) = c isa _Stored ? c :
    get!(() -> c isa AbstractDict ? collect(Pair{Any, Any}, c) :
               collect(Any, c), read, c)

# the values of a container (an array of a type in `_nodict()` is skipped;
# #undef elements of an `Array` are skipped)
function _contents(x, read)
    x isa AbstractArray && _nodict(eltype(x)) && return ()
    x isa Array && return (x[i] for i in eachindex(x) if isassigned(x, i))
    r = _read!(read, x)
    return x isa AbstractDict ? (last(p) for p in r) : r
end

# whether two keys of the pairs `ps` of a dictionary are equal: possible in a
# dictionary type that keeps a key given twice (e.g., `Base.ImmutableDict`,
# or a `JSON.Object` made with its constructor of pairs, which keeps them;
# the reader of JSON.jl keeps the last value of a repeated key); a `Dict`
# has unique keys
_dupkeys(c, ps) = !(c isa Dict) && !allunique(Any[k for (k, _) in ps])

# the containers in `x` that `_strkeys()` replaces: the dictionaries with a
# key that is not a `String` or with two equal keys (`_dupkeys()`), and every
# container from which one of them can be reached; and the readings of the
# containers that are not `_Stored`. Every container in `x` is visited once
# (with a stack, not recursion), with the containers that hold it; then the
# dictionaries to change are followed back to all the containers that hold
# them
function _tochange(x)
    holders, redo = IdDict{Any, Vector{Any}}(x => Any[]), Base.IdSet{Any}()
    read = IdDict{Any, Any}()
    stack = Any[x]
    while !isempty(stack)
        c = pop!(stack)
        if c isa AbstractDict
            ps = _read!(read, c)
            (any(((k, _),) -> !(k isa String), ps) || _dupkeys(c, ps)) &&
                push!(redo, c)
        end
        _children!(stack, holders, c, _contents(c, read))
    end
    stack = collect(Any, redo)
    while !isempty(stack)
        for h in holders[pop!(stack)]
            h in redo && continue
            push!(redo, h)
            push!(stack, h)
        end
    end
    return redo, read
end

# Iterate with the concrete type of the reading, including for a wide array
# reached through a heterogeneous stack.
function _children!(stack, holders, c, contents)
    for v in contents
        v isa _Container || continue
        if haskey(holders, v)
            push!(holders[v], c)
        else
            holders[v] = Any[c]
            push!(stack, v)
        end
    end
end

# the copy of `x` with its keys as strings, if `x` is in `redo` (memoized in
# `copies`, where a mutable copy is registered before it is filled);
# otherwise `x`. A container that is not `_Stored` is copied from its
# reading in `read`. Each frame iterates in source order until it needs the
# copy of a child, then resumes at the saved key and iterator state. This
# avoids recursive descent and temporary index/value arrays for stored
# arrays. Julia's identity operations can still recurse on immutable values.
mutable struct _Frame{X, Y, I}
    x::X                       # the container copied
    out::Y                     # destination, or member buffer for set/tuple
    items::I                   # assigned indices, or (key/index, value)
    key::Any                   # where the child copy goes
    state::Any                 # where to resume after copying the child
end

function _strkeys(x, redo, copies, read)
    (x isa _Container && x in redo) || return x
    haskey(copies, x) && return copies[x]
    stack = _Frame[]
    f = _frame(x, copies, read)
    child = _advance!(f, redo, copies)
    while true
        if child === nothing
            v = _finish!(f, copies)
            isempty(stack) && return v
            f = pop!(stack)
            child = _resume!(f, v, redo, copies)
        else
            push!(stack, f)
            f = _frame(child, copies, read)
            child = _advance!(f, redo, copies)
        end
    end
end

# a frame for copying the container `x`: a dictionary is checked for two
# keys that give the same string (in linear time, before anything is
# copied), and a mutable copy is registered in `copies` before it is filled
function _frame(x, copies, read)
    if x isa AbstractDict
        ps = _read!(read, x)
        y = copies[x] = JSON.Object{String, Any}()
        return _Frame(x, y, _keypairs(ps), nothing, nothing)
    elseif x isa Array
        y = copies[x] = similar(x, Any)
        items = (i for i in eachindex(x) if isassigned(x, i))
        return _Frame(x, y, items, nothing, nothing)
    elseif x isa AbstractArray
        y = copies[x] = similar(x, Any)
        items = zip(eachindex(y), _read!(read, x))
        return _Frame(x, y, items, nothing, nothing)
    else                                               # a set or tuple
        if x isa AbstractSet
            copies[x] = x isa Base.IdSet ? Base.IdSet{Any}() : Set{Any}()
        end
        r = _read!(read, x)
        return _Frame(x, Vector{Any}(undef, length(r)), enumerate(r),
                      nothing, nothing)
    end
end

# String-only and Symbol-only Dict keys are unique after string conversion.
# Otherwise check every key before descending into any value.
_keypairs(ps::Dict{String}) = ps
_keypairs(ps::Dict{Symbol}) = ((string(k), v) for (k, v) in ps)
function _keypairs(ps)
    seen = Set{String}()
    items = Pair{String, Any}[]
    for (k, v) in ps
        s = k isa String ? k : string(k)
        s in seen &&
            throw(ConvertUError("the key `$s` appears twice in one object"))
        push!(seen, s)
        push!(items, s => v)
    end
    return items
end

_keyvalue(f::_Frame, pair) = pair
_keyvalue(f::_Frame{<:Array}, i) = (i, f.x[i])

function _advance!(f::_Frame, redo, copies, item = iterate(f.items))
    while item !== nothing
        entry, state = item
        k, v = _keyvalue(f, entry)
        if v isa _Container && v in redo
            if !haskey(copies, v)
                f.key, f.state = k, state
                return v
            end
            v = copies[v]
        end
        f.out[k] = v
        item = iterate(f.items, state)
    end
    return nothing
end

function _resume!(f::_Frame, child, redo, copies)
    f.out[f.key] = child
    return _advance!(f, redo, copies, iterate(f.items, f.state))
end

const _IDCOLLISION = "distinct IdSet members become identical " *
                     "after key conversion"

# Delay hashing set members until their copies are filled. Preserve a named
# tuple's declared field types wherever possible: erasing `Any`, for example,
# can turn two distinct IdSet members sharing a dictionary into one.
function _finish!(f::_Frame, copies)
    x = f.x
    if x isa AbstractSet
        y = copies[x]
        for v in f.out
            push!(y, v)
        end
        x isa Base.IdSet && length(y) != length(x) &&
            throw(ConvertUError(_IDCOLLISION))
        return y
    elseif x isa NamedTuple
        t = Tuple(f.out)
        types = map(fieldtypes(typeof(x)), t) do T, v
            v isa T ? T : typeof(v)
        end
        return copies[x] = NamedTuple{keys(x), Tuple{types...}}(t)
    elseif x isa Tuple
        return copies[x] = Tuple(f.out)
    end
    return f.out
end

# a JSON object: an `AbstractDict` with string keys (a `JSON.Object` when read
# from a file, or a `Dict` or `JSON.Object` supplied by the user, whose keys
# `_strkeys()` has made strings)
_isobject(d) = d isa AbstractDict
_get(d, k)   = _isobject(d) ? get(d, k, nothing) : nothing
_has(d, k)   = _isobject(d) && haskey(d, k)

_ismeta(d)   = _has(d, "metadata") || _has(d, "sources")
_hasregex(d) = (r = _get(d, "regex"); r isa AbstractString && !isempty(r))

# `sources`: a non-empty vector of strings (a single string is accepted)
function _sources(src)
    src isa AbstractString && return String[src]
    src isa AbstractVector && !isempty(src) &&
        all(s -> s isa AbstractString, src) && return String.(src)
    return nothing
end

# split a classification into (records, metadata, sources) with the rules of
# `check_classification()`, which uses it, as does `cconv()` for `data`; the
# checks, their order, and their messages are those of pyconvertu,
# rconvertu, and mconvertu, with Julia's type names. The first failed check
# throws a `ConvertUError`. The keys of the dictionaries in `x` are strings
# (`x` has passed `_strkeys()`) and are looked up exactly, and a key whose
# value is `nothing` is present (its value then fails a type check). Elements
# of a vector that are not dictionaries pass as records (`cconv()` ignores
# them and leaves them out of a written file). A record cannot have a
# `metadata` or `sources` key: in the vector shape, such an element is the
# `metadata` or `sources` entry, so the check can fail only for the records
# of a dictionary, which would turn into entries in the written file
function _parse(x)
    if _isobject(x)                                    # shape B: named keys
        all(k -> haskey(x, k), ("records", "metadata", "sources")) ||
            throw(ConvertUError("a dictionary `data` needs the keys " *
                                "`records`, `metadata`, and `sources`"))
        md, src, records = x["metadata"], x["sources"], x["records"]
    elseif x isa AbstractVector                        # shape A: wrappers
        i_meta = findall(d -> _has(d, "metadata"), x)
        i_src  = findall(d -> _has(d, "sources"),  x)
        length(i_meta) == 1 || throw(ConvertUError("exactly one `metadata`"))
        length(i_src)  == 1 || throw(ConvertUError("exactly one `sources`"))
        md      = x[only(i_meta)]["metadata"]
        src     = x[only(i_src)]["sources"]
        records = x[setdiff(eachindex(x), (only(i_meta), only(i_src)))]
    else
        throw(ConvertUError("`data` must be a vector or a dictionary"))
    end
    # type checks (no enforced keys)
    (_isobject(md) && !isempty(md)) ||
        throw(ConvertUError("`metadata` must be a non-empty dictionary"))
    _sources(src) === nothing &&
        throw(ConvertUError("`sources` must be a non-empty vector of strings"))
    (records isa AbstractVector && !isempty(records)) ||
        throw(ConvertUError("need at least one record"))
    any(_ismeta, records) &&
        throw(ConvertUError("a record cannot have a `metadata` or " *
                            "`sources` key"))
    any(_hasregex, records) ||
        throw(ConvertUError("at least one record needs non-empty `regex`"))
    return records, md, src
end

"""
    check_classification(x) -> true

Validate a classification, e.g., one read with `JSON.parsefile()`, as
`check_classification()` does in pyconvertu, rconvertu, and mconvertu. Two
shapes are accepted:

- a vector of records with one `metadata` and one `sources` entry (the
  layout of a classification file, such as the bundled
  `classification.json`);
- a dictionary with the keys `records`, `metadata`, and `sources`.

`metadata` must be a non-empty dictionary, `sources` a non-empty vector of
strings (or a single string), `records` a non-empty vector, no record may
have a `metadata` or `sources` key (in the vector, an element with such a
key is the `metadata` or `sources` entry, so the rule concerns the records
of a dictionary), and at least one record must have a non-empty `regex`; no
other keys are enforced, and elements that are not dictionaries are allowed
([`cconv`](@ref) ignores them and leaves them out of a written file). The
same rules, with the same messages, apply to `data` in [`cconv`](@ref).

Before the checks, the keys of every dictionary in `x` (a dictionary `x`
itself, the records, the `metadata` and `sources` entries, and the
dictionaries nested in them) are converted to strings with `string(k)`, as
`cconv()` converts them in `data`: `Dict(:regex => "a", :x => "A")` is the
record `Dict("regex" => "a", "x" => "A")`, and `Dict(:metadata => md)` is a
`metadata` entry in a vector and a record with a `metadata` key (an error)
in the `records` of a dictionary. The keys are converted in a copy, and `x`
is not changed: a dictionary that contains itself (directly or through
other containers) is copied once, and the copy contains the copy.

# Returns

`true` if `x` is valid; otherwise a [`ConvertUError`](@ref) is thrown, whose
message names the first failed check, in this order:

1. Key conversion fails in traversal order: "the key `<key>` appears twice
   in one object" (e.g., `:x` and `"x"`), or "distinct IdSet members become
   identical after key conversion" (two members would merge);
2. "`data` must be a vector or a dictionary";
3. "a dictionary `data` needs the keys `records`, `metadata`, and
   `sources`" (the keys are looked up exactly, after their conversion to
   strings; a key whose value is `nothing` is present and fails a later
   check);
4. "exactly one `metadata`" (a vector);
5. "exactly one `sources`" (a vector);
6. "`metadata` must be a non-empty dictionary";
7. "`sources` must be a non-empty vector of strings";
8. "need at least one record";
9. "a record cannot have a `metadata` or `sources` key" (a dictionary);
10. "at least one record needs non-empty `regex`".

# Examples
```julia
using ConvertU, JSON
cls = JSON.parsefile(ConvertU.default_json())   # the bundled classification
println(check_classification(cls))               # true
try
    check_classification(cls[1:end-1])           # without `sources`
catch e
    e isa ConvertUError || rethrow()
    println(e.message)                           # exactly one `sources`
end
```
"""
function check_classification(x)
    _parse(_strkeys(x))
    return true
end
