# ConvertU.jl — From/to Classification Converter

[![Stable](https://img.shields.io/badge/docs-stable-blue.svg)](https://econcz.github.io/ConvertU.jl/stable/)
[![Dev](https://img.shields.io/badge/docs-dev-blue.svg)](https://econcz.github.io/ConvertU.jl/dev/)
[![CI](https://github.com/econcz/ConvertU.jl/actions/workflows/CI.yml/badge.svg?branch=main)](https://github.com/econcz/ConvertU.jl/actions/workflows/CI.yml?query=branch%3Amain)
[![Coverage](https://codecov.io/gh/econcz/ConvertU.jl/branch/main/graph/badge.svg)](https://codecov.io/gh/econcz/ConvertU.jl)

**ConvertU.jl** converts text into a target classification with a JSON mapping of regular expressions: e.g., country names in English, French, Spanish, Russian, Czech, Arabic, or Chinese and ISO 3166-1 alpha-2, alpha-3, or numeric codes into any of these names or codes. It can also return the mapping and its metadata, validate a classification, and write a classification of your own to a JSON file.

Every input is matched in Unicode normalization form C (NFC) and without leading or trailing whitespace; the first record whose regular expression matches wins, and an input that matches nothing is returned unchanged (see [How Matching Works](https://econcz.github.io/ConvertU.jl/stable/method/#how-matching-works) and [Limitations](https://econcz.github.io/ConvertU.jl/stable/troubleshooting/#limitations)).

Version 1.1.0 of ConvertU.jl corresponds to version 1.3.0 of the R package [rconvertu](https://github.com/econcz/rconvertu), version 1.3.0 of the Python package [pyconvertu](https://github.com/econcz/pyconvertu), version 1.2.0 of the MATLAB package `mconvertu`, and Stata's [`pyconvertu`](https://github.com/econcz/stata-pyconvertu) 1.5.0 and [`cconv`](https://github.com/econcz/stata-cconv) 1.2.0: all six share the bundled classifications and give the same results on their codes and on their names in seven languages (see [Correspondence with Other Versions](https://econcz.github.io/ConvertU.jl/stable/versions/#correspondence-with-other-versions)); the [Julia-specific differences](https://econcz.github.io/ConvertU.jl/stable/versions/#julia-specific-differences) are listed in the documentation. Changes between versions are listed in [CHANGELOG.md](CHANGELOG.md).

## Installation

To use the tagged version rather than the version currently in General:

```julia
using Pkg
Pkg.add(url="https://github.com/econcz/ConvertU.jl", rev="v1.1.0")
```

To use a local source checkout instead, run `Pkg.develop(path = "/path/to/ConvertU.jl")` with the folder that contains `Project.toml`.

The package requires Julia ≥ 1.10 and depends on [JSON.jl](https://github.com/JuliaIO/JSON.jl) (≥ 1.8; tested with 1.8.0 and 1.15.0) and the standard library Unicode; the examples in the documentation were run with Julia 1.13.5. Examples 5–7 also load JSON.jl for its ordered dictionary `JSON.Object`; to load it in your own environment, add it with `Pkg.add("JSON")`.

Alternatively, run `conda install -c ilyabolotov julia-convertu=1.1.0`. Start Julia from that environment, then run `pushfirst!(LOAD_PATH, joinpath(ENV["CONDA_PREFIX"], "share", "julia", "convertu"))` before `using ConvertU`.

## Quick Start

The example converts two country names into ISO 3166-1 alpha-3 codes and a padded name into the French short name.

```julia
using ConvertU

# a vector gives a vector, a string gives a string
println(cconv(to = "iso3", text = ["Czech Republic", "Slovakia"]))
println(cconv(to = "name_fr", text = "  Afghanistan "))
```

Output:

```text
["CZE", "SVK"]
Afghanistan (l')
```

`to` names the field to return, here the alpha-3 code (`iso3`) and the French short name (`name_fr`) of the bundled ISO 3166-1 classification. The padding of `"  Afghanistan "` is removed before matching; an input that matches no record would be returned unchanged.

When reading the output, look first at:

- **unconverted inputs**, i.e., values that are not valid codes of the target field: they matched no record, or a record whose value in the target field is `null` ([Example 3](https://econcz.github.io/ConvertU.jl/stable/examples/#3-accents-padding-and-unmatched-text)); for an exact audit, convert into a field that has a distinct, non-null value in every record, such as `iso3`;
- **empty values**: the field is empty in the matched record (the numeric code of Kosovo, [Example 1](https://econcz.github.io/ConvertU.jl/stable/examples/#1-names-and-codes-to-iso-3166-1-codes)).

## Documentation

The [documentation](https://econcz.github.io/ConvertU.jl/stable/) describes the method, the examples and every argument:

- [How Matching Works](https://econcz.github.io/ConvertU.jl/stable/method/)
- [Examples](https://econcz.github.io/ConvertU.jl/stable/examples/)
- [User Reference](https://econcz.github.io/ConvertU.jl/stable/reference/)
- [Troubleshooting and Limitations](https://econcz.github.io/ConvertU.jl/stable/troubleshooting/)
- [Differences and Changes](https://econcz.github.io/ConvertU.jl/stable/versions/)
- [Citing and License](https://econcz.github.io/ConvertU.jl/stable/citing/)
- [API](https://econcz.github.io/ConvertU.jl/stable/api/) (docstrings)

## Citing

If you use ConvertU.jl in your work, please cite the version of the package you used (`pkgversion(ConvertU)`):

ConvertU.jl, version 1.1.0: From/to Classification Converter [Julia package]. [Source repository](https://github.com/econcz/ConvertU.jl).

```bibtex
@manual{convertujl,
  title   = {{ConvertU.jl}: From/to Classification Converter},
  author  = {Bolotov, I.},
  note    = {Julia package version 1.1.0},
  url     = {https://github.com/econcz/ConvertU.jl}
}
```

## License

MIT License — see the [LICENSE](LICENSE) file.
