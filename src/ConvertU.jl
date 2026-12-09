"""
    ConvertU

From/to classification converter: converts text into a target classification
with a JSON mapping of regular expressions, e.g., country names in English or
French and ISO 3166-1 alpha-2, alpha-3, or numeric codes into any of these or
into the names in Czech, Russian, or Chinese. It can also return the mapping
and its metadata, validate a classification, and write a classification of
your own to a JSON file. Every input is matched in Unicode normalization
form C (NFC) and without leading or trailing whitespace; the first record
whose regular expression matches wins, and an input that matches nothing is
returned unchanged.

A Julia port of rconvertu 1.2.0, corresponding to pyconvertu 1.2.0,
mconvertu 1.0.0, and Stata's `pyconvertu` 1.4.2 and `cconv` 1.1.2; see
[`cconv`](@ref), [`check_classification`](@ref), and
[`ConvertUError`](@ref).
"""
module ConvertU

import JSON
import Unicode

export ConvertUError, cconv, convertu, check_classification, as_dict

include("errors.jl")
include("validate.jl")
include("convert.jl")

end # module ConvertU
