# [User Reference](@id user-reference)

The docstrings (`?cconv`, `?check_classification`, and `?ConvertUError` in the Julia REPL) describe every function and argument; this section summarizes them.

## [Conversion: `cconv` and `convertu`](@id conversion-cconv-and-convertu)

```julia
cconv(; data = nothing, json_file = nothing, info = false, dump = false,
      to = nothing, text = String[])
```

Convert text into a target classification, or return the metadata or the records of the classification. `convertu` is an alias of `cconv`, as in pyconvertu, rconvertu, and mconvertu, and the keywords correspond by name to the arguments of `cconv()` in these packages.

**Keywords:**

`data` : *AbstractVector*, *AbstractDict*, or `nothing`, default = `nothing` \
A classification supplied directly, in either shape that `check_classification()` accepts, and checked with its rules and messages: the layout of a classification file (records, one `metadata`, and one `sources` entry) or a dictionary with the keys `records`, `metadata`, and `sources`, which is used as its records followed by the `metadata` and `sources` entries (a record cannot have a `metadata` or `sources` key: in the vector, such an element is the `metadata` or `sources` entry). The keys of every dictionary in `data` (a dictionary `data`, the records, the `metadata` and `sources` entries, and the dictionaries nested in them) are first converted to strings with `string(k)`, so the checks, the conversion, and the writer see the same keys: `Dict(:regex => "a", :x => "A")` is the record `Dict("regex" => "a", "x" => "A")`; two keys of one dictionary that give the same string, e.g., `:x` and `"x"`, throw `` the key `x` appears twice in one object ``; a dictionary that contains itself is copied once, and the copy contains the copy (`data` itself is never changed). Without `json_file`, `data` is used for the conversion; with `json_file`, it is written to that file in the layout of a classification file, and the path is returned: after `info` and `dump` are checked as flags, writing is all the call does (no conversion; `to` and `text` are not used). A complex number anywhere in `data`, also in a field of a struct, cannot be written (`Unable to write to …: complex numbers are not valid JSON`, also for one with a `NaN` part, and also when a `NaN` comes before it), nor can a `NaN` or an infinite number (`Unable to write to …: NaN and Infinity are not valid JSON`) or a value that contains itself (`Unable to write to …: circular references are not valid JSON`); all are thrown before anything is written, and converting with such values in memory is not affected. The file is written through a temporary file in its folder, which is renamed over it, so a failed write leaves an existing file unchanged ([The Classification Format](@ref the-classification-format)). Elements that are not dictionaries are ignored and left out of a written file. A `sources` entry given as one string is used as a vector of one string.

`json_file` : *AbstractString* or `nothing`, default = `nothing` \
Path of a classification JSON file in UTF-8 (a leading `~` is the home folder); the bundled `classification.json` (`ConvertU.default_json()`) by default (five ancillary classifications are in the same folder, see [The Bundled Classification](@ref the-bundled-classification)). Read when `data` is not supplied.

`info` : *Bool*, default = `false` \
Return the `metadata` and `sources` entries. No conversion. It takes precedence over `dump`. `true`, `false`, `1`, and `0` are accepted.

`dump` : *Bool*, default = `false` \
Return the records (without the `metadata` and `sources` entries). No conversion. `true`, `false`, `1`, and `0` are accepted.

`to` : *AbstractString* \
The field to return from the matched record, e.g., `"iso3"`: a non-empty string, required unless `info` or `dump` is set or `data` is written to `json_file`. Records without this field are skipped; if no record has it, the text is returned unchanged.

`text` : *AbstractString*, *AbstractVector* of strings, `missing`, or `nothing`, default = `String[]` \
The text to convert: a string gives a string, a vector gives a vector of the same length (`missing` and `nothing` elements are kept), `missing` gives `missing`, and `nothing` gives `String[]`.

**Returns:** with `info = true` or `dump = true`, a `Vector{Any}` of dictionaries (`JSON.Object`s, which keep the order of the keys, when read from a file; a `sources` given in `data` as one string comes back from `info` as a vector of one string, a `Vector{Any}`, as `"sources": ["src"]` is read from a file); with `data` and `json_file`, the path of the written file (a `String`); otherwise the converted `String` or vector (a `Vector{String}`, or, e.g., a `Vector{Union{Missing, String}}` if `text` contains `missing`). The value of the field is returned as text (a JSON number as its string, e.g., `"203"`), and a JSON `null` returns the input.

## [Validation: `check_classification`](@id validation-check_classification)

```julia
check_classification(x)
```

Validate a classification, e.g., one read with `JSON.parsefile()`, as `check_classification()` does in pyconvertu, rconvertu, and mconvertu. Two shapes are accepted:

- a vector of records with one `metadata` and one `sources` entry (the layout of a classification file);
- a dictionary with the keys `records`, `metadata`, and `sources`.

`metadata` must be a non-empty dictionary, `sources` a non-empty vector of strings (or a single string), `records` a non-empty vector, no record may have a `metadata` or `sources` key (in the vector, an element with such a key is the `metadata` or `sources` entry, so the rule concerns the records of a dictionary), and at least one record must have a non-empty `regex`; no other keys are enforced, and elements that are not dictionaries are allowed (`cconv()` ignores them and leaves them out of a written file). The keys of every dictionary in `x` are first converted to strings with `string(k)` (two keys of one dictionary that give the same string, e.g., `:x` and `"x"`, throw `` the key `x` appears twice in one object ``). The same rules, with the same messages, apply to `data` in `cconv()`. Returns `true` or throws a `ConvertUError` whose message names the first failed check ([Warnings and Troubleshooting](@ref warnings-and-troubleshooting)).

## [Errors: `ConvertUError`](@id errors-convertuerror)

```julia
ConvertUError(message = "An error occurred in ConvertU"; code = nothing)
```

The exception thrown for invalid inputs and for files that cannot be read or written, with the fields `message` and `code`; `as_dict(e)` returns `Dict("error" => message, "code" => code)`, and `showerror` prints *ConvertUError: message* (followed by *[Code: code]* if `code` is set). The functions of the package leave `code` as `nothing`. It is the counterpart of `ConvertUError` in pyconvertu, of the condition class `convertuError` in rconvertu, and of the error identifier `convertu:error` in mconvertu. It can be caught selectively with `try … catch e; e isa ConvertUError || rethrow(); … end` ([Example 7](@ref 7-validating-a-classification-check_classification)).

```julia
using ConvertU

# a ConvertUError thrown by cconv() (`code` is nothing)
try
    cconv(to = "iso3", text = 1)
catch e
    e isa ConvertUError || rethrow()
    println(as_dict(e))
    showerror(stdout, e); println()
end

# an error with a code, e.g., to pass on a Stata return code
e = ConvertUError("Classification file not found: x.json"; code = 601)
println(as_dict(e)["code"])
showerror(stdout, e); println()
```

Output:

```text
Dict{String, Any}("code" => nothing, "error" => "`text` must be a string, a vector of strings, or nothing")
ConvertUError: `text` must be a string, a vector of strings, or nothing
601
ConvertUError: Classification file not found: x.json [Code: 601]
```
