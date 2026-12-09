"""
    ConvertUError(message = "An error occurred in ConvertU"; code = nothing)

The exception thrown for invalid inputs and for files that cannot be read or
written, with the fields `message` and `code` (`as_dict(e)` returns them as
a `Dict`); the counterpart of `ConvertUError` in pyconvertu, of the
condition class `convertuError` in rconvertu, and of the error identifier
`convertu:error` in mconvertu. It is thrown for a malformed classification
(`data` or `check_classification()`), for a classification file that cannot
be found, read, parsed (e.g., one that is not valid UTF-8 or contains `NaN`
or `Infinity`), or written (e.g., data with a complex number, `NaN`, `Inf`,
or a value that contains itself, or a read-only file), and for an invalid
`info`, `dump`, `to`, or `text`. The functions of the package leave `code`
as `nothing`.
It can be caught selectively with
`try … catch e; e isa ConvertUError || rethrow(); … end`. All messages are
listed under “Warnings and Troubleshooting” in the package README.

# Examples
```julia
using ConvertU
try
    cconv(text = "Czechia")             # no `to`
catch e
    e isa ConvertUError || rethrow()
    println(e.message)                  # `to` must be a non-empty string
end
```
"""
struct ConvertUError <: Exception
    message::String
    code::Union{Nothing, Int, String}
end
ConvertUError(message::AbstractString = "An error occurred in ConvertU";
              code = nothing) = ConvertUError(String(message), code)

function Base.showerror(io::IO, e::ConvertUError)
    print(io, "ConvertUError: ", e.message)
    e.code === nothing || print(io, " [Code: ", e.code, "]")
end

"""
    as_dict(e::ConvertUError)

Return the error as a dictionary with the keys `"error"` (the message) and
`"code"` (`nothing` unless a code was given).

# Examples
```julia
using ConvertU
e = ConvertUError("Classification file not found: x.json"; code = 601)
println(as_dict(e)["code"])  # 601
showerror(stdout, e)         # ConvertUError: … not found: x.json [Code: 601]
```
"""
as_dict(e::ConvertUError) = Dict{String, Any}("error" => e.message,
                                              "code"  => e.code)
