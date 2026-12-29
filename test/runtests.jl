using ConvertU
using JSON
using Test
using Unicode

# The bundled classification: the ISO 3166-1 list (alpha-2, alpha-3 and
# three-digit numeric codes, names in English, French, Spanish, Russian, Czech,
# Arabic and Chinese), the same file as the default dictionary of Stata's
# pyconvertu 1.5.0 and cconv 1.2.0, of pyconvertu 1.3.0 and of rconvertu 1.3.0;
# Kosovo has no numeric code (an empty isoN). The regular expressions recognize
# the codes and the names in all seven languages (FIELDS); five ancillary
# classifications are in the same folder (OTHERS: records, fields, sources)

const NAMES   = ["name_en", "name_fr", "name_es", "name_ru", "name_cs",
                 "name_ar", "name_zh"]
const FIELDS  = [["iso2", "iso3", "isoN"]; NAMES]
const OUTPUTS = FIELDS
const KEYS    = ["regex"; FIELDS]
const OTHERS  = ["iso0639-2_all"     => (487,  9, 7),
                 "iso4217-2026_all"  => (182, 11, 8),
                 "isogroups-eu_ea"   => ( 28, 17, 9),
                 "isogroups-imf_weo" => (196, 19, 5),
                 "isogroups-un_m49"  => (251, 37, 4)]
const RECORDS = cconv(dump = true)
const INPUTS  = [(r[f], k) for (k, r) in enumerate(RECORDS) for f in FIELDS
                 if !isempty(r[f])]
const S       = first.(INPUTS)
expected(to)  = [RECORDS[k][to] for (_, k) in INPUTS]

# values that JSON.jl writes as an object of their fields
struct Measured
    x::Float64
end
struct Phase
    z::ComplexF64
end
struct Parts
    a
    b
end
mutable struct Node
    value
    next
end
# an immutable (bits) dictionary whose iteration repeats the key "x"
struct Repeated <: AbstractDict{String, Int}
    n::Int
end
Base.iterate(r::Repeated, i = 1) = i > 2 ? nothing : ("x" => r.n + i, i + 1)
Base.length(::Repeated) = 2
# collections whose iteration gives the collection itself (round 8)
struct Loop <: AbstractVector{Any} end
Base.size(::Loop) = (1,)
Base.getindex(x::Loop, i::Int) = (checkbounds(x, i); x)
struct LoopDict <: AbstractDict{String, Any} end
Base.length(::LoopDict) = 1
Base.iterate(d::LoopDict, i = 1) = i > 1 ? nothing : ("self" => d, 2)
# a lazy vector that builds a new record on every access (round 7)
struct Rows <: AbstractVector{Any}
    dup::Bool
end
Base.size(::Rows) = (1,)
Base.getindex(r::Rows, i::Int) = (checkbounds(r, i);
    r.dup ? JSON.Object("regex" => "^a\$", "x" => "A", "regex" => "^b\$") :
            Dict{Any, String}("regex" => "^a\$", :x => "A"))

@testset "ConvertU.jl" begin

@testset "bundled classification" begin
    @test length(RECORDS) == 250
    @test all(r -> collect(keys(r)) == KEYS, RECORDS)
    @test [r["iso3"] for r in RECORDS
           if !occursin(r"^[0-9]{3}$", r["isoN"])] == ["XKX"]
    @test length(INPUTS) == 10 * 250 - 1
    info = cconv(info = true)
    @test [collect(keys(d)) for d in info] == [["metadata"], ["sources"]]
    @test all(f -> haskey(info[1]["metadata"], f), OUTPUTS)
    @test length(info[2]["sources"]) == 4
    @test check_classification(JSON.parsefile(ConvertU.default_json()))
end

@testset "every code and name matches exactly one entry" begin
    res = [Regex(r["regex"], "i") for r in RECORDS]
    for (s, k) in INPUTS
        @test findall(re -> occursin(re, s), res) == [k]
    end
end

@testset "codes and names convert to their own entry: $to" for to in OUTPUTS
    @test cconv(to = to, text = S) == expected(to)
end

@testset "names in all seven languages are recognized" begin
    for f in NAMES                                     # each to its own record
        x = [r[f] for r in RECORDS]
        @test cconv(to = "iso3", text = x) == [r["iso3"] for r in RECORDS]
    end
    afg = only(filter(r -> r["iso3"] == "AFG", RECORDS))
    @test cconv(to = "name_ru", text = " Afghanistan ") == afg["name_ru"]
    @test cconv(to = "name_zh", text = "004") == afg["name_zh"]
    @test cconv(to = "name_cs", text = "AF") == afg["name_cs"]
    @test cconv(to = "name_ar", text = afg["name_es"]) == afg["name_ar"]
    # Spanish, Russian, Czech, Chinese and Arabic names; German is not included
    @test cconv(to = "iso3", text = ["Alemania", "Китай", "Japonsko", "法国",
                                     "\u0645\u0635\u0631", "Deutschland"]) ==
          ["DEU", "CHN", "JPN", "FRA", "EGY", "Deutschland"]
end

@testset "look-aheads keep rivers, gulfs, lakes and cities from matching" begin
    @test all(r -> occursin("(?!", r["regex"]), RECORDS)
    x = ["Niger River", "Mexico City", "Lake Chad", "Gulf of Mexico"]
    @test cconv(to = "iso3", text = x) == x
    @test cconv(to = "iso3", text = ["Niger", "Mexico"]) == ["NER", "MEX"]
end

@testset "ancillary classification: $name" for (name, n) in OTHERS
    file = joinpath(dirname(ConvertU.default_json()), name * ".json")
    recs = cconv(json_file = file, dump = true)
    info = cconv(json_file = file, info = true)
    flds = [k for k in keys(recs[1]) if k != "regex"]
    @test (length(recs), length(flds), length(info[2]["sources"])) == n
    @test all(r -> all(v -> v isa String, values(r)), recs)
    @test [collect(keys(d)) for d in info] == [["metadata"], ["sources"]]
    @test all(f -> haskey(info[1]["metadata"], f), flds)
    # every code and name gives its own record; the withdrawn ANG shares its
    # numeric code with its successor XCG, which takes it
    ins = [(r[f], k) for (k, r) in enumerate(recs) for f in flds
           if occursin(r"^(iso|name_)", f) && !isempty(r[f]) &&
              (r["iso3"], r[f]) != ("ANG", "532")]
    @test length(ins) > 9 * length(recs) - 305
    for f in flds
        @test cconv(json_file = file, to = f, text = first.(ins)) ==
              [recs[k][f] for (_, k) in ins]
    end
    if name == "iso4217-2026_all"
        @test cconv(json_file = file, to = "iso3", text = "532") == "XCG"
    end
    out = joinpath(mktempdir(), "copy.json")           # the writer reproduces
    cconv(data = [recs; info], json_file = out)        # the file
    @test read(out) == read(file)
end

@testset "the data folder holds the six classifications" begin
    @test sort(readdir(dirname(ConvertU.default_json()))) ==
          sort(["classification.json"; first.(OTHERS) .* ".json";
                "unicode_names.txt"])
end

@testset "decomposed (NFD) input is matched as NFC" begin
    d = Unicode.normalize.(S, :NFD)
    @test count(d .!= S) == 357
    @test cconv(to = "iso3", text = d) == expected("iso3")
    @test cconv(to = "iso3", text = "Re\u0301union") == "REU"
    @test cconv(to = "name_fr", text = "Co\u0302te d'Ivoire") ==
          "Côte d'Ivoire (la)"
end

@testset "outer whitespace is ignored" begin
    for p in [" ", "\t", "\u00a0", "\u3000", "\x1c", "\u2028", " \n "]
        @test cconv(to = "iso3", text = p * "Czechia" * p) == "CZE"
        @test cconv(to = "isoN", text = p * "AF" * p) == "004"
    end
    @test cconv(to = "iso3", text = " " .* S .* " ") == expected("iso3")
end

@testset "unmatched input is returned unchanged" begin
    x = ["", "Atlantis", "  Atlantis  ", "Re\u0301publique de Nulle Part",
         "XX", "999", "AF\nAtlantis", "Atlantis\nAF"]
    @test cconv(to = "iso3", text = x) == x
    @test cconv(to = "iso3", text = "Atlantis") == "Atlantis"
    @test cconv(to = "iso3", text = "\xffCZ") == "\xffCZ"      # invalid UTF-8
    @test isequal(cconv(to = "iso3", text = ["CZ", missing, "x"]),
                  ["CZE", missing, "x"])
    @test cconv(to = "iso3", text = missing) === missing
    @test cconv(to = "isoN", text = "Kosovo") == ""
    @test cconv(to = "iso3", text = nothing) == String[]
    @test cconv(to = "iso3", text = String[]) == String[]
    @test cconv(to = "iso3", text = SubString("xCZx", 2, 3)) == "CZE"
end

@testset "matching is case-insensitive and Unicode-aware" begin
    @test cconv(to = "iso3", text = ["czechia", "CZECHIA", "cze", "Cz"]) ==
          fill("CZE", 4)
    @test cconv(to = "iso3", text = ["ÉTATS-UNIS D'AMÉRIQUE", "états-unis"]) ==
          ["USA", "USA"]
    @test cconv(to = "iso3", text = "République argentine") == "ARG"
    @test cconv(to = "iso3", text = "caféargentin") == "caféargentin"
    @test convertu(to = "iso2", text = "Czechia") == "CZ"
end

@testset "custom data and the JSON writer" begin
    ref  = read(ConvertU.default_json())
    data = JSON.parsefile(ConvertU.default_json())
    mktempdir() do dir
        out = joinpath(dir, "classification.json")
        @test cconv(data = data, json_file = out) == out
        @test read(out) == ref                               # byte-identical
        small = Any[Dict("regex" => "^(.*\\bfoo\\b.*|\\s*\"q\"\\s*)\$",
                         "code" => "F", "none" => nothing),
                    Dict("metadata" => Dict("code" => "a code")),
                    Dict("sources" => "[https://example.org](Example)")]
        cconv(data = small, json_file = out)
        back = JSON.parsefile(out)
        @test back[1]["regex"] == small[1]["regex"]
        @test back[3]["sources"] == ["[https://example.org](Example)"]
        @test cconv(json_file = out, to = "code",
                    text = ["a foo b", " \"q\" ", "food"]) == ["F", "F", "food"]
        @test cconv(json_file = out, to = "none", text = "foo") == "foo"
        @test cconv(data = small, to = "code", text = "foo") == "F"
        bad = Any[Dict("regex" => "(", "code" => "X"); small]
        @test cconv(data = bad, to = "code", text = "foo") == "F"
    end
end

@testset "data: both shapes, with the rules of check_classification" begin
    rec = JSON.Object{String, Any}("regex" => "^(cz|czechia)\$",
                                   "iso3" => "CZE")
    md  = JSON.Object{String, Any}("iso3" => "ISO 3166-1 alpha-3 code")
    a   = Any[rec, JSON.Object("metadata" => md),
              JSON.Object("sources" => ["src"])]
    b   = Dict("records" => [rec], "metadata" => md, "sources" => ["src"])
    # shape B is converted to shape A: records, metadata, and sources
    @test cconv(data = b, to = "iso3", text = ["Czechia", "x"]) == ["CZE", "x"]
    @test cconv(data = b, dump = true) == cconv(data = a, dump = true)
    @test cconv(data = b, info = true) == cconv(data = a, info = true)
    @test cconv(data = b, info = 1) == Any[Dict("metadata" => md),
                                           Dict("sources" => ["src"])]
    mktempdir() do dir
        fa, fb = joinpath(dir, "a.json"), joinpath(dir, "b.json")
        @test cconv(data = b, json_file = fb) == fb
        cconv(data = a, json_file = fa)
        @test read(fb) == read(fa)                     # written as shape A
        @test check_classification(JSON.parsefile(fb))
        @test cconv(json_file = fb, to = "iso3", text = "CZ") == "CZE"
    end
    # a single string as `sources`, and elements that are not dictionaries
    one = Dict("records" => Any[rec], "metadata" => md, "sources" => "src")
    @test cconv(data = one, to = "iso3", text = "cz") == "CZE"
    @test cconv(data = one, info = true)[2]["sources"] == Any["src"]
    junk = Any[rec, "junk", 1, nothing, Any[rec],
               Dict("metadata" => md), Dict("sources" => "src")]
    @test check_classification(junk)
    @test cconv(data = junk, to = "iso3", text = "cz") == "CZE"
    @test length(cconv(data = junk, dump = true)) == 1
    # the same checks, in the same order, with the same messages
    msg(f) = try f(); "" catch e; e isa ConvertUError ? e.message : "?" end
    S1 = Dict("sources" => ["s"])
    M1 = Dict("metadata" => md)
    cases = [
        ("`data` must be a vector or a dictionary", "text"),
        ("`data` must be a vector or a dictionary", 1),
        ("a dictionary `data` needs the keys `records`, `metadata`, " *
         "and `sources`", Dict("metadata" => md, "sources" => ["s"])),
        ("a dictionary `data` needs the keys `records`, `metadata`, " *
         "and `sources`", Dict("Records" => [rec], "metadata" => md,
                               "sources" => ["s"])),
        ("exactly one `metadata`", Any[rec, S1]),
        ("exactly one `metadata`", Any[rec, M1, M1, S1]),
        ("exactly one `sources`", Any[rec, M1]),
        ("exactly one `sources`", Any[rec, M1, S1, S1]),
        ("`metadata` must be a non-empty dictionary",
         Any[rec, Dict("metadata" => Dict()), S1]),
        ("`metadata` must be a non-empty dictionary",
         Dict("records" => [rec], "metadata" => nothing, "sources" => "s")),
        ("`sources` must be a non-empty vector of strings",
         Any[rec, M1, Dict("sources" => Any[])]),
        ("`sources` must be a non-empty vector of strings",
         Any[rec, M1, Dict("sources" => Any["a", 1])]),
        ("`sources` must be a non-empty vector of strings",
         Dict("records" => [rec], "metadata" => md, "sources" => nothing)),
        ("need at least one record", Any[M1, S1]),
        ("need at least one record",
         Dict("records" => nothing, "metadata" => md, "sources" => "s")),
        ("need at least one record",
         Dict("records" => Dict("a" => rec), "metadata" => md,
              "sources" => "s")),
        ("a record cannot have a `metadata` or `sources` key",
         Dict("records" => Any[rec, Dict("regex" => "b", "metadata" => md)],
              "metadata" => md, "sources" => "s")),
        ("a record cannot have a `metadata` or `sources` key",
         Dict("records" => Any[Dict("sources" => ["s"])], "metadata" => md,
              "sources" => "s")),                      # before `regex`
        ("at least one record needs non-empty `regex`",
         Any[Dict("regex" => "", "iso3" => "CZE"), M1, S1]),
        ("at least one record needs non-empty `regex`",
         Dict("records" => Any["junk"], "metadata" => md, "sources" => "s")),
    ]
    for (want, x) in cases
        @test msg(() -> check_classification(x)) == want
        @test msg(() -> cconv(data = x, to = "iso3", text = "cz")) == want
        @test msg(() -> cconv(data = x, info = true)) == want
    end
end

@testset "a record cannot have a `metadata` or `sources` key" begin
    msg(f) = try f(); "" catch e; e isa ConvertUError ? e.message : "?" end
    want = "a record cannot have a `metadata` or `sources` key"
    md   = Dict("x" => "label")
    mktempdir() do dir
        f, g = joinpath(dir, "new.json"), joinpath(dir, "old.json")
        write(g, "keep")
        for k in ("metadata", "sources")
            d = Dict("records" => [Dict("regex" => "a", "x" => "X",
                                        k => Dict("note" => "user"))],
                     "metadata" => md, "sources" => ["s"])
            @test msg(() -> check_classification(d)) == want
            @test msg(() -> cconv(data = d, to = "x", text = "a")) == want
            @test msg(() -> cconv(data = d, info = true)) == want
            @test msg(() -> cconv(data = d, dump = true)) == want
            @test msg(() -> cconv(data = d, json_file = f)) == want
            @test !ispath(f)                           # nothing written
            @test msg(() -> cconv(data = d, json_file = g)) == want
            @test read(g, String) == "keep"
        end
    end
    # in the vector shape, such an element is the `metadata` or `sources`
    # entry, as before
    rec = Dict("regex" => "a", "x" => "X")
    both = Any[rec, Dict("metadata" => md, "sources" => ["s"])]
    @test check_classification(both)
    @test cconv(data = both, to = "x", text = "a") == "X"
    @test msg(() -> check_classification(
              Any[Dict("regex" => "a", "x" => "X", "metadata" => md),
                  Dict("metadata" => md), Dict("sources" => ["s"])])) ==
          "exactly one `metadata`"
end

@testset "info returns the sources as a vector" begin
    md  = Dict("x" => "label")
    rec = Dict("regex" => "a", "x" => "A")
    mktempdir() do dir
        f = joinpath(dir, "sources.json")
        write(f, """[{"regex": "a", "x": "A"}, {"metadata": {"x": """ *
                 """"label"}}, {"sources": ["src"]}]""")
        file = cconv(json_file = f, info = true)[2]["sources"]
        @test file isa Vector{Any}
        for x in (Dict("records" => [rec], "metadata" => md,
                       "sources" => "src"),
                  Any[rec, Dict("metadata" => md), Dict("sources" => "src")])
            s = cconv(data = x, info = true)[2]["sources"]
            @test s == file == Any["src"]
            @test typeof(s) == typeof(file)
            @test cconv(data = x, to = "x", text = "a") == "A"
        end
    end
    # the other keys of the `sources` entry are kept
    x = Any[rec, Dict("metadata" => md),
            JSON.Object("sources" => "src", "note" => "n")]
    @test cconv(data = x, info = true)[2] ==
          Dict("sources" => Any["src"], "note" => "n")
end

@testset "the writer leaves out elements that are not dictionaries" begin
    rec = JSON.Object{String, Any}("regex" => "a", "x" => "A")
    md  = JSON.Object{String, Any}("x" => "label")
    M, S = JSON.Object("metadata" => md), JSON.Object("sources" => Any["s"])
    mktempdir() do dir
        f, g = joinpath(dir, "f.json"), joinpath(dir, "g.json")
        cconv(data = Any[rec, M, S], json_file = g)    # the reference
        for x in (Any[7, rec, M, S],
                  Any[rec, "s", nothing, M, Any[rec], 1.5, S, true],
                  Dict("records" => Any[7, rec, "s", nothing, Any[rec]],
                       "metadata" => md, "sources" => Any["s"]))
            @test cconv(data = x, json_file = f) == f
            @test read(f) == read(g)
            back = JSON.parsefile(f)
            @test length(back) == 3 && back[1] == rec
            @test check_classification(back)
        end
        cconv(data = Any[7, Dict("regex" => "a", "x" => "A"),
                         Dict("metadata" => Dict("x" => "label")),
                         Dict("sources" => ["s"])], json_file = f)
        @test JSON.parsefile(f)[1] == Dict("regex" => "a", "x" => "A")
    end
end

@testset "NaN and Infinity are not JSON" begin
    msg(f) = try f(); "" catch e; e isa ConvertUError ? e.message : "?" end
    M = Dict("metadata" => Dict("out" => "value"))
    S = Dict("sources" => ["s"])
    cls(v) = Any[Dict("regex" => "^a\$", "out" => v), M, S]
    mktempdir() do dir
        # reading: the error of JSON.jl after "Invalid JSON in <path>: "
        f = joinpath(dir, "nan.json")
        for t in ("NaN", "Infinity", "-Infinity")
            write(f, """[{"regex":"^a\$","other":$t,"x":"ACCEPTED"},""" *
                     """{"metadata":{"x":"x"}},{"sources":["s"]}]""")
            for g in (() -> cconv(json_file = f, to = "x", text = "a"),
                      () -> cconv(json_file = f, info = true),
                      () -> cconv(json_file = f, dump = true))
                @test startswith(msg(g), "Invalid JSON in $f: ")
            end
        end
        # writing: a NaN or an infinite number anywhere in `data`, before
        # the file is opened (an existing file keeps its bytes)
        want(p) = "Unable to write to $p: NaN and Infinity are not valid JSON"
        out = joinpath(dir, "out.json")
        write(out, "keep")
        new = joinpath(dir, "new.json")
        for x in (cls(NaN), cls(Inf), cls(-Inf), cls(NaN32), cls(-Inf32),
                  cls(big(Inf)), cls(Any[1, Dict("w" => -Inf)]),
                  cls((1.0, NaN)), cls((w = Inf,)), cls(Set([NaN])),
                  cls(Measured(NaN)), cls(Parts(1, Any[Parts(Measured(NaN),
                                                             2)])),
                  cls(Node("a", Node(Dict("w" => (v = -Inf,)), nothing))),
                  Any[Dict("regex" => "^a\$", "out" => "x"),
                      Dict("metadata" => Dict("out" => NaN)), S],
                  Dict("records" => [Dict("regex" => "^a\$", "out" => Inf)],
                       "metadata" => M["metadata"], "sources" => "s"))
            @test msg(() -> cconv(data = x, json_file = out)) == want(out)
            @test read(out, String) == "keep"
            @test msg(() -> cconv(data = x, json_file = new)) == want(new)
            @test !ispath(new)
        end
        # an element that is not a dictionary is not written (above)
        @test cconv(data = Any[NaN, cls("x")...], json_file = new) == new
        @test read(new) == read(cconv(data = cls("x"), json_file = out))
        # converting such data in memory is unchanged
        @test cconv(data = cls(NaN), to = "out", text = "a") == "NaN"
        @test cconv(data = cls(-Inf), to = "out", text = "a") == "-Inf"
    end
end

@testset "missing values, flags, and errors" begin
    @test isequal(cconv(to = "iso3", text = Any["CZ", nothing, missing, "x"]),
                  Any["CZE", nothing, missing, "x"])
    @test cconv(to = "iso3", text = [nothing]) == [nothing]
    @test cconv(to = "iso3", text = nothing) == String[]
    @test length(cconv(info = 1)) == 2 && length(cconv(info = 1.0)) == 2
    @test length(cconv(dump = 1)) == 250
    @test cconv(info = 0, dump = 0, to = "iso3", text = "CZ") == "CZE"
    msg(f) = try f(); "" catch e; e isa ConvertUError ? e.message : "?" end
    for v in (2, -1, 0.5, NaN, "yes", nothing, missing, [true])
        @test msg(() -> cconv(info = v)) == "`info` must be true or false"
        @test msg(() -> cconv(dump = v)) == "`dump` must be true or false"
    end
    for t in (1, ("CZ",), [1], ["CZ", 1], Dict("a" => 1), :CZ)
        @test msg(() -> cconv(to = "iso3", text = t)) ==
              "`text` must be a string, a vector of strings, or nothing"
    end
    for to in (nothing, "", :iso3, 1, ["iso3"])
        @test msg(() -> cconv(to = to, text = "CZ")) ==
              "`to` must be a non-empty string"
    end
    @test cconv(to = "", info = true) == cconv(info = true)
    @test msg(() -> cconv(json_file = "/nonexistent.json", to = "iso3")) ==
          "Classification file not found: /nonexistent.json"
    mktempdir() do dir
        f = joinpath(dir, "x.json")
        for (s, want) in (("{\"regex\": \"a\"}", "Mapping JSON must be a " *
                                                 "list of objects"),
                          ("\"a\"", "Mapping JSON must be a list of objects"),
                          ("[{\"regex\": ", "Invalid JSON in $f: "))
            write(f, s)
            @test startswith(msg(() -> cconv(json_file = f, to = "iso3")),
                             want)
        end
    end
end

@testset "errors" begin
    @test_throws ConvertUError cconv(to = "iso3", text = 1)
    @test_throws ConvertUError cconv(text = "Czechia")
    @test_throws ConvertUError cconv(json_file = "/nonexistent.json",
                                     to = "iso3", text = "CZ")
    @test_throws ConvertUError cconv(data = Any[Dict("regex" => "x")],
                                     to = "a", text = "x")
    @test_throws ConvertUError check_classification(Any[Dict("regex" => "x")])
    @test_throws ConvertUError cconv(info = 2)
    e = ConvertUError("x"; code = 7102)
    @test sprint(showerror, e) == "ConvertUError: x [Code: 7102]"
    @test as_dict(e) == Dict("error" => "x", "code" => 7102)
end

@testset "named characters \\N{NAME}" begin
    meta = Any[Dict("metadata" => Dict("out" => "value")),
               Dict("sources" => ["s"])]
    cls(rs...) = Any[Any[Dict("regex" => r, "out" => o) for (r, o) in rs];
                     meta]
    conv(c, x) = cconv(data = c, to = "out", text = x)
    # the patterns of Stata's currency and language files that PCRE rejected
    # (USD, VND, and Maori; abridged)
    usd = raw"^((?!.*(next|p\N{LATIN SMALL LETTER R WITH CARON}[i\xed]" *
          raw"\N{LATIN SMALL LETTER S WITH CARON}t))(.*\W)?dollar(\W.*)?|" *
          raw"\s*USD\s*|\s*0*840\s*)$"
    vnd = raw"^(.*[d\N{LATIN SMALL LETTER D WITH STROKE}]" *
          raw"[o\N{LATIN SMALL LETTER O WITH CIRCUMFLEX AND GRAVE}]ng.*|" *
          raw"\s*VND\s*|\s*0*704\s*)$"
    mri = raw"^(?!.*(\W(and|et|or|ou)\W|[&+/;]))([^c,]*m" *
          raw"[a\N{LATIN SMALL LETTER A WITH MACRON}]ori[^c,]*|\s*mao\s*|" *
          raw"\s*mri\s*|\s*mi\s*)$"
    c = cls((usd, "USD"), (vnd, "VND"), (mri, "mri"))
    @test conv(c, ["840", " USD ", "US dollar", "dollar (příští den)",
                   "DOLLAR (PŘÍŠTÍ DEN)", "704", "đồng", "ĐỒNG", "dong",
                   "Māori", "MĀORI", "mi", "Maori and Samoan"]) ==
          ["USD", "USD", "USD", "dollar (příští den)", "DOLLAR (PŘÍŠTÍ DEN)",
           "VND", "VND", "VND", "VND", "mri", "mri", "mri",
           "Maori and Samoan"]
    # the translation: \uHHHH, the name in any case and trimmed; an escaped
    # backslash is kept (\\N{...} is a backslash and the text N{...})
    nm = ConvertU._named
    @test nm(raw"[d\N{LATIN SMALL LETTER D WITH STROKE}]") == raw"[d\u0111]"
    @test nm(raw"\N{ latin small letter e with acute }") == raw"\u00e9"
    @test nm(raw"\\N{DIGIT ONE}") == raw"\\N{DIGIT ONE}"
    @test nm(raw"\\\N{DIGIT ONE}") == raw"\\\u0031"
    @test nm(raw"a\.b\N{SOLIDUS}") == raw"a\.b\u002f"
    @test nm("abc") == "abc"
    # an unknown name, a \N without {NAME}, or a PCRE-only form: the pattern
    # is invalid, and its record is skipped
    for p in (raw"\N{NO SUCH NAME}", raw"\N", raw"\Nx", raw"\N{DIGIT ONE",
              raw"\N{}", raw"\N{U+0031}")
        @test nm(p) === nothing
        @test conv(cls(("^(x|$p)\$", "bad"), (raw"^x$", "good")), "x") ==
              "good"
    end
    c = cls((raw"^\\N{LATIN SMALL LETTER A}$", "text"),
            (raw"^\\\N{LATIN SMALL LETTER A}$", "named"))
    @test conv(c, [raw"\N{LATIN SMALL LETTER A}", raw"\a", raw"\A", "a"]) ==
          ["text", "named", "named", "a"]
    c = cls((raw"^[\N{GREEK SMALL LETTER ALPHA}\N{CYRILLIC SMALL " *
             raw"LETTER ZHE}\N{EURO SIGN}]+$", "class"))
    @test conv(c, ["αж€", "ΑЖ", "a"]) == ["class", "class", "a"]
    # every name of the table (in upper or lower case) is its character
    tbl = [split(l, '\t') for l in eachline(joinpath(pkgdir(ConvertU), "data",
                                                     "unicode_names.txt"))
           if !startswith(l, "#")]
    @test length(tbl) == length(ConvertU._NAMES) == 1734
    @test all(tbl) do (h, name)
        x = string(Char(parse(UInt32, h; base = 16)))
        all(n -> occursin(ConvertU._compile("^\\N{$n}\$"), x),
            (name, lowercase(name)))
    end
end

@testset "Python's dotted and dotless i" begin
    function check(p, x)
        data = Any[Dict("regex" => p, "out" => "hit"),
                   Dict("metadata" => Dict("out" => "value")),
                   Dict("sources" => ["s"])]
        return cconv(; data, to = "out", text = x)
    end
    city = ["Istanbul", "istanbul", "İstanbul", "ıstanbul",
            "I\u0307stanbul", "i\u0307stanbul"]
    for p in ("i", "İ", "ı", "[a-z]", "[H-J]", raw"\x49", raw"\u0131",
              raw"\N{LATIN CAPITAL LETTER I WITH DOT ABOVE}", "(?P<initial>i)",
              "(?-i:(?i:i))")
        @test check("^$(p)stanbul\$", city) == [fill("hit", 5); city[6]]
    end
    @test check(raw"^[^i]stanbul$", city) == city
    @test check(raw"^(?-i:İ)stanbul$", city) ==
          [city[1], city[2], "hit", city[4], "hit", city[6]]
    @test check(raw"^(i) \1$", ["I İ", "İ i", "I ı", "ı ı"]) ==
          ["hit", "hit", "I ı", "hit"]
    pairs = ["iİ", "Iİ", "İi", "ıi", "ıı", "ii", "iI", "ki", "kK"]
    hits(p) = findall(==("hit"), check(p, pairs))
    for p in (raw"^(?#(?a:)(i)\1$", raw"^(?#\N{BOGUS})(i)\1$",
              raw"^(?#a\)b)(?P<i>i)(?P=i)$")
        @test hits(p) == [1, 2, 3, 5, 6, 7]
    end
    @test hits(raw"^(?-i:(i))\1$") == [1, 6, 7]
    @test hits(raw"^(?-i:(İ))\1$") == [3]
    @test hits(raw"^(i)(?-i:\1)$") == [5, 6]
    @test hits(raw"^([k])\1$") == [9]
    @test hits(raw"^([^k])\1$") == [1, 2, 3, 5, 6, 7]
    for p in (raw"^(更)\1$", raw"^([更])\1$", raw"^(\uf901)\1$",
              raw"^(?=更)(.)\1$", raw"^(豈)\1$")
        x = ["ſſ", "ıı", "\uf901更"]
        @test check(p, x) == x
    end
    @test check(raw"^(更)\1$", "\uf901更") == "hit"
    @test check(raw"^(豈)\1$", "\uf900豈") == "hit"
    @test check(raw"^([^更])\1$", "ſſ") == "hit"
    @test check(raw"^(.)\1$", ["Σς", "µΜ", "ςς", "Σσ", "μμ"]) ==
          ["Σς", "µΜ", "hit", "hit", "hit"]
    @test check(raw"^(σ)\1$", ["ςς", "ςσ"]) == ["hit", "ςσ"]
    # Keep the mark a nonword and compare spellings, not full case folds.
    forms = ["iİ", "İi", "ſs", "\u0345Ι", "Ι\u0345", "\u0345ι", "ι\u0345",
             "ﬅﬆ", "ﬆﬅ", "Ιι", "ﬅﬅ", "ﬆﬆ", "\u0345\u0345"]
    for p in (raw"^(.)\1$", raw"^(.)(?<=\1)\1$", raw"^(.)(?(1)\1|b)$",
              raw"^(?P<σ>.)(?P=σ)$", raw"^(?P<名>.)(?(名)(?P=名)|b)$")
        @test findall(==("hit"), check(p, forms)) == [1, 2, 10:13...]
    end
    @test findall(==("hit"), check(raw"^(\w)\1$", forms)) == [1, 2, 10:12...]
    @test findall(==("hit"), check(raw"^(\W)\1$", forms)) == [13]
    @test check(raw"^(\W)\1\bA$", forms[13] * "A") == "hit"
    @test check(raw"^([\u0340])\1$", forms[13]) == forms[13]
    @test check(raw"^(\u0345)\1$", forms[13]) == "hit"
    @test check(raw"^i\b\W$", "i\u0307") == "hit"
    @test check(raw"^\w+$", "i\u0307") == "i\u0307"
    @test check("[i", "İ") == "İ"
    x = ["i", "I", "İ", "ı", "[", "#"]
    for note in ("#)(", "# [ (?i:", "# )", raw"# \N{NOT A NAME}")
        p = "(?x)^(?-i:$note\ni)\$"
        want = ["hit"; x[2:end]]
        @test check(p, x) == want
        @test check(p, reverse(x)) == reverse(want)
        @test [check(p, s) for s in x] == want
    end
    for p in (raw"(?x)^\#i$", raw"(?x)^[#]i$", raw"^(?x:(?-x:#)i)$")
        @test check(p, "#İ") == "hit"
    end
    if ConvertU._compile("(?ar:a)") !== nothing
        @test check(raw"^(\351)(?a:\1)$", ["éé", "éÉ"]) == ["hit", "éÉ"]
        for atom in ("(?:é|a){1}", "(?i:(?:é|a)){1,1}", "(?-i:é){1}",
                     raw"\N{LATIN SMALL LETTER E WITH ACUTE}")
            p = "^(?P<n>$atom)(?a:(?P=n))\$"
            @test check(p, ["éé", "éÉ"]) == ["hit", "éÉ"]
        end
        for a in ("é{1}?", "é{1}+", "é{01}", "é{01,001}?", "(?=é)é", "(?>é)",
                  "(?P<inner>é)", "(?=é)(?:é|a){1,1}+", "(?:é|ab)", "é+?",
                  "é{,1}", "(?-i:é|É){01}?", "(?=(?-i:é|É))é",
                  "(?-i:(?=é|É))(?:é){1}?", "é(?-i:(?:(?<=é)|(?<=É)))")
            p = "^($a)(?a:\\1)\$"
            @test check(p, ["éé", "éÉ", "ÉÉ", "Éé"]) ==
                  ["hit", "éÉ", "hit", "Éé"]
        end
        # Class text is opaque. Width is the number of consumed scalars.
        for p in (raw"^(.+)(?a:\1)[(?-i]?$", raw"^(.+)(?a:\1)[(?@-i]?$",
                  raw"^(?-i:((?=é){1}é))(?a:\1)$", raw"(?x)^(?-i:(é ))(?a:\1)$",
                  raw"^(?-i:(.x{0}))(?a:\1)$", raw"^(?-i:(x{0}.))(?a:\1)$",
                  raw"^(?-i:((?:.|x{0}.)))(?a:\1)$")
            @test check(p, ["éÉ", "éé"]) == ["éÉ", "hit"]
        end
        x = ["aéAé", "aéAÉ", "Ii", "iİ", "éAéa", "éAÉA", "kK"]
        @test check(raw"^(?P<n>.+)(?a:(?P=n))$", x) ==
              ["hit", x[2], "hit", x[4], "hit", x[6], "hit"]
        @test check(raw"^(?-i:(A))(?a:\1)(?-i:\1)$", ["AaA", "Aaa", "aAA"]) ==
              ["hit", "Aaa", "aAA"]
        x = ["ééa", "ééA", "éÉa", "éÉA", "ééb"]
        for p in (raw"^(é)(?a:\1\101)$", raw"^(?P<n>é)(?a:(?P=n)\101)$")
            @test check(p, x) == ["hit", "hit", "éÉa", "éÉA", "ééb"]
        end
        @test check(raw"^(.)\1(?a:\101)$", x) ==
              ["hit", "hit", "hit", "hit", "ééb"]
        for p in (raw"^\B", raw"^(?a:\B)")
            @test check(p, ["", " ", "!", "a"]) == ["", " ", "hit", "a"]
        end
        @test hits(raw"^(?a:((?:i)))\1$") == [1, 2, 6, 7]
        @test hits(raw"^(i)(?a:\1)$") == [5, 6, 7]
        @test check(raw"^(?a:é)$", ["é", "É"]) == ["hit", "É"]
        for p in (raw"^(.)(?a:\1)$", raw"^(?P<n>\w)(?a:(?P=n))$",
                  raw"^(.{1})(?a:\1)$", raw"^((?:.))(?a:\1)$")
            @test check(p, ["iI", "iİ", "éÉ", "éé", "𐐀𐐨", "𐐀𐐀"]) ==
                  ["hit", "iİ", "éÉ", "hit", "𐐀𐐨", "hit"]
        end
        for p in (raw"^(?a:a)?(i)\1$", raw"^(i)\1(?a:a)?$")
            @test hits(p) == [1, 2, 3, 5, 6, 7]
        end
        x = ["i", "I", "İ", "ı", "é", "ſ"]
        for atom in ("i", "[a-z]", raw"\b\w\b", raw"[\w]")
            @test check("^(?a:(?i:$atom))\$", x) == ["hit"; "hit"; x[3:end]]
        end
        @test check(raw"^(?a:i)i$", ["Iİ", "İI"]) == ["hit", "İI"]
        @test check(raw"^(?a:\W)$", x) == ["i"; "I"; fill("hit", 4)]
        @test check(raw"^(?a:[^a-z])$", x) == ["i"; "I"; fill("hit", 4)]
    end
    @test cconv(to = "iso3", text = ["İT", "ındia", "Guinea-Bİssau",
                  "Guinea-Bıssau", "Vİerges des États-Unis (les Îles)",
                  "Djibouti\u0307", "i\u0307India"]) ==
          ["ITA", "IND", "GNB", "GNB", "VIR", "DJI", "IND"]
end

@testset "PCRE match limit: no match, one warning per call" begin
    w(n) = (:warn, "PCRE could not finish matching $n input(s) against a " *
                   "pattern (match limit exceeded); they were treated as " *
                   "not matching it.")
    long  = "a"^8000                                   # American Samoa's
    samoa = Any[Dict("regex" => raw"^(.*a.+s.moa*|.*s.moa.+a.*)$",   # former
                     "out" => "SAMOA"),                              # pattern
                Dict("regex" => raw"^cz$", "out" => "CZE"),
                Dict("regex" => raw"^af$", "out" => "AFG"),
                Dict("metadata" => Dict("out" => "value")),
                Dict("sources" => ["s"])]
    @test (@test_logs w(1) cconv(data = samoa, to = "out",
                                 text = ["AF", long])) == ["AFG", long]
    @test (@test_logs w(1) cconv(data = samoa, to = "out", text = long)) ==
          long
    @test isequal((@test_logs w(2) cconv(data = samoa, to = "out",
                                         text = [long, "CZ", " $long ",
                                                 missing])),
                  [long, "CZE", " $long ", missing])
    @test (@test_logs cconv(to = "iso3", text = ["AF", long])) ==
          ["AFG", long]                                # bundled: no warning
    @test (@test_logs cconv(to = "iso3", text = ["CZ", "Atlantis"])) ==
          ["CZE", "Atlantis"]                          # no warning
    # the pattern does not match that input, and the later records are tried
    c = Any[Dict("regex" => raw"^(\w+\s?)*$", "out" => "words"),
            Dict("regex" => raw"!$", "out" => "bang"),
            Dict("metadata" => Dict("out" => "value")),
            Dict("sources" => ["s"])]
    @test (@test_logs w(1) cconv(data = c, to = "out",
                                 text = ["abc", "a"^30 * "!", "?!"])) ==
          ["words", "bang", "bang"]
end

@testset "long country names get their own codes" begin
    for (s, code) in [("Mauritania, Islamic Republic of",
                       "MRT"),
                      ("Palau, Republic of",
                       "PLW"),
                      ("Nauru, Republic of",
                       "NRU"),
                      ("Equatorial Guinea, Republic of",
                       "GNQ"),
                      ("Liechtenstein, Principality of",
                       "LIE"),
                      ("Aruba, Kingdom of the Netherlands",
                       "ABW"),
                      ("Sub-Saharan Africa (excluding high income)",
                       "Sub-Saharan Africa (excluding high income)"),
                      ("Western Sahara",
                       "ESH"),
                      ("Z\u00e1padn\u00ed Sahara",
                       "ESH"),
                      ("Litva",
                       "LTU"),
                      ("Austr\u00e1lie",
                       "AUS"),
                      ("Utd. Kingdom",
                       "GBR"),
                      ("Guinea Bissau",
                       "GNB"),
                      ("Kingdom of the Netherlands",
                       "NLD"),
                      ("Saudi Arabia, Kingdom of",
                       "SAU"),
                      ("Litauen",
                       "LTU"),
                      ("Austr\u00e0lia",
                       "AUS"),
                      ("Sahara Zachodnia",
                       "ESH"),
                      ("Ukingo wa Magharibi na Ukanda wa Gaza wa Palestina",
                       "PSE")]
        @test cconv(to = "iso3", text = s) == code
    end
end

@testset "a classification file must be UTF-8" begin
    msg(f) = try f(); "" catch e; e isa ConvertUError ? e.message : "?" end
    good = """[{"regex": "^a\$", "out": "é"}, {"metadata": """ *
           """{"out": "value"}}, {"sources": ["local"]}]"""
    mktempdir() do dir
        f = joinpath(dir, "latin1.json")
        want = "Invalid JSON in $f: not valid UTF-8"
        write(f, replace(good, "é" => "\xe9"))         # é in Latin-1
        @test msg(() -> cconv(json_file = f, to = "out", text = "a")) == want
        @test msg(() -> cconv(json_file = f, info = true)) == want
        @test msg(() -> cconv(json_file = f, dump = true)) == want
        for b in ("\xc3\x28", "\xed\xa0\x80", "\xc0\xaf", "\xff")
            write(f, replace(good, "^a" => "^a" * b))  # in a pattern
            @test msg(() -> cconv(json_file = f, to = "out", text = "a")) ==
                  want
        end
        write(f, good)
        @test cconv(json_file = f, to = "out", text = "A") == "é"
        # one JSON text whatever the extension (JSON.jl reads .jsonl files
        # as JSON Lines)
        g = joinpath(dir, "pretty.jsonl")
        write(g, JSON.json(JSON.parse(good); pretty = 2))
        @test cconv(json_file = g, to = "out", text = "a") == "é"
    end
end

@testset "a failed write leaves an existing file unchanged" begin
    msg(f) = try f(); "" catch e; e isa ConvertUError ? e.message : "?" end
    cls(v) = Any[Dict("regex" => "^a\$", "out" => v),
                 Dict("metadata" => Dict("out" => "value")),
                 Dict("sources" => ["s"])]
    mktempdir() do dir
        f = joinpath(dir, "keep.json")
        @test cconv(data = cls("x"), json_file = f) == f
        before = read(f)
        for v in (NaN, Inf, -Inf)                      # not JSON numbers
            @test msg(() -> cconv(data = cls(v), json_file = f)) ==
                  "Unable to write to $f: NaN and Infinity are not valid JSON"
            @test read(f) == before
        end
        for v in ("\xe9", "a\xed\xa0\x80", JSON.parse("\"\\ud800\""))
            @test msg(() -> cconv(data = cls(v), json_file = f)) ==
                  "Unable to write to $f: a string is not valid UTF-8"
            @test read(f) == before
        end
        g = joinpath(dir, "no", "folder", "x.json")
        @test startswith(msg(() -> cconv(data = cls("x"), json_file = g)),
                         "Unable to write to $g: ")
        @test !ispath(g)
        # numbers keep their value; Julia spells 1e-8 as 1.0e-8
        cconv(data = cls(1e-8), json_file = f)
        @test occursin(r"\"out\": 1\.0e-8[,\n]", read(f, String))
        @test cconv(json_file = f, to = "out", text = "a") == "1.0e-8"
    end
end

@testset "complex numbers are not JSON" begin
    msg(f) = try f(); "" catch e; e isa ConvertUError ? e.message : "?" end
    M = Dict("metadata" => Dict("out" => "value"))
    S = Dict("sources" => ["s"])
    cls(v) = Any[Dict("regex" => "^a\$", "out" => v), M, S]
    want(p) = "Unable to write to $p: complex numbers are not valid JSON"
    mktempdir() do dir
        out = joinpath(dir, "out.json")
        write(out, "keep")
        new = joinpath(dir, "new.json")
        # in the fields of structs at any depth, also in a cycle of mutable
        # structs or after a NaN in the same struct or in another record
        # (verify6/jl/t.jl)
        ring = Node(NaN, nothing)
        ring.next = Node(Any[1im], ring)
        loop = Any[NaN]
        push!(loop, loop, 2im)
        # anywhere in `data`, finite or not (the complex message wins over
        # that of a NaN, also one elsewhere), before anything is written
        for x in (Any[Dict("regex" => "^a\$", "out" => NaN),
                      Dict("regex" => "^b\$", "out" => Parts(1im, 2)), M, S],
                  cls(Parts(NaN, 1im)), cls(Parts(Inf, Phase(1.0im))),
                  cls(Parts(Parts(NaN, Any[Dict("w" => (v = Parts(1, 2im),))]),
                            3)),
                  cls(Node(NaN, Node(Dict(:w => [1im]), nothing))),
                  cls(Parts(Dict("w" => Set([1im])), NaN)), cls(ring),
                  cls(loop),
                  cls(1 + 2im), cls(1.5im), cls(ComplexF32(1, 2)),
                  cls(complex(big(1.0), 2)), cls(complex(1.0, Inf)),
                  cls(complex(NaN, 0.0)), cls(complex(NaN, NaN)),
                  cls(Any[1, Dict("w" => 1im)]), cls((1, 2im)),
                  cls((w = 1im,)), cls(Set([1im])), cls([1 + 0im]),
                  cls(Phase(1im)), cls(Phase(complex(NaN, 1.0))),
                  Any[Dict("regex" => "^a\$", "out" => NaN, "z" => 1im),
                      M, S],
                  Any[Dict("regex" => "^a\$", "out" => NaN),
                      Dict("regex" => "^b\$", "out" => 1im), M, S],
                  Any[Dict("regex" => "^a\$", "out" => "x"),
                      Dict("metadata" => Dict("out" => 1im)), S],
                  Dict("records" => [Dict("regex" => "^a\$", "out" => 1im)],
                       "metadata" => M["metadata"], "sources" => "s"))
            @test msg(() -> cconv(data = x, json_file = out)) == want(out)
            @test read(out, String) == "keep"
            @test msg(() -> cconv(data = x, json_file = new)) == want(new)
            @test !ispath(new)
        end
        @test readdir(dir) == ["out.json"]             # no temporary file
        # an element that is not a dictionary is not written
        @test cconv(data = Any[1im, cls("x")...], json_file = new) == new
        @test read(new) == read(cconv(data = cls("x"), json_file = out))
        # converting such data in memory is unchanged
        @test cconv(data = cls(1 + 2im), to = "out", text = "a") == "1 + 2im"
        @test cconv(data = cls(complex(NaN, 1.0)), to = "out", text = "a") ==
              "NaN + 1.0im"
    end
end

@testset "a value that contains itself is not written" begin
    msg(f) = try f(); "" catch e; e isa ConvertUError ? e.message : "?" end
    M = Dict("metadata" => Dict("out" => "value"))
    S = Dict("sources" => ["s"])
    cls(v) = Any[Dict("regex" => "^a\$", "out" => v), M, S]
    want(p) = "Unable to write to $p: circular references are not valid JSON"
    v = Any[1]
    push!(v, v)
    d = Dict{String, Any}("a" => 1)
    d["d"] = Any[(1, d)]
    n = Node(1, nothing)
    n.next = Node(2, n)
    q = Dict{Any, Any}(:x => "a")
    q[:self] = q
    mktempdir() do dir
        out = joinpath(dir, "out.json")
        write(out, "keep")
        new = joinpath(dir, "new.json")
        # through arrays, dictionaries, tuples, and mutable structs, and
        # with keys to convert (the copy contains the copy)
        for x in (cls(v), cls(d), cls(n), cls((1, Any[v])), cls(Parts(0, v)),
                  cls(q), Any[Dict(:regex => "^a\$", :out => "x", :z => d),
                              M, S])
            @test msg(() -> cconv(data = x, json_file = out)) == want(out)
            @test read(out, String) == "keep"
            @test msg(() -> cconv(data = x, json_file = new)) == want(new)
            @test !ispath(new)
        end
        # a complex number, and then a NaN, win over it
        @test msg(() -> cconv(data = cls(Any[v, NaN, 1im]), json_file = new)) ==
              "Unable to write to $new: complex numbers are not valid JSON"
        @test msg(() -> cconv(data = cls(Any[NaN, v]), json_file = new)) ==
              "Unable to write to $new: NaN and Infinity are not valid JSON"
        @test readdir(dir) == ["out.json"]             # no temporary file
        # a value met twice, but not within itself, is written twice
        shared = Dict("k" => "v")
        @test cconv(data = cls(Any[shared, Parts(shared, shared)]),
                    json_file = new) == new
        @test JSON.parsefile(new)[1]["out"] ==
              [shared, Dict("a" => shared, "b" => shared)]
        # an immutable view of a vector that holds the view (round 5)
        w = Any[nothing]
        w[1] = view(w, :)
        for x in (cls(w[1]), cls((1, w[1])), cls(Parts(0, w[1])))
            @test msg(() -> cconv(data = x, json_file = out)) == want(out)
            @test read(out, String) == "keep"
        end
        # a bits collection whose iteration gives itself (round 8)
        for x in (cls(Loop()), cls(LoopDict()), cls((1, Loop())))
            @test msg(() -> cconv(data = x, json_file = out)) == want(out)
            @test read(out, String) == "keep"
        end
        # equal immutable values met twice are written twice
        tu = (1, "a")
        @test cconv(data = cls(Any[tu, (tu, tu)]), json_file = new) == new
        @test JSON.parsefile(new)[1]["out"] == Any[Any[1, "a"],
                                                  Any[Any[1, "a"], Any[1, "a"]]]
        rm(new)
    end
    # converting such data in memory is unchanged
    @test cconv(data = cls(v), dump = true)[1]["out"] === v
    @test cconv(data = cls(v), to = "out", text = "b") == "b"
end

@testset "keys of dictionaries in data are converted to strings" begin
    msg(f) = try f(); "" catch e; e isa ConvertUError ? e.message : "?" end
    allstr(x) = x isa AbstractDict ?
                    all(((k, v),) -> k isa String && allstr(v), x) :
                x isa AbstractVector ? all(allstr, x) : true
    md  = JSON.Object{String, Any}("x" => "label")
    rec = JSON.Object{String, Any}("regex" => "a", "x" => "A")
    sym = JSON.Object{Symbol, Any}(:regex => "a", :x => "A")
    ref = Dict("records" => Any[rec], "metadata" => md, "sources" => "s")
    r1  = "a record cannot have a `metadata` or `sources` key"
    # a record with Symbol keys works like the one with String keys, in the
    # validator, the conversion, and the writer; so do the keys of a
    # dictionary `data`, of `metadata`, and of the entries of a vector
    for x in (Dict("records" => Any[sym], "metadata" => md, "sources" => "s"),
              Dict(:records => Any[sym], :metadata => md, :sources => "s"),
              Dict("records" => Any[Dict(:regex => "a", "x" => "A")],
                   "metadata" => Dict(:x => "label"), "sources" => "s"),
              Any[sym, Dict(:metadata => Dict(:x => "label")),
                  Dict(:sources => ["s"])])
        @test check_classification(x)
        @test cconv(data = x, to = "x", text = ["a", "b"]) == ["A", "b"]
        @test cconv(data = x, dump = true) == cconv(data = ref, dump = true)
        @test cconv(data = x, info = true) == cconv(data = ref, info = true)
        @test allstr(cconv(data = x, info = true))
        @test allstr(cconv(data = x, dump = true))
    end
    @test collect(keys(sym)) == [:regex, :x]           # `data` is not changed
    # verify5/sym.jl: a record `Dict(:metadata => 1)` of the dictionary shape
    # is a record with a `metadata` key (it was accepted and written as a
    # second `metadata` entry); in a vector, it is the `metadata` entry
    d = Dict("records" => Any[Dict("regex" => "a", "x" => "A"),
                              Dict(:metadata => 1)],
             "metadata" => Dict("x" => "label"), "sources" => "s")
    @test msg(() -> check_classification(d)) == r1
    @test msg(() -> cconv(data = d, to = "x", text = "a")) == r1
    @test msg(() -> cconv(data = d, info = true)) == r1
    @test check_classification(Any[rec, Dict(:metadata => md),
                                   Dict(:sources => "s")])
    # other keys and nested dictionaries; the order of an ordered
    # dictionary is kept in the file
    num = Any[Dict("regex" => "a", 1 => "one",
                   :nested => Dict(:inner => Any[Dict(:deep => 1)])),
              Dict("metadata" => md), Dict("sources" => ["s"])]
    @test cconv(data = num, to = "1", text = "a") == "one"
    mktempdir() do dir
        f, g = joinpath(dir, "sym.json"), joinpath(dir, "str.json")
        cconv(data = ref, json_file = g)
        @test cconv(data = Dict(:records => Any[sym], :metadata => md,
                                :sources => "s"), json_file = f) == f
        @test read(f) == read(g)
        cconv(data = num, json_file = f)
        back = JSON.parsefile(f)
        @test back[1]["nested"]["inner"][1]["deep"] == 1 && allstr(back)
        @test msg(() -> cconv(data = d, json_file = joinpath(dir, "n.json"))) ==
              r1
        @test !ispath(joinpath(dir, "n.json"))
        # two keys of one dictionary that give the same string
        old = joinpath(dir, "old.json")
        write(old, "keep")
        S = Dict("sources" => ["s"])
        for (k, x) in (
                ("x", Dict("records" => Any[Dict(:regex => "a", :x => "A",
                                                 "x" => "B")],
                           "metadata" => md, "sources" => "s")),
                ("records", Dict(:records => Any[rec], "records" => Any[rec],
                                 "metadata" => md, "sources" => "s")),
                ("x", Any[rec, Dict("metadata" => Dict(:x => "l", "x" => "m")),
                          S]),
                ("metadata", Any[rec, Dict(:metadata => md, "metadata" => md),
                                 S]),
                ("deep", Any[Dict("regex" => "a",
                                  "x" => Any[1, (Dict(:deep => 1,
                                                      "deep" => 2),)]),
                             Dict("metadata" => md), S]),
                ("1", Any[Dict("regex" => "a", 1 => "one", "1" => "uno"),
                          Dict("metadata" => md), S]),
                # string keys given twice (round 5)
                ("regex", Dict("records" => Any[Base.ImmutableDict(
                                   "regex" => "^b\$", "x" => "A",
                                   "regex" => "^a\$")],
                               "metadata" => md, "sources" => "s")),
                ("x", Any[rec, Dict("metadata" =>
                                    Base.ImmutableDict("x" => "l",
                                                       "x" => "m")), S]),
                # a `JSON.Object` made from pairs keeps a repeated key
                # (round 6)
                ("regex", Dict("records" => Any[JSON.Object(
                                   "regex" => "^a\$", "x" => "A",
                                   "regex" => "^b\$")],
                               "metadata" => md, "sources" => "s")),
                ("x", Any[rec, Dict("metadata" =>
                                    JSON.Object("x" => "l", "x" => "m")), S]),
                # a dictionary in an array of a bits type (round 6)
                ("x", Any[Dict("regex" => "a", "z" => [Repeated(1)]),
                          Dict("metadata" => md), S]),
                ("x", Any[Dict("regex" => "a", "z" => [(Repeated(1),)]),
                          Dict("metadata" => md), S]))
            want = "the key `$k` appears twice in one object"
            @test msg(() -> check_classification(x)) == want
            @test msg(() -> cconv(data = x, to = "x", text = "a")) == want
            @test msg(() -> cconv(data = x, info = true)) == want
            @test msg(() -> cconv(data = x, dump = true)) == want
            @test msg(() -> cconv(data = x, json_file = old)) == want
            @test read(old, String) == "keep"
        end
        @test sort(readdir(dir)) == ["old.json", "str.json", "sym.json"]
    end
    # a container that contains itself is searched once
    v = Any[]
    push!(v, v)
    c = Any[Dict(:regex => "a", :x => "A", :self => v),
            Dict(:metadata => md), Dict(:sources => "s")]
    @test check_classification(c)
    @test cconv(data = c, to = "x", text = "a") == "A"
    # with keys to convert, each container is copied once, and a reference
    # back to a container leads to its copy (verify6/jl/t.jl); `data` is not
    # changed
    q = Dict{Any, Any}(:x => "a")
    q[:self] = q
    w = Any[Dict(:k => 1)]
    push!(w, w)
    t = Any[q]
    push!(t, (t, Set([1])))
    c = Any[Dict("regex" => "a", "x" => "A", "z" => q, "w" => w, "w2" => w,
                 "t" => t, "v" => v),
            Dict("metadata" => md), Dict("sources" => "s")]
    @test check_classification(c)
    @test cconv(data = c, to = "x", text = "a") == "A"
    a = cconv(data = c, dump = true)[1]
    @test a !== c[1] && a["v"] === v                   # `v` needs no change
    z = a["z"]
    @test z isa JSON.Object && z["self"] === z && z["x"] == "a"
    @test sort(collect(keys(z))) == ["self", "x"]
    @test a["w"] === a["w2"] && a["w"][2] === a["w"]
    @test a["w"][1] == Dict("k" => 1) && a["w"][1] isa JSON.Object
    @test a["t"][1] === z && a["t"][2][1] === a["t"] &&
          a["t"][2][2] == Set([1])
    @test q[:self] === q && Set(keys(q)) == Set([:x, :self])
    @test w[2] === w && collect(keys(w[1])) == [:k]
    @test t[2][1] === t && t[1] === q
    @test c[1]["z"] === q && c[1]["w"] === w && c[1]["t"] === t
    # a lazy vector of records is read once: the records found to change are
    # the ones converted (round 7)
    mktempdir() do dir
        f = joinpath(dir, "lazy.json")
        lz(dup) = Dict("records" => Rows(dup), "metadata" => Dict("x" => "l"),
                       "sources" => "s")
        @test check_classification(lz(false))
        @test cconv(data = lz(false), to = "x", text = ["a", "b"]) == ["A", "b"]
        @test cconv(data = lz(false), json_file = f) == f
        @test cconv(json_file = f, to = "x", text = ["a", "b"]) == ["A", "b"]
        want = "the key `regex` appears twice in one object"
        @test msg(() -> check_classification(lz(true))) == want
        @test msg(() -> cconv(data = lz(true), to = "x", text = "a")) == want
        @test msg(() -> cconv(data = lz(true), json_file = f)) == want
        @test cconv(json_file = f, to = "x", text = ["a", "b"]) == ["A", "b"]
        # a reshaped (2-D) view of a lazy vector (round 8)
        rs = Dict("records" => Any[Dict("regex" => "a", "x" => "A",
                                        "m" => reshape(Rows(false), 1, 1))],
                  "metadata" => Dict("x" => "l"), "sources" => "s")
        @test check_classification(rs)
        m = cconv(data = rs, dump = true)[1]["m"]
        @test size(m) == (1, 1) && m[1, 1] == Dict("regex" => "^a\$",
                                                   "x" => "A")
        # arrays of tuples of numbers hold no dictionary
        tu = Any[Dict("regex" => "a", "x" => "A",
                      "t" => [(i, i + 1) for i in 1:3]),
                 Dict("metadata" => md), Dict("sources" => "s")]
        @test check_classification(tu)
        @test cconv(data = tu, json_file = f) == f
        @test JSON.parsefile(f)[1]["t"] == [[1, 2], [2, 3], [3, 4]]
    end
    # an IdSet keeps equal but distinct members (round 8)
    ia, ib = Dict(:x => 1), Dict(:x => 1)
    ids = Base.IdSet{Any}()
    push!(ids, ia, ib)
    a = cconv(data = Any[Dict("regex" => "a", "x" => "A", "g" => ids),
                         Dict("metadata" => md), Dict("sources" => "s")],
              dump = true)[1]
    @test a["g"] isa Base.IdSet && length(a["g"]) == 2
    @test all(m -> m == Dict("x" => 1) && m isa JSON.Object, a["g"])
    # Distinct declared types can share one child, including when a second
    # field's type has to change. Check the actual written array as well.
    mktempdir() do dir
        file = joinpath(dir, "members.json")
        for child in (ia, ib), multi in (false, true)
            left, right = if multi
                (NamedTuple{(:child, :n), Tuple{typeof(ia), Any}}((ia, 1)),
                 (child = child, n = 1))
            else
                (NamedTuple{(:child,), Tuple{Any}}((ia,)), (child = child,))
            end
            members = push!(Base.IdSet{Any}(), left, right)
            data = Any[Dict("regex" => "a", "g" => members, "ref" => ia),
                       Dict("metadata" => md), Dict("sources" => "s")]
            @test length(members) == 2 && left !== right
            row = cconv(data = data, dump = true)[1]
            @test row["g"] isa Base.IdSet && length(row["g"]) == 2
            @test count(m -> m.child === row["ref"], row["g"]) ==
                  (child === ia ? 2 : 1)
            @test cconv(data = data, json_file = file) == file
            written = JSON.parsefile(file)[1]["g"]
            expected = Dict{String, Any}("child" => Dict("x" => 1))
            multi && (expected["n"] = 1)
            @test written == [expected, expected]
            @test haskey(ia, :x) && haskey(child, :x) && length(members) == 2
        end
        # Neither declared field type accepts the new JSON.Object. Refuse
        # both in memory and on disk rather than silently dropping a member.
        members = push!(Base.IdSet{Any}(),
                        NamedTuple{(:child,), Tuple{Dict}}((ia,)),
                        (child = ia,))
        data = Any[Dict("regex" => "a", "g" => members),
                   Dict("metadata" => md), Dict("sources" => "s")]
        want = "distinct IdSet members become identical after key conversion"
        @test length(members) == 2
        @test msg(() -> check_classification(data)) == want
        @test msg(() -> cconv(data = data, info = true)) == want
        @test msg(() -> cconv(data = data, dump = true)) == want
        @test msg(() -> cconv(data = data, to = "x", text = "a")) == want
        write(file, "keep")
        @test msg(() -> cconv(data = data, json_file = file)) == want
        @test read(file, String) == "keep"
        rm(file)
        @test msg(() -> cconv(data = data, json_file = file)) == want
        @test isempty(readdir(dir)) && length(members) == 2
    end
    # a deep nesting of containers to convert does not overflow (round 8)
    deep(n) = (local w = Any[Dict(:k => 1)]; for _ in 1:n; w = Any[w]; end; w)
    dd = Any[Dict("regex" => "a", "x" => "A", "z" => deep(150_000)),
             Dict("metadata" => md), Dict("sources" => "s")]
    @test check_classification(dd)
    @test cconv(data = dd, to = "x", text = "a") == "A"
    z = cconv(data = dd, dump = true)[1]["z"]
    for _ in 1:150_000
        z = only(z)
    end
    @test only(z) isa JSON.Object && only(z) == Dict("k" => 1)
    # the fields of structs are not followed: a reference through one keeps
    # its original target (documented, round 5)
    orig = Dict{Any, Any}(:k => 1)
    orig[:self] = Node(1, orig)
    a = cconv(data = Any[Dict("regex" => "a", "x" => "A", "z" => orig),
                         Dict("metadata" => md), Dict("sources" => "s")],
              dump = true)[1]
    @test a["z"]["k"] == 1 && a["z"]["self"].next === orig
    @test Set(keys(orig)) == Set([:k, :self])
    # a graph that needs no change is used as it is
    p = Dict{String, Any}("x" => "a")
    p["self"] = Any[p, (p,)]
    c2 = Any[Dict("regex" => "a", "x" => "A", "p" => p, "v" => v),
             Dict("metadata" => md), Dict("sources" => "s")]
    @test ConvertU._strkeys(c2) === c2
    @test cconv(data = c2, dump = true)[1] === c2[1]
    # a dictionary met twice is converted once; a cycle is no excuse for two
    # keys that give the same string
    sh = Dict(:k => "v")
    s = ConvertU._strkeys(Any[sh, (sh,), Dict("a" => sh), Set([sh])])
    @test s[1] === s[2][1] === s[3]["a"] === only(s[4])
    @test s[1] == Dict("k" => "v")
    r = Dict{Any, Any}(:x => 1, "x" => 2)
    r[:self] = Any[r]
    @test msg(() -> check_classification(
              Any[Dict("regex" => "a", "z" => r), Dict("metadata" => md),
                  Dict("sources" => "s")])) ==
          "the key `x` appears twice in one object"
end

@testset "safe writes: a temporary file renamed over the destination" begin
    msg(f) = try f(); "" catch e; e isa ConvertUError ? e.message : "?" end
    cls(v) = Any[Dict("regex" => "^a\$", "out" => v),
                 Dict("metadata" => Dict("out" => "value")),
                 Dict("sources" => ["s"])]
    temps(dir) = filter(n -> endswith(n, ".tmp"), readdir(dir))
    # whether a read-only file can be written anyway (e.g., by root), when
    # the permissions are not tested
    function privileged(dir)
        p = joinpath(dir, "probe")
        write(p, "")
        chmod(p, 0o444)
        ok = try close(open(p, "a")); true catch; false end
        rm(p)
        return ok
    end
    mktempdir() do dir
        ref = joinpath(dir, "ref.json")
        cconv(data = cls("new"), json_file = ref)
        txt = read(ref)
        f, new = joinpath(dir, "keep.json"), joinpath(dir, "new.json")
        write(f, "ORIGINAL")
        # (a) a failure after the temporary file was written: the
        # destination is unchanged (or absent), and the temporary file, in
        # the folder of the destination with the whole text, is removed
        seen = String[]
        ConvertU._BEFORE_RENAME[] = function (tmp)
            push!(seen, tmp)
            @test dirname(tmp) == dir
            @test read(tmp) == txt
            error("injected failure")
        end
        try
            @test msg(() -> cconv(data = cls("new"), json_file = f)) ==
                  "Unable to write to $f: injected failure"
            @test read(f, String) == "ORIGINAL"
            @test msg(() -> cconv(data = cls("new"), json_file = new)) ==
                  "Unable to write to $new: injected failure"
            @test !ispath(new)
        finally
            ConvertU._BEFORE_RENAME[] = nothing
        end
        @test length(seen) == 2 && !any(ispath, seen)
        @test startswith(basename(seen[1]), ".keep.json.")
        @test startswith(basename(seen[2]), ".new.json.")
        @test sort(readdir(dir)) == ["keep.json", "ref.json"]
        # without the failure, the same calls write the files
        @test cconv(data = cls("new"), json_file = f) == f
        @test cconv(data = cls("new"), json_file = new) == new
        @test read(f) == read(new) == txt
        @test isempty(temps(dir))
        # a folder is refused, and is left as it is
        sub = joinpath(dir, "folder.json")
        mkdir(sub)
        write(joinpath(sub, "inside"), "x")
        @test startswith(msg(() -> cconv(data = cls("x"), json_file = sub)),
                         "Unable to write to $sub: ")
        @test isdir(sub) && readdir(sub) == ["inside"]
        @test isempty(temps(dir))
        # a long name is written (248 ASCII characters, and 254 bytes in 88
        # characters): the temporary file has the first 50 characters of it
        for name in ("a"^243 * ".json", "中"^83 * ".json")
            p = joinpath(dir, name)
            empty!(seen)
            ConvertU._BEFORE_RENAME[] = tmp -> push!(seen, tmp)
            try
                @test cconv(data = cls("long"), json_file = p) == p
            finally
                ConvertU._BEFORE_RENAME[] = nothing
            end
            @test startswith(basename(only(seen)), "." * first(name, 50) * ".")
            @test cconv(json_file = p, to = "out", text = "a") == "long"
            rm(p)
        end
        @test isempty(temps(dir))
        Sys.isunix() || return
        # (b) a symbolic link is written through: the file it points to is
        # replaced (through a chain of links too), and the link stays a link
        mkdir(joinpath(dir, "real"))
        target = joinpath(dir, "real", "cls.json")
        write(target, "ORIGINAL")
        link, chain = joinpath(dir, "link.json"), joinpath(dir, "chain.json")
        symlink(joinpath("real", "cls.json"), link)
        symlink("link.json", chain)
        empty!(seen)
        ConvertU._BEFORE_RENAME[] = tmp -> push!(seen, tmp)
        try
            @test cconv(data = cls("x"), json_file = link) == link
            @test cconv(json_file = target, to = "out", text = "a") == "x"
            @test cconv(data = cls("y"), json_file = chain) == chain
        finally
            ConvertU._BEFORE_RENAME[] = nothing
        end
        @test length(seen) == 2
        @test all(t -> dirname(t) == joinpath(dir, "real"), seen)
        @test islink(link) && readlink(link) == joinpath("real", "cls.json")
        @test islink(chain) && readlink(chain) == "link.json"
        @test cconv(json_file = link, to = "out", text = "a") == "y"
        @test readdir(joinpath(dir, "real")) == ["cls.json"]
        dangling = joinpath(dir, "dangling.json")     # to a file not yet made
        symlink(joinpath(dir, "real", "made.json"), dangling)
        @test cconv(data = cls("z"), json_file = dangling) == dangling
        @test islink(dangling)
        @test cconv(json_file = joinpath(dir, "real", "made.json"),
                    to = "out", text = "a") == "z"
        loop = joinpath(dir, "loop.json")
        symlink("loop.json", loop)
        @test msg(() -> cconv(data = cls("z"), json_file = loop)) ==
              "Unable to write to $loop: Too many levels of symbolic links"
        @test islink(loop)
        @test isempty(temps(dir)) && isempty(temps(joinpath(dir, "real")))
        # a device, which cannot be replaced, is written directly (no
        # temporary file next to it), also through a link
        @test cconv(data = cls("x"), json_file = "/dev/null") == "/dev/null"
        @test ispath("/dev/null") && !isfile("/dev/null")
        null = joinpath(dir, "null.json")
        symlink("/dev/null", null)
        @test cconv(data = cls("x"), json_file = null) == null
        @test islink(null) && readlink(null) == "/dev/null"
        @test isempty(temps(dir))
        # (d) the permission bits of an existing file are kept; a new file
        # has those of any new file (0o666 less the umask)
        for mode in (0o600, 0o640, 0o604, 0o664, 0o755)
            chmod(f, mode)
            @test cconv(data = cls("m$mode"), json_file = f) == f
            @test filemode(f) & 0o7777 == mode
            @test cconv(json_file = f, to = "out", text = "a") == "m$mode"
        end
        plain, fresh = joinpath(dir, "plain"), joinpath(dir, "fresh.json")
        write(plain, "")
        @test cconv(data = cls("x"), json_file = fresh) == fresh
        @test filemode(fresh) & 0o7777 == filemode(plain) & 0o7777
        # the temporary file that replaces an existing file is owner-only
        # (0o600) while it holds the new text and gets the bits of the file
        # only after it was written and closed; that of a new file has the
        # permissions of any new file (with umask 022: 0o644)
        # (`Base.Cmode_t` exists only on Unix, and this testset is compiled
        # as a whole, so the call is hidden from Windows at parse time)
        umask(m) = @static Sys.isunix() ?
            ccall(:umask, Base.Cmode_t, (Base.Cmode_t,), m) : m
        old = umask(0o022)
        held = Dict{String, UInt16}()
        ConvertU._BEFORE_RENAME[] = function (tmp)
            @test read(tmp, String) == read(ref, String)
            held[tmp] = filemode(tmp) & 0o7777
        end
        try
            for mode in (0o600, 0o644, 0o640, 0o755)
                chmod(f, mode)
                empty!(held)
                @test cconv(data = cls("new"), json_file = f) == f
                @test only(values(held)) == 0o600
                @test filemode(f) & 0o7777 == mode
            end
            empty!(held)
            g = joinpath(dir, "fresh644.json")
            @test cconv(data = cls("new"), json_file = g) == g
            @test only(values(held)) == 0o644
            @test filemode(g) & 0o7777 == 0o644
        finally
            ConvertU._BEFORE_RENAME[] = nothing
            umask(old)
        end
        # a link is followed one hop at a time: a chain of 32 or 40 links
        # is written through; 41 links are too many
        chain = joinpath(dir, "chain")
        mkdir(chain)
        write(joinpath(chain, "l0"), "ORIGINAL")
        for i in 1:41
            symlink("l$(i - 1)", joinpath(chain, "l$i"))
        end
        for n in (32, 40)
            p = joinpath(chain, "l$n")
            @test cconv(data = cls("c$n"), json_file = p) == p
            @test cconv(json_file = joinpath(chain, "l0"), to = "out",
                        text = "a") == "c$n"
        end
        p = joinpath(chain, "l41")
        @test msg(() -> cconv(data = cls("c41"), json_file = p)) ==
              "Unable to write to $p: Too many levels of symbolic links"
        @test cconv(json_file = joinpath(chain, "l0"), to = "out",
                    text = "a") == "c40"
        @test all(i -> islink(joinpath(chain, "l$i")), 1:41)
        @test isempty(temps(chain))
        # the text of a link is joined to its folder as it is, so the system
        # decides: `absent/../victim` (no folder `absent`) and `victim/` (a
        # file `victim`) cannot be written, through a link or directly, and
        # `victim` is unchanged
        victim = joinpath(dir, "victim")
        write(victim, "ORIGINAL")
        for (name, text, why) in
                (("dotdot", joinpath("absent", "..", "victim"), "ENOENT"),
                 ("absdotdot", joinpath(dir, "absent", "..", "victim"),
                  "ENOENT"),
                 ("slash", "victim/", "ENOTDIR"))
            l = joinpath(dir, name)
            symlink(text, l)
            m = msg(() -> cconv(data = cls("x"), json_file = l))
            @test startswith(m, "Unable to write to $l: ") && occursin(why, m)
            @test islink(l) && read(victim, String) == "ORIGINAL"
        end
        for (p, why) in ((joinpath(dir, "absent", "..", "victim"), "ENOENT"),
                         (victim * "/", "ENOTDIR"))
            m = msg(() -> cconv(data = cls("x"), json_file = p))
            @test startswith(m, "Unable to write to $p: ") && occursin(why, m)
            @test read(victim, String) == "ORIGINAL"
        end
        @test !ispath(joinpath(dir, "absent")) && isempty(temps(dir))
        # a path in a folder of devices is written directly: /dev/stdout of
        # a process whose standard output is a file or a pipe, also through
        # a link of the user (the link stays a link)
        child(dest) = """
            using ConvertU
            cconv(data = Any[Dict("regex" => "^a\\\$", "out" => "new"),
                             Dict("metadata" => Dict("out" => "value")),
                             Dict("sources" => ["s"])],
                  json_file = $(repr(dest)))
            """
        jl, project = Base.julia_cmd(), Base.active_project()
        run_child(dest) = (code = child(dest);
                           `$jl --startup-file=no --project=$project -e $code`)
        std, lnk = joinpath(dir, "stdout.txt"), joinpath(dir, "stdout.lnk")
        symlink("/dev/stdout", lnk)
        for dest in ("/dev/stdout", lnk)
            @test success(pipeline(run_child(dest); stdout = std))
            @test read(std) == txt
            @test read(run_child(dest)) == txt         # a pipe
        end
        @test islink(lnk) && readlink(lnk) == "/dev/stdout"
        @test isempty(temps(dir))
        # a link in a folder of devices (here a folder that the test hook
        # makes one, like /proc/self/fd) is not followed: the file it points
        # to is written in place (the same inode, no temporary file), not
        # replaced; a link of the user to it is followed up to it
        devs = joinpath(dir, "devices")
        mkdir(devs)
        file = joinpath(devs, "file.txt")
        write(file, "ORIGINAL")
        fd1, user = joinpath(devs, "fd1"), joinpath(dir, "to_fd1")
        symlink("file.txt", fd1)
        symlink(fd1, user)
        empty!(seen)
        ConvertU._BEFORE_RENAME[] = tmp -> push!(seen, tmp)
        inode = stat(file).inode
        try
            ConvertU._DEVICE_FOLDERS[] = (realpath(devs),)
            for dest in (fd1, user)
                write(file, "ORIGINAL")
                @test cconv(data = cls("new"), json_file = dest) == dest
                @test read(file) == txt && stat(file).inode == inode
            end
            @test isempty(seen)
            ConvertU._DEVICE_FOLDERS[] = ("/dev", "/proc")   # an ordinary
            @test cconv(data = cls("new"), json_file = fd1) == fd1  # folder:
            @test length(seen) == 1 && stat(file).inode != inode  # replaced
        finally
            ConvertU._BEFORE_RENAME[] = nothing
            ConvertU._DEVICE_FOLDERS[] = ("/dev", "/proc")
        end
        @test islink(fd1) && islink(user) && read(file) == txt
        @test isempty(temps(devs))
        # `/dev/../<folder>/<file>` is not in /dev: it is written through a
        # temporary file, which a failure removes (an existing file is
        # unchanged, and no file is created)
        alias(name) = "/dev/.." * joinpath(dir, name)
        a, b = alias("alias.json"), alias("absent.json")
        write(joinpath(dir, "alias.json"), "ORIGINAL")
        empty!(seen)
        ConvertU._BEFORE_RENAME[] = tmp -> (push!(seen, tmp); error("injected"))
        try
            @test msg(() -> cconv(data = cls("new"), json_file = a)) ==
                  "Unable to write to $a: injected"
            @test msg(() -> cconv(data = cls("new"), json_file = b)) ==
                  "Unable to write to $b: injected"
        finally
            ConvertU._BEFORE_RENAME[] = nothing
        end
        @test read(joinpath(dir, "alias.json"), String) == "ORIGINAL"
        @test !ispath(joinpath(dir, "absent.json"))
        @test length(seen) == 2 && all(t -> dirname(t) == dirname(a), seen)
        @test cconv(data = cls("new"), json_file = a) == a
        @test read(joinpath(dir, "alias.json")) == txt
        @test isempty(temps(dir))
        privileged(dir) && return
        # (c) a read-only file is refused and left unchanged
        ro = joinpath(dir, "ro.json")
        write(ro, "ORIGINAL")
        chmod(ro, 0o444)
        m = msg(() -> cconv(data = cls("x"), json_file = ro))
        @test startswith(m, "Unable to write to $ro: ") &&
              occursin("Permission denied", m)
        @test read(ro, String) == "ORIGINAL"
        @test filemode(ro) & 0o7777 == 0o444
        # a writable file in a folder that cannot be written to: no
        # temporary file can be made there, and the file is left unchanged
        locked = joinpath(dir, "locked")
        mkdir(locked)
        g = joinpath(locked, "keep.json")
        write(g, "ORIGINAL")
        chmod(locked, 0o555)
        try
            @test msg(() -> cconv(data = cls("x"), json_file = g)) ==
                  "Unable to write to $g: cannot create a temporary file " *
                  "in its folder: permission denied (EACCES)"
            @test read(g, String) == "ORIGINAL"
            @test readdir(locked) == ["keep.json"]
        finally
            chmod(locked, 0o755)
        end
        @test isempty(temps(dir))
    end
end

@testset "a repeated key keeps its last value; zero-width matches count" begin
    mktempdir() do dir
        f = joinpath(dir, "repeated.json")
        write(f, """[{"regex": "^a\$", "out": "first", "out": "last"}, """ *
                 """{"metadata": {"out": "value"}}, {"sources": ["s"]}]""")
        @test cconv(json_file = f, to = "out", text = "a") == "last"
        @test collect(keys(only(cconv(json_file = f, dump = true)))) ==
              ["regex", "out"]
    end
    c = Any[Dict("regex" => "(?=a)", "out" => "HIT"),
            Dict("metadata" => Dict("out" => "value")),
            Dict("sources" => ["s"])]
    @test cconv(data = c, to = "out", text = ["a", "ba", "b", ""]) ==
          ["HIT", "HIT", "b", ""]
end

end
