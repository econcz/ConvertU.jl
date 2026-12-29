################################################################################
# The clean copy of an input
################################################################################
# code points removed from both ends of an input before matching: the
# characters Python's str.strip() removes (str.isspace()), as in Stata's
# pyconvertu and cconv: U+0009-U+000D, U+001C-U+0020, U+0085, U+00A0, U+1680,
# U+2000-U+200A, U+2028, U+2029, U+202F, U+205F, and U+3000 (Base.isspace()
# lacks U+001C-U+001F, U+2028, and U+2029)
const _SPACE = Set{Char}(Char.([0x09:0x0d; 0x1c:0x20; 0x85; 0xa0; 0x1680;
                                0x2000:0x200a; 0x2028; 0x2029; 0x202f;
                                0x205f; 0x3000]))
_isspace(c::AbstractChar) = c in _SPACE

# the copy of an input that is matched: Unicode NFC (e + U+0301 as U+00E9)
# without outer whitespace; `nothing` for a string that is not valid UTF-8
# (never matched)
function _clean(s::AbstractString)
    isvalid(s) || return nothing
    return String(strip(_isspace, Unicode.normalize(String(s), :NFC)))
end

################################################################################
# Classification files (the messages of pyconvertu)
################################################################################
"""
    ConvertU.default_json() -> String

Return the path of the bundled `classification.json`: the ISO 3166-1 list of
countries and territories (250 records), the default classification of all
versions (pyconvertu, rconvertu, mconvertu, and Stata's `pyconvertu` and
`cconv`). Five ancillary classifications are in its folder. Not exported.
"""
default_json() = joinpath(pkgdir(@__MODULE__), "data", "classification.json")

# read a classification file, which must be UTF-8 text with a JSON array; a
# file that is not valid UTF-8 is rejected before it is parsed, so no string
# that is not valid UTF-8 is returned or matched. The text is parsed as one
# JSON value whatever the extension of the file (`JSON.parsefile()` would
# read a `.jsonl` or `.ndjson` file as JSON Lines)
function _read_json(json_file::AbstractString)
    isfile(json_file) ||
        throw(ConvertUError("Classification file not found: $json_file"))
    txt = try
        read(json_file, String)
    catch e
        throw(ConvertUError("Unable to read $json_file: " *
                            sprint(showerror, e)))
    end
    isvalid(String, txt) ||
        throw(ConvertUError("Invalid JSON in $json_file: not valid UTF-8"))
    data = try
        JSON.parse(txt)
    catch e
        throw(ConvertUError("Invalid JSON in $json_file: " *
                            sprint(showerror, e)))
    end
    data isa AbstractVector ||
        throw(ConvertUError("Mapping JSON must be a list of objects"))
    return data
end

# `data` of `cconv()`, checked by `_parse()`, in the layout of a
# classification file: a dictionary as its records followed by the
# `metadata` and `sources` entries, and a `sources` string as a vector of one
# string (a `Vector{Any}`, as `JSON.parse()` reads `"sources": ["src"]`),
# which `info` returns and the writer writes
function _layout(data, records, md, src)
    aslist(s) = s isa AbstractString ? Any[s] : s
    _isobject(data) &&                                 # shape B -> shape A
        return vcat(Any[r for r in records],
                    Any[JSON.Object{String, Any}("metadata" => md),
                        JSON.Object{String, Any}("sources"  => aslist(src))])
    src isa AbstractString || return data
    out = Any[]
    for d in data
        if _has(d, "sources")                          # the `sources` entry
            o = JSON.Object{String, Any}()
            for (k, v) in d
                o[string(k)] = k == "sources" ? aslist(v) : v
            end
            d = o
        end
        push!(out, d)
    end
    return out
end

# the values that JSON lacks, which the writer refuses: a complex number
# (JSON.jl would write it as an object of its parts, "re" and "im"), a NaN or
# an infinite number, and a value that contains itself (JSON.jl would write
# the inner reference as `null`)
const _COMPLEX   = "complex numbers are not valid JSON"
const _NONFINITE = "NaN and Infinity are not valid JSON"
const _CIRCULAR  = "circular references are not valid JSON"

# the values that the search below does not look into: numbers (a complex
# number is checked before), strings, characters, symbols, `nothing`,
# `missing`, patterns, types, modules, and functions (JSON.jl writes none of
# them as an object of its fields)
const _Leaf = Union{Number, AbstractString, AbstractChar, Symbol, Nothing,
                    Missing, Regex, Type, Module, Function}

# a mark on the stack of `_scan()`: the search of the value `x` ends
struct _Leave
    x::Any
end

# search `x` for the values that the writer refuses, where JSON.jl writes
# them: the values of dictionaries, the elements of arrays, sets, tuples, and
# named tuples, and the fields of other composite values (structs, which
# JSON.jl writes as objects of their fields), at any depth. Returns whether a
# complex number was found (the search then stops, as its message wins),
# whether a NaN or an infinite number was found, and whether a value that is
# searched (e.g., a dictionary, an array, a view of an array, or a struct) is
# reached again from within itself (a circular reference; an immutable value
# can be, e.g., a view of a vector that holds the view, or a collection
# whose iteration computes the collection itself). Each such value is
# searched once, with an explicit stack and identity tables; a tuple, a
# named tuple, or a struct that is a bits value (it holds no reference, and
# its fields are read, not computed) is searched each time it is met, which
# keeps arrays of, e.g., tuples of numbers cheap
function _scan(x)
    nonfinite = circular = false
    stack, inside, done = Any[x], Base.IdSet{Any}(), Base.IdSet{Any}()
    while !isempty(stack)
        v = pop!(stack)
        if v isa _Leave                                # searched
            delete!(inside, v.x)
            push!(done, v.x)
            continue
        end
        v isa Complex && return true, nonfinite, circular
        v isa AbstractFloat && !isfinite(v) && (nonfinite = true)
        v isa _Leaf && continue
        if !isbits(v) || v isa Union{AbstractArray, AbstractDict, AbstractSet}
            v in inside && (circular = true; continue)  # within itself
            v in done && continue                       # met before
            push!(inside, v)
            push!(stack, _Leave(v))
        end
        if v isa AbstractDict
            for w in values(v)
                push!(stack, w)
            end
        elseif v isa Array                             # #undef is skipped
            for i in eachindex(v)
                isassigned(v, i) && push!(stack, v[i])
            end
        elseif v isa Union{AbstractArray, AbstractSet, Tuple, NamedTuple}
            for w in v
                push!(stack, w)
            end
        elseif isstructtype(typeof(v))                 # the fields
            for i in 1:nfields(v)
                isdefined(v, i) && push!(stack, getfield(v, i))
            end
        end
    end
    return false, nonfinite, circular
end

# the style of JSON.jl for the writer: a complex number that `_scan()` does
# not reach (e.g., one made by a `JSON.lower` method of the user) throws
# `_ComplexValue()` instead of being written as an object
struct _WriteStyle <: JSON.JSONStyle end
struct _ComplexValue <: Exception end
JSON.lower(::_WriteStyle, ::Complex) = throw(_ComplexValue())

# write data as Python's json.dump(data, f, ensure_ascii=False, indent=2)
# does (UTF-8, quotes and backslashes escaped, no final newline), with the
# keys in the order of each dictionary; elements that are not dictionaries
# are left out. The whole JSON text is built first, so a value that cannot
# be written fails before anything is written: a complex number anywhere,
# also in a field of a struct (also one with a NaN part, and also when a NaN
# comes before it: this message wins), a NaN or an infinite number anywhere,
# a value that contains itself, or a string that is not valid UTF-8. The text
# is then written by `_save()`, which leaves the destination unchanged if it
# fails
function _write_json(data, json_file::AbstractString)
    out = Any[d for d in data if _isobject(d)]
    fail(why) = throw(ConvertUError("Unable to write to $json_file: $why"))
    cx, nonfinite, circular = try
        _scan(out)
    catch e                                            # e.g., an #undef in
        fail(sprint(showerror, e))                     # an array that is not
    end                                                # an `Array`
    cx        && fail(_COMPLEX)
    nonfinite && fail(_NONFINITE)
    circular  && fail(_CIRCULAR)
    txt = try
        JSON.json(out; pretty = 2, style = _WriteStyle())
    catch e
        # a complex number, or the error of JSON.jl for a NaN or an infinite
        # number, that `_scan()` does not reach (e.g., one made by a
        # `JSON.lower` method of the user)
        e isa _ComplexValue && fail(_COMPLEX)
        e isa ArgumentError && occursin(r"^-?(NaN|Inf) not allowed", e.msg) &&
            fail(_NONFINITE)
        fail(sprint(showerror, e))
    end
    isvalid(String, txt) || fail("a string is not valid UTF-8")
    _save(txt, json_file, fail)
    return json_file
end

# the folders of devices, whose files are written directly (a test hook can
# replace them)
const _DEVICE_FOLDERS = Ref{Any}(("/dev", "/proc"))

# whether the folder that holds `path` is a folder of devices or in one: its
# real path (links and `..` resolved) is /dev or /proc or starts with /dev/
# or /proc/ (a folder that does not exist is not)
function _indevices(path::AbstractString)
    dir = dirname(path)
    real = try
        realpath(isempty(dir) ? "." : dir)
    catch
        return false
    end
    return any(d -> real == d || startswith(real, d * "/"), _DEVICE_FOLDERS[])
end

# the path that `path` writes to, and whether it is written directly:
# `path`, or, if it is a symbolic link, the file that the link (or a chain of
# up to 40 links) points to, which need not exist. A link is followed one hop
# at a time by its text: an absolute text replaces the path, and a relative
# one is joined to the folder of the link as text, without resolving `..` or
# dropping a final `/`, so the system decides (e.g., `absent/../victim`
# cannot be written when `absent` does not exist, and `victim/` cannot be
# written when `victim` is a file). A path in a folder of devices (the path
# given or one reached through a link, e.g., /dev/stdout, /dev/fd/1, or
# /proc/self/fd/1) is not followed further and is written directly: on
# Linux, /proc/self/fd/1 is a link to `pipe:[N]` or to the file that the
# standard output was redirected to, which must not be replaced, and on
# macOS, /dev/fd/1 is no link but can look like a regular file. `/dev/../x`
# is in the folder `/dev/..`, i.e., `/`
function _target(path::AbstractString)
    for hop in 0:40
        _indevices(path) && return path, true
        islink(path) || return path, false
        hop == 40 && break
        link = readlink(path)
        path = isabspath(link) ? link : joinpath(dirname(path), link)
    end
    error("Too many levels of symbolic links")
end

# rename(2), which replaces the destination in one step and never removes
# it: `Base.rename()` since Julia 1.12, and its call of libuv before (where
# `Base.Filesystem.rename()` copied the file if renaming failed). Not
# `mv(...; force = true)`, which removes the destination if renaming fails
# (before Julia 1.12, already before renaming)
@static if VERSION >= v"1.12"
    _rename(src, dst) = Base.rename(src, dst)
else
    _rename(src, dst) =
        Base.uv_error("rename", ccall(:jl_fs_rename, Int32,
                                      (Cstring, Cstring), src, dst))
end

# a test hook: a function called with the path of the temporary file after
# it was written and closed, before it is given the permission bits of an
# existing destination and renamed over it (the tests make it throw, or
# check its mode)
const _BEFORE_RENAME = Ref{Any}(nothing)

# a new, empty temporary file for the destination `name` in the folder
# `dir`, `.<name>.<random>.tmp` with at most the first 50 characters of the
# name (so a name of up to 255 bytes leaves a valid name), created
# exclusively (so never an existing file or link) with the permissions
# `perm` less the umask; returns its path and the open
# `Base.Filesystem.File`
function _tempfile(dir::AbstractString, name::AbstractString, perm::Integer)
    flags = Base.Filesystem.JL_O_WRONLY | Base.Filesystem.JL_O_CREAT |
            Base.Filesystem.JL_O_EXCL
    stem = first(name, 50)                             # whole characters
    for _ in 1:100
        tmp = joinpath(dir, ".$stem.$(string(Libc.rand(); base = 36)).tmp")
        try
            return tmp, Base.Filesystem.open(tmp, flags, perm)
        catch e
            e isa Base.IOError || rethrow()
            e.code == Base.UV_EEXIST && continue
            error("cannot create a temporary file in its folder: " *
                  "$(Base.struverror(e.code)) ($(Base.uverrorname(e.code)))")
        end
    end
    error("cannot create a temporary file in its folder")
end

# write all of `txt` to the file `f`: libuv reports a failed write only when
# nothing was written, so a write that stopped early (e.g., at a full disk or
# a file size limit) is found from the position in the file and repeated for
# the rest, which then reports the error
function _write_all(f, txt::String)
    n, m = 0, sizeof(txt)
    while n < m
        GC.@preserve txt unsafe_write(f, pointer(txt) + n, UInt(m - n))
        k = position(f)
        k > n || error("the file could not be written")
        n = k
    end
end

# write all of `txt` directly to a path in a folder of devices (e.g.,
# /dev/null or /dev/stdout, also when the standard output is redirected to
# a file) or to a named pipe, which must not be replaced by a renamed file:
# opened, written, flushed, and closed, where a short write is an error
# (with the reason in `errno`, if any)
function _write_direct(dest::AbstractString, txt::String)
    io = open(dest, "w")
    try
        n = write(io, txt)
        if n != sizeof(txt)
            err = Libc.errno()
            err == 0 || throw(SystemError("write", err))
            error("only $n of $(sizeof(txt)) bytes were written")
        end
        flush(io)
    catch e
        try close(io) catch end
        throw(e)
    end
    close(io)
end

# write the text `txt` to `path` safely: to a new temporary file in the
# folder of the destination (for a symbolic link, of the file it points to,
# which is replaced, while the link stays a link), which is then renamed over
# it. When an existing destination is replaced, the temporary file is
# created owner-only (0o600 less the umask) and gets the permission bits of
# the destination only after it was written and closed, so the new text is
# never readable by more users than the final file; for a new destination,
# it has the permissions of any new file (0o666 less the umask). An existing
# destination that cannot be written to (e.g., mode 444, or a folder) is
# refused as before, as renaming would bypass its permissions. Any error in
# writing, closing, or renaming throws with `fail`, after the temporary file
# is removed, and leaves the destination as it was (or absent). A path in a
# folder of devices (see `_target()`, e.g., /dev/stdout, also when the
# standard output is redirected to a file), and a destination that exists
# after links are followed and is neither a regular file nor a folder (a
# named pipe anywhere), are written directly by `_write_direct()`, without
# a temporary file
function _save(txt::String, path::AbstractString, fail)
    dest, mode, direct = try
        d, indevices = _target(path)
        if indevices || (ispath(d) && !isfile(d) && !isdir(d))  # or a pipe
            d, nothing, true
        elseif ispath(d)
            close(open(d, "a"))                        # writable, no folder
            d, filemode(d) & 0o7777, false
        else
            d, nothing, false
        end
    catch e
        fail(sprint(showerror, e))
    end
    if direct
        try
            _write_direct(dest, txt)
        catch e
            fail(sprint(showerror, e))
        end
        return nothing
    end
    tmp = nothing
    try
        tmp, f = _tempfile(dirname(dest), basename(dest),
                           mode === nothing ? 0o666 : 0o600)
        try
            _write_all(f, txt)
        catch e
            try close(f) catch end
            throw(e)
        end
        close(f)
        _BEFORE_RENAME[] === nothing || _BEFORE_RENAME[](tmp)
        mode === nothing || chmod(tmp, mode)           # written and closed
        _rename(tmp, dest)
    catch e
        tmp === nothing || try rm(tmp; force = true) catch end
        fail(sprint(showerror, e))
    end
    return nothing
end

################################################################################
# Patterns: named characters and the limits of PCRE
################################################################################
# the character names of `\N{NAME}`: data/unicode_names.txt, the table of
# mconvertu (the Unicode 16.0.0 names of Latin, Greek, and Cyrillic letters,
# punctuation, and currency and letterlike symbols, all below U+FFFF), read
# when the package is precompiled; upper-cased name => code point
const _NAMES_FILE = joinpath(dirname(@__DIR__), "data", "unicode_names.txt")
include_dependency(_NAMES_FILE)
const _NAMES = let d = Dict{String, UInt16}()
    for l in eachline(_NAMES_FILE)
        m = match(r"^([0-9A-F]+)\t(.+)$", l)
        m === nothing || (d[uppercase(m[2])] = parse(UInt16, m[1]; base = 16))
    end
    d
end

# the pattern with every named character `\N{NAME}` of Python's `re`, which
# PCRE lacks, written as `\uHHHH` (Julia compiles with PCRE2_ALT_BSUX, where
# `\uHHHH` is a code point and `\x{...}` is not); the name is looked up
# case-insensitively after trimming, as in mconvertu. `nothing` (the pattern
# is invalid, as in Python) for an unknown name or a `\N` without `{NAME}`.
# An escaped backslash is kept as it is: `\\N{...}` is a backslash followed
# by the text `N{...}`
function _named(p::AbstractString)
    occursin("\\N", p) || return p
    io, i, n = IOBuffer(), firstindex(p), ncodeunits(p)
    while i <= n
        c, j = p[i], nextind(p, i)
        if c == '\\' && j <= n                         # an escape: two chars
            d, k = p[j], nextind(p, j)
            if d == 'N'
                (k <= n && p[k] == '{') || return nothing
                e = findnext(==('}'), p, k)
                e === nothing && return nothing
                name = strip(SubString(p, nextind(p, k), prevind(p, e)))
                u = get(_NAMES, uppercase(name), nothing)
                u === nothing && return nothing
                print(io, "\\u", string(u; base = 16, pad = 4))
                i = nextind(p, e)
            else
                print(io, c, d)
                i = k
            end
        else
            print(io, c)
            i = j
        end
    end
    return String(take!(io))
end

# Python counts letters, numbers, and _ as word characters, but not a
# combining dot left after NFC. A boundary has a word on exactly one side.
const _WORD = raw"[\p{L}\p{N}_]"
const _OTHER = raw"[^\p{L}\p{N}_]"
const _EDGE = "(?(?<=$_WORD)(?!$_WORD)|(?=$_WORD))"
const _ALL_I = "[Iiİı]"

# Test the original class as a unit: an endpoint in a range must not be
# replaced by a class. A negated class that excludes one i excludes all.
function _class(x, fold)
    neg = startswith(x, "[^")
    if startswith(x, '[') && occursin(r"\\[wW]", x)
        other = false
        x = replace(x, r"\\." => function (e)
            e == raw"\W" && (other = true)
            return e == raw"\w" ? raw"\p{L}\p{N}_" : e
        end)
        if other
            x = neg ? "(?:(?=$_WORD)$x)" : "(?>$_OTHER|$x)"
        end
    end
    fold || return x
    re = Regex(x, "i")
    hits = count(s -> occursin(re, s), ("I", "i", "İ", "ı"))
    return hits == 0 || hits == 4 ? x :
           neg ? "(?:(?!$_ALL_I)$x)" : "(?>$_ALL_I|$x)"
end

# Read escapes, classes, and group headers whole, so that, e.g., the i in
# a group name is not a literal. Restore the case flag on leaving a group.
const _TOKEN = Regex(
    raw"(?s)\[\^?\]?(?:\\.|\[:[^]:]+:\]|[^]\\])*\]|" *
    raw"\\(?:Q.*?(?:\\E|$)|[pPgkN]\{[^}]*\}|[gk]<[^>]*>|" *
    raw"u[[:xdigit:]]{4}|x[[:xdigit:]]{2}|[0-7]{3}|[1-9][0-9]|.)|" *
    raw"\(\?(?:#(?:\\.|[^\\)])*\)|P=[^)]*\)|P?<\w+>|'\w+'|\(\w+\)|" *
    raw"[a-zA-Z-]+[:)])|[()#IiKkSs]|[^\x00-\x7f]")

# Discard verbose comments before interpreting group headers or names.
# Resume at the newline, even if a comment contains an unmatched bracket.
function _comments(p)
    occursin('#', p) || return p
    verbose = [false]
    io = IOBuffer()
    i = firstindex(p)
    while (m = findnext(_TOKEN, p, i)) !== nothing
        x = SubString(p, m)
        print(io, SubString(p, i, prevind(p, first(m))))
        i = nextind(p, last(m))
        if startswith(x, "(?#")
            print(io, "(?#)")   # a separator, with no names or flags
            continue
        elseif x == "#" && last(verbose)
            e = match(r"(?s)\G(?:\\.|[^\\\n])*", p, i)
            i += ncodeunits(e.match)
            continue
        elseif startswith(x, '(')
            if !endswith(x, ')') || startswith(x, "(?(")
                push!(verbose, last(verbose))
            end
            if occursin(r"^\(\?[a-zA-Z-]*x[a-zA-Z-]*[:)]$", x)
                verbose[end] = !occursin(r"-.*x", x)
            end
        elseif x == ")" && length(verbose) > 1
            pop!(verbose)
        end
        print(io, x)
    end
    print(io, SubString(p, i))
    return String(take!(io))
end

# For a Python backreference, I, i and İ agree, but ı is distinct. PCRE
# has the same relationship for K, k and the Kelvin sign. Swapping the two
# alphabets on a matching copy preserves the spelling for exact references
# and the ASCII pair for ASCII references, regardless of the capture mode.
# The simple lowercase forms of long s, final sigma, the micro sign, etc.
# are distinct in backreferences. Their substitutes are absent from NFC
# subjects but can still be literal characters in the original pattern.
# The long-s-t ligature is a letter. U+0345, unlike iota, is a nonword
# mark. Its NFC-excluded substitute U+0340 must keep that property for \b.
const _VARIANTS = "ſςµϐϑϕϖϰϱϵᲀᲁᲂᲃᲄᲅᲆᲇᲈẛﬅ"
const _FROM = "IiİKk\u0345" * _VARIANTS
const _INTO = "KkKIi\u0340" * join('\uf900' .+ (1:length(_VARIANTS)))
const _SPELLING = Dict(zip(_FROM, _INTO))
_recode(s) = map(c -> get(_SPELLING, c, c), s)
_ascii_lower(c) = 'A' <= c <= 'Z' ? c + 32 : c

function _ref_class(x, fold, ascii)
    # Test the original class, not a range with its endpoints moved.
    # NFC already changes any Kelvin sign in the input to K.
    re = Regex(ascii ? "(?ar)$x" : x, fold ? "i" : "")
    hits = filter(c -> occursin(re, string(c)), _FROM)
    other = "(?!(?-i:[$_INTO]))$x"
    isempty(hits) && return "(?:$other)"
    return "(?:(?-i:[$(_recode(hits))])|$other)"
end

# A numbered reference has at most two digits. \101 is the letter A,
# even in an ASCII scope that also contains a real reference.
const _REFERENCE = r"^(?:\\[1-9][0-9]?$|\(\?P=)"

# Same lexical units as the translator, plus the noncapturing group
# headers, repeats and ordinary scalars needed to measure every atom.
const _WIDTH_TOKEN = Regex(
    raw"(?s)\(\?(?:[>=!:]|<[=!])|" *
    raw"(?:\{(?:[0-9]+(?:,[0-9]*)?|,[0-9]*)\}|[*+?])[?+]?|" *
    _TOKEN.pattern * "|.")

# Saturate widths at 2 (also used for unknown). Keep the last atom
# separate because {0} removes only that atom, never the entire branch.
mutable struct _WidthFrame
    prefix::Int
    atom::Int
    branch::Int
    number::Int
    name::String
    assertion::Bool
    verbose::Bool
end
_branch(f) = min(2, f.prefix + f.atom)
_merge(a, b) = a < 0 || a == b ? b : 2

function _unit_refs(p)
    stack = [_WidthFrame(0, 0, -1, 0, "", false, false)]
    known = Dict{String,Int}()
    n = 0
    for m in eachmatch(_WIDTH_TOKEN, p)
        x = m.match
        f = last(stack)
        f.verbose && x in (" ", "\t", "\n", "\r", "\f", "\v") && continue
        startswith(x, "(?#") && continue
        if x == "|"
            f.branch = _merge(f.branch, _branch(f))
            f.prefix = f.atom = 0
            continue
        elseif occursin(_REFERENCE, x)
            a = get(known, x, 2)
        elseif startswith(x, '(')
            if !endswith(x, ')') || startswith(x, "(?(")
                capture = x == "(" || startswith(x, "(?P<")
                capture && (n += 1)
                name = startswith(x, "(?P<") ? String(chop(x; head=4)) : ""
                f = _WidthFrame(0, 0, -1, capture ? n : 0, name,
                                x in ("(?=", "(?!", "(?<=", "(?<!"), f.verbose)
                push!(stack, f)
            end
            if occursin(r"^\(\?[a-zA-Z-]*x[a-zA-Z-]*[:)]$", x)
                f.verbose = !occursin(r"-.*x", x)
            end
            continue
        elseif x == ")"
            length(stack) > 1 || return String[]
            pop!(stack)
            a = f.assertion ? 0 : _merge(f.branch, _branch(f))
            if f.number > 0
                known["\\$(f.number)"] = a
                isempty(f.name) || (known["(?P=$(f.name))"] = a)
            end
            f = last(stack)
        elseif occursin(r"^(?:[*+?]|\{[0-9,]+\})", x)
            if occursin(r"^\{(?:0+|0*,0+)\}", x)
                f.atom = 0
            elseif f.atom != 0 && !occursin(r"^\{0*1(?:,0*1)?\}", x)
                f.atom = 2
            end
            continue
        else
            a = x in ("^", "\$", "\\A", "\\b", "\\B", "\\Z") ? 0 : 1
        end
        f.prefix = _branch(f)
        f.atom = a
    end
    return [k for (k, width) in known if width == 1]
end

function _translate(p, refs, lower)
    fold = [true]
    ascii = [false]
    one = refs && !lower ? _unit_refs(p) : String[]
    return replace(p, _TOKEN => function (x)
        if lower && last(ascii) && occursin(_REFERENCE, x)
            return "(?-i:$x)"
        elseif refs && last(ascii) && x in one
            # PCRE's r still folds non-ASCII letters into one another.
            return "(?:(?=[\\x00-\\x7f])$x|(?-i:$x))"
        elseif startswith(x, '(')
            if !endswith(x, ')') || startswith(x, "(?(")
                push!(fold, last(fold))
                push!(ascii, last(ascii))
            end
            if occursin(r"^\(\?[a-zA-Z-]+[:)]$", x)
                occursin('i', x) && (fold[end] = !occursin(r"-.*i", x))
                occursin('a', x) && (ascii[end] = !occursin(r"-.*a", x))
                # PCRE's r also bars non-ASCII folds into [a-z].
                if occursin(r"^\(\?[imsx]*a[imsx]*(-[imsx]+)?[:)]$", x)
                    return replace(x, 'a' => "ar")
                end
            end
        elseif x == ")"
            length(fold) > 1 && pop!(fold)
            length(ascii) > 1 && pop!(ascii)
        elseif (refs || last(ascii)) &&
               (x in ("I", "i", "K", "k", "S", "s") || startswith(x, '[') ||
                occursin(r"^\\(?:[ux]|[0-7]{3})|[^\x00-\x7f]", x))
            y = x
            if last(ascii) && last(fold)
                # The exact branch must not reopen an excluded ASCII letter.
                y = "(?:(?=[\\x00-\\x7f])$x|(?![\\x00-\\x7f])(?-i:$x))"
            elseif !last(ascii)
                y = _class(x, last(fold))
            end
            return refs ? _ref_class(y, last(fold), last(ascii)) : y
        elseif x == raw"\B"
            # Python 3.12 requires text on one side of a nonboundary.
            edge = last(ascii) ? raw"\b" : _EDGE
            return "(?!\\A\\z)(?!$edge)"
        elseif last(ascii)
            return x
        elseif startswith(x, '[')
            return _class(x, last(fold))
        elseif last(fold) && x in ("I", "i", "İ", "ı")
            return _ALL_I
        elseif last(fold) && occursin(r"^\\(?:[ux]|[01][0-7]{2})", x)
            return _class(x, true)
        end
        return x == raw"\w" ? _WORD : x == raw"\W" ? _OTHER :
               x == raw"\b" ? _EDGE : x
    end)
end

# Check the original first: an expansion must not repair an invalid pattern.
# Keep a valid PCRE pattern if its translation cannot compile.
_compile(p::AbstractString) = first(_rule(p))

function _rule(p)
    q = _named(_comments(String(p)))
    q === nothing && return nothing, false, false
    re = try
        Regex(q, "i")
    catch
        return nothing, false, false
    end
    try
        # Classes, escaped characters and comments are opaque tokens.
        # Only a complete group header changes the matching mode.
        refs = ascii = exact = false
        for m in eachmatch(_TOKEN, q)
            x = m.match
            refs |= occursin(_REFERENCE, x)
            ascii |= occursin(r"^\(\?[imsx]*a[imsx]*(?:-[imsx]+)?[:)]$", x)
            exact |= occursin(r"^\(\?[a-zA-Z]*-[a-zA-Z]*i[a-zA-Z]*:$", x)
        end
        lower = refs && ascii && !exact
        t = _translate(q, refs, lower)
        return (t == q ? re : Regex(t, "i")), refs, lower
    catch e
        e isa ErrorException || rethrow()
    end
    return re, false, false
end

# an error of PCRE for a match that it could not finish within its limits:
# its match limit, in practice (e.g., catastrophic backtracking on a long
# input), or its depth limit, heap limit, or JIT stack
_islimit(e) = e isa ErrorException &&
              startswith(e.msg, "PCRE.exec error: ") &&
              any(s -> endswith(e.msg, s),
                  ("match limit exceeded", "depth limit exceeded",
                   "heap limit exceeded", "JIT stack limit reached"))

# the index of the first compiled pattern that matches `t` (0 if none) and
# whether PCRE could not finish matching `t` against a pattern, which is then
# treated as not matching it (one `try` per input, not per pattern)
function _first(compiled, t::AbstractString)
    k, cut = 1, false
    while true
        try
            while k <= length(compiled)
                x = compiled[k][4] ? map(_ascii_lower, t) : t
                compiled[k][3] && (x = _recode(x))
                occursin(compiled[k][1], x) && return k, cut
                k += 1
            end
            return 0, cut
        catch e
            _islimit(e) || rethrow()
            k, cut = k + 1, true
        end
    end
end

# the warning of `cconv()` for the inputs that PCRE could not finish
_limit_warning(n::Integer) =
    "PCRE could not finish matching $n input(s) against a pattern (match " *
    "limit exceeded); they were treated as not matching it."

################################################################################
# Conversion
################################################################################
# a field value as text (a JSON number as its string, e.g., "203")
_tostring(v::AbstractString) = String(v)
_tostring(v)                 = string(v)

# the flag `info` or `dump` as a `Bool`: `true`, `false`, `1`, and `0` are
# accepted (as in pyconvertu, rconvertu, and mconvertu)
function _flag(v, name::AbstractString)
    v isa Real && (v == 0 || v == 1) && return v == 1
    throw(ConvertUError("`$name` must be true or false"))
end

"""
    cconv(; data = nothing, json_file = nothing, info = false, dump = false,
          to = nothing, text = String[])

Convert text into a target classification with a JSON mapping of regular
expressions, or return the metadata or the records of the classification.
[`convertu`](@ref) is an alias. The keywords correspond by name to the
arguments of `cconv()` in pyconvertu, rconvertu, and mconvertu.

# Matching

Each input string is converted in four steps:

1. **Clean copy.** The input is put into Unicode normalization form C (NFC)
   and stripped of leading and trailing whitespace: the characters Python's
   `str.strip()` removes (U+0009–U+000D, U+001C–U+0020, U+0085, U+00A0,
   U+1680, U+2000–U+200A, U+2028, U+2029, U+202F, U+205F, U+3000).
   Decomposed accents (`e` followed by U+0301) and padding therefore give
   the same result as the composed, trimmed text.
2. **Patterns.** Every record with a non-empty `regex` and the field `to` is
   compiled case-insensitively (`Regex(p, "i")`, a PCRE2 pattern with
   Unicode `\\w`, `\\W`, and `\\s`) and without a multiline flag, so `^` and
   `\$` anchor the whole input. Named characters `\\N{NAME}` of Python's
   `re`, which PCRE lacks, are first written as code points (`\\uHHHH`)
   with the table of mconvertu, `data/unicode_names.txt` (Latin, Greek, and
   Cyrillic letters, punctuation, and currency and letterlike symbols; the
   name in any case, without outer spaces). As in Python, `i`, `I`, `İ`,
   and `ı` match each other. Use `(?-i:İ)` to require the dotted capital.
   A combining dot left after NFC is not a word character. A pattern that
   does not compile, e.g., one with an unknown name, is skipped without notice.
3. **First match wins.** The records are tried in the order of the
   classification; the value of the field `to` of the first record whose
   pattern matches is returned (the input itself if that value is `null`).
   A pattern that PCRE cannot finish matching on an input (its match limit
   is exceeded, e.g., by catastrophic backtracking on a long string) does
   not match that input, and the call goes on (see Warnings).
4. **Unmatched input.** An input that matches nothing is returned unchanged,
   not normalized or trimmed. `missing` and `nothing` are kept, and a
   string that is not valid UTF-8 is never matched.

The bundled classification is the ISO 3166-1 list of countries and
territories (250 records): the alpha-2 (`iso2`), alpha-3 (`iso3`), and
numeric codes (`isoN`, three digits as text, e.g., `"004"`; empty for
Kosovo) and the short names in English, French, Spanish, Russian, Czech,
Arabic, and Chinese (`name_en`, `name_fr`, `name_es`, `name_ru`, `name_cs`,
`name_ar`, `name_zh`). Its regular expressions take the codes and the names
in all seven languages. Five ancillary classifications (languages,
currencies, and country groups) are in the folder of `default_json()` and
are read with `json_file`. See “How Matching Works” in the manual.

# Keywords
- `data` (*AbstractVector*, *AbstractDict*, or `nothing`, default =
  `nothing`): A classification supplied directly, in either shape that
  [`check_classification`](@ref) accepts, and checked with its rules and
  messages: the layout of a classification file (records, one `metadata`
  entry, and one `sources` entry) or a dictionary with the keys `records`,
  `metadata`, and `sources`, which is used as its records followed by the
  entries `"metadata" => ...` and `"sources" => ...` (a record of the
  dictionary cannot have a `metadata` or `sources` key). The keys of every
  dictionary in `data` (a dictionary `data`, the records, the `metadata`
  and `sources` entries, and the dictionaries nested in them) are first
  converted to strings with `string(k)`, so the checks, the conversion,
  and the writer see the same keys (`:regex` is `"regex"`); two keys of
  one dictionary that give the same string, e.g., `:x` and `"x"`, or a key
  given twice (e.g., to a `Base.ImmutableDict` or to `JSON.Object(pairs...)`),
  throw "the key `x` appears twice in one object"; a dictionary that
  contains itself is copied once, and the copy contains the copy (`data`
  itself is never changed). Key conversion follows dictionaries, arrays,
  sets, tuples, and named tuples, not the fields of structs (a container
  that does not store its elements, e.g., a lazy `AbstractVector`, is read
  once if it must be copied; otherwise it can be read again, so repeated
  reads must give equivalent contents). A copied `Base.IdSet` keeps all
  its members; if two would become identical, key conversion throws
  "distinct IdSet members become identical after key conversion". Without
  `json_file`, `data` is used for the conversion; with `json_file`, it is
  written to that file
  in the layout of a classification file, as Python's
  `json.dump(..., ensure_ascii=False, indent=2)` writes it (a number in
  Julia's spelling, e.g., `1.0e-8` for Python's `1e-08`), and the path is
  returned: after `info` and `dump` are checked as flags, writing is all
  the call does (no conversion; `to` and `text` are not used). The JSON
  text is built first, so a value that cannot be written throws before
  anything is written: a complex number anywhere, also in a field of a
  struct (`Unable to write to <path>: complex numbers are not valid JSON`,
  also for one with a `NaN` part, and also when a `NaN` comes before it), a
  `NaN`, `Inf`, or `-Inf` anywhere (`Unable to write to <path>: NaN and
  Infinity are not valid JSON`), a value that contains itself, e.g., a
  vector that holds itself (`Unable to write to <path>: circular references
  are not valid JSON`), or a string that is not valid UTF-8. The text is
  then written to a new temporary file in the folder of the destination,
  which is renamed over it: a symbolic link is written through (the file
  it points to is replaced, and the link stays a link; a chain of up to 40
  links is followed one link at a time, by its text, so the system decides
  on `..` and a final `/`: a link to `absent/../file` without a folder
  `absent`, or to `file/`, fails and leaves `file` unchanged), an existing
  file keeps its permission bits (the temporary file is owner-only while
  it holds the text and gets them after it was written and closed), and a
  file that cannot be written to (e.g., read-only) is refused. Any error in
  writing (e.g., a full disk), closing, or renaming throws `Unable to write
  to <path>: <reason>`, removes the temporary file, and leaves an existing
  file unchanged (or creates none). A path in a folder of devices, `/dev`
  or `/proc` (the path given or one reached through a link, e.g.,
  `/dev/stdout`, also when the standard output is redirected to a file, or
  `/dev/null`; its links are not followed further), and a named pipe,
  which cannot be replaced, are written directly, and an error in writing
  or closing them throws the same error; `/dev/../<file>` is not in `/dev`.
  Elements that are not dictionaries are
  ignored and left out of a written file. A `sources` entry given as one
  string is used as a vector of one string. A `JSON.Object` keeps the order
  of its keys in the file; a `Dict` does not.
- `json_file` (*AbstractString* or `nothing`, default = `nothing`): Path of a
  classification JSON file in UTF-8 (a leading `~` is the home folder); the
  bundled `classification.json` (`ConvertU.default_json()`) by default.
  Read when `data` is not supplied.
- `info` (*Bool*, default = `false`): Return the `metadata` and `sources`
  entries. No conversion. It takes precedence over `dump`. `true`, `false`,
  `1`, and `0` are accepted.
- `dump` (*Bool*, default = `false`): Return the records (without the
  `metadata` and `sources` entries). No conversion. `true`, `false`, `1`,
  and `0` are accepted.
- `to` (*AbstractString*): The field to return from the matched record,
  e.g., `"iso3"`: a non-empty string, required unless `info` or `dump` is
  set or `data` is written to `json_file`. Records without this field are
  skipped; if no record has it, the text is returned unchanged.
- `text` (*AbstractString*, *AbstractVector* of strings, `missing`, or
  `nothing`, default = `String[]`): The text to convert: a string gives a
  string, a vector gives a vector of the same length (`missing` and
  `nothing` elements are kept), `missing` gives `missing`, and `nothing`
  gives `String[]`.

# Returns

- `info = true`: the `metadata` and `sources` entries, a `Vector{Any}`; a
  `sources` given in `data` as one string comes back as a vector of one
  string (a `Vector{Any}`, as `"sources": ["src"]` is read from a file).
- `dump = true`: the records, a `Vector{Any}`.
- `data` and `json_file`: the path of the written file, a `String`.
- Otherwise: the converted `String` or vector (a `Vector{String}`, or, e.g.,
  a `Vector{Union{Missing, String}}` if `text` contains `missing`). The
  value of the field is returned as text (a JSON number as its string,
  e.g., `"203"`); a JSON `null`, or no match, returns the input unchanged
  (not normalized or trimmed).

The entries and records read from a file are `JSON.Object`s, which keep the
order of the keys of the file.

# Errors

A [`ConvertUError`](@ref) is thrown for an invalid `data` (also one with
two keys of a dictionary that give the same string), `info`, `dump`, `to`,
or `text`, and for a classification file that cannot be found, read,
parsed (e.g., one with `NaN` or `Infinity`, which are not JSON: `Invalid
JSON in <path>: ` and the error of JSON.jl), or written (`Unable to write
to <path>: <reason>`, e.g., for a complex number, `NaN`, `Inf`, or a value
that contains itself in `data`, a read-only file, or more than 40 links),
or that is not valid UTF-8 (`Invalid JSON in <path>: not valid UTF-8`) or
not a JSON array (see Errors (ConvertUError) in the README). An input that
matches nothing is not an error.

# Warnings

One warning per call if PCRE could not finish matching some inputs against
a pattern: "PCRE could not finish matching <n> input(s) against a pattern
(match limit exceeded); they were treated as not matching it." For
example, `cconv(to = "iso3", text = ["AF", "a"^8000])` returns
`["AFG", "a"^8000]` with this warning (`<n>` is 1). A pattern that does not
compile is skipped for the whole call without a warning; one that PCRE
cannot finish is skipped only for that input.

# Examples
```julia
using ConvertU
text = ["Czechia", "Slovaquie", "DE", "004", "Kosovo", "Atlantis"]
println(cconv(to = "iso3", text = text))
# ["CZE", "SVK", "DEU", "AFG", "XKX", "Atlantis"]
println(cconv(to = "isoN", text = text))
# ["203", "703", "276", "004", "", "Atlantis"]
println(cconv(to = "name_fr", text = "  Afghanistan "))   # Afghanistan (l')
println(length(cconv(dump = true)))                       # 250
```
"""
function cconv(; data = nothing, json_file = nothing, info = false,
               dump = false, to = nothing, text = String[])
    info, dump = _flag(info, "info"), _flag(dump, "dump")

    # retrieve the metadata, sources, and classification
    if data !== nothing                                # from the argument
        data = _strkeys(data)                          # keys as strings
        records, md, src = _parse(data)
        data = _layout(data, records, md, src)
        json_file === nothing ||
            return _write_json(data, expanduser(String(json_file)))
    else                                               # from the file
        json_file = json_file === nothing ? default_json() :
                                            expanduser(String(json_file))
        data = _read_json(json_file)
    end
    metadata       = Any[d for d in data if  _isobject(d) &&  _ismeta(d)]
    classification = Any[d for d in data if  _isobject(d) && !_ismeta(d)]

    # return the metadata and sources or the classification
    info && return metadata
    dump && return classification

    # process the arguments
    (to isa AbstractString && !isempty(to)) ||
        throw(ConvertUError("`to` must be a non-empty string"))
    if text === nothing
        items, single = String[], false
    elseif text isa AbstractString || text === missing
        items, single = Any[text], true
    elseif text isa AbstractVector && all(s -> s isa AbstractString ||
                                               s === missing ||
                                               s === nothing, text)
        items, single = text, false
    else
        throw(ConvertUError("`text` must be a string, a vector of strings, " *
                            "or nothing"))
    end

    # compile the patterns once (named characters translated); records whose
    # regex does not compile are skipped
    compiled = Tuple{Regex, Any, Bool, Bool}[]
    for r in classification
        p = _get(r, "regex")
        (_has(r, to) && p isa AbstractString && !isempty(p)) || continue
        re, refs, lower = _rule(p)
        re === nothing && continue
        push!(compiled, (re, r[to], refs, lower))
    end

    # convert: match the clean copy (NFC without outer whitespace), as Stata's
    # pyconvertu and cconv do, and return the original text if nothing matches
    # (`missing` and `nothing` are kept); a pattern that PCRE cannot finish
    # on an input does not match it, and the inputs are counted for one
    # warning
    unfinished = Ref(0)
    function convert_one(s)
        (s === missing || s === nothing) && return s
        t = _clean(s)
        if t !== nothing
            k, cut = _first(compiled, t)
            unfinished[] += cut
            if k > 0
                val = compiled[k][2]
                return val === nothing ? String(s) : _tostring(val)
            end
        end
        return String(s)                               # the original text
    end
    result = single         ? convert_one(only(items)) :
             isempty(items) ? String[] : map(convert_one, items)
    unfinished[] > 0 && @warn _limit_warning(unfinished[])
    return result
end

"""
    convertu(; kwargs...)

Alias of [`cconv`](@ref), as in pyconvertu, rconvertu, and mconvertu.

# Examples
```julia
using ConvertU
println(convertu(to = "iso2", text = "Czechia"))           # CZ
```
"""
const convertu = cconv
