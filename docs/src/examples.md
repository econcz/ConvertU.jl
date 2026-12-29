# [Examples](@id examples)

Each example is self-contained; the output shown was produced by running it with ConvertU.jl 1.1.0 (Julia 1.13.5, macOS arm64). The original examples, with the same results, are in the READMEs of pyconvertu, rconvertu, and mconvertu and, as Stata commands, in the help files of `pyconvertu` and `cconv`; the eighth example of pyconvertu, its command-line interface, has no counterpart in ConvertU.jl.

## [1. Names and Codes to ISO 3166-1 Codes](@id 1-names-and-codes-to-iso-3166-1-codes)

Names in English or French and codes of any kind are converted into two of the codes and back into the English name.

```julia
using ConvertU

# input: names in English and French, an alpha-2 and a numeric code
text = ["Czechia", "Slovaquie", "DE", "004", "Kosovo", "Atlantis"]

# results
println(cconv(to = "iso3",    text = text))
println(cconv(to = "isoN",    text = text))
println(cconv(to = "name_en", text = text))
```

Output:

```text
["CZE", "SVK", "DEU", "AFG", "XKX", "Atlantis"]
["203", "703", "276", "004", "", "Atlantis"]
["Czechia", "Slovakia", "Germany", "Afghanistan", "Kosovo*", "Atlantis"]
```

The numeric codes are text with three digits (`"004"`, not `4`). Kosovo has no ISO 3166-1 numeric code, so its `isoN` is empty, and its English name carries the footnote mark of the metadata (`* (Footnotes)`). *Atlantis* matches no record and is returned unchanged.

## [2. Names in Seven Languages](@id 2-names-in-seven-languages)

The names in English, French, Spanish, Russian, Czech, Arabic, and Chinese are output fields, and the regular expressions recognize all of them as input, so a name in one language converts into any other language or into a code.

```julia
using ConvertU

# input: names in English and French
text = ["Germany", "Chine", "United States of America"]

# results
println(cconv(to = "name_cs", text = text))
println(cconv(to = "name_ru", text = text))
println(cconv(to = "name_zh", text = text))

# Spanish, Russian, Czech, Chinese, and Arabic names as input
println(cconv(to = "iso3", text = ["Alemania", "Китай", "Japonsko", "法国", "مصر"]))
```

Output:

```text
["Německo", "Čína", "Spojené státy americké"]
["Германия", "Китай", "Соединённые Штаты Америки"]
["德国", "中华人民共和国", "美利坚合众国（美国）"]
["DEU", "CHN", "JPN", "FRA", "EGY"]
```

*Alemania*, *Китай*, *Japonsko*, *法国*, and *مصر* are Germany, China, Japan, France, and Egypt in Spanish, Russian, Czech, Chinese, and Arabic. A name in another language, e.g., *Deutschland*, is returned unchanged.

## [3. Accents, Padding, and Unmatched Text](@id 3-accents-padding-and-unmatched-text)

The input is matched in NFC without outer whitespace; an input that matches nothing comes back exactly as it was.

```julia
using ConvertU

# input: a decomposed accent with padding (e + U+0301, a tab), composed and
# unaccented spellings, upper case, an unknown name, and an empty string
text = ["  Re\u0301union\t", "Côte d'Ivoire", "Cote d'Ivoire",
        "CÔTE D'IVOIRE", "Atlantis", ""]

# results
println(cconv(to = "iso3", text = text))
println(repr(cconv(to = "iso3", text = " Atlantis ")))
```

Output:

```text
["REU", "CIV", "CIV", "CIV", "Atlantis", ""]
" Atlantis "
```

The unmatched `" Atlantis "` keeps its padding: only the copy that is matched is cleaned.

## [4. Metadata and Records: `info` and `dump`](@id 4-metadata-and-records-info-and-dump)

`info = true` returns the `metadata` and `sources` entries, `dump = true` the records; neither converts anything.

```julia
using ConvertU

# metadata and sources
info = cconv(info = true)
println(collect(keys(info[1]["metadata"])))     # the described fields
println(length(info[2]["sources"]))             # the number of sources

# records
records = cconv(dump = true)
println(length(records))
afg = first(r for r in records if r["iso3"] == "AFG")
println([k => v for (k, v) in afg if k != "regex"])
```

Output:

```text
["* (Footnotes)", "iso2", "iso3", "isoN", "name_ar", "name_cs", "name_en", "name_es", "name_fr", "name_ru", "name_zh"]
4
250
["iso2" => "AF", "iso3" => "AFG", "isoN" => "004", "name_en" => "Afghanistan", "name_fr" => "Afghanistan (l')", "name_es" => "Afganistán", "name_ru" => "Афганистан", "name_cs" => "Afghánistán", "name_ar" => "أفغانستان", "name_zh" => "阿富汗"]
```

The entries and records read from a file are `JSON.Object`s, which keep the order of the keys of the file.

## [5. A Classification of Your Own: `data`](@id 5-a-classification-of-your-own-data)

A classification can be supplied directly, here a vector of two records with a field `region`, the metadata, and the sources.

```julia
using ConvertU, JSON

# classification (a JSON.Object keeps the order of its keys)
regions = [
    JSON.Object("regex" => raw"^(.*czech.*|\s*CZE?\s*)$", "iso3" => "CZE",
                "region" => "Europe"),
    JSON.Object("regex" => raw"^(.*afgh.*|\s*AFG?\s*)$",  "iso3" => "AFG",
                "region" => "Asia"),
    JSON.Object("metadata" => JSON.Object("iso3"   => "ISO 3166-1 alpha-3 code",
                                          "region" => "Continent")),
    JSON.Object("sources" =>
                ["[https://unstats.un.org/unsd/methodology/m49/](UN M49)"]),
]

# results
println(cconv(data = regions, to = "region",
              text = ["Czechia", "AF", "Atlantis"]))
println(cconv(data = regions, to = "iso3",
              text = ["Czech Republic", " cz "]))
```

Output:

```text
["Europe", "Asia", "Atlantis"]
["CZE", "CZE"]
```

A `raw"..."` string keeps the backslashes and the `$` of a pattern as written. The order of the keys matters only when the classification is written to a file (Example 6): a vector of `Dict`s gives the same conversions. A dictionary with the keys `records`, `metadata`, and `sources` (Example 7) is accepted as `data` too.

The country classification has no city rule. In a custom classification, `^istanbul$` matches all four initials. To distinguish `İstanbul` from `Istanbul`, put the rule that requires a dotted capital first.

```julia
using ConvertU

cities = [
    Dict("regex" => raw"^(?-i:İ)stanbul$", "label" => "dotted"),
    Dict("regex" => raw"^istanbul$", "label" => "other"),
    Dict("metadata" => Dict("label" => "Initial")),
    Dict("sources" => ["Example"]),
]
text = ["İstanbul", "Istanbul", "istanbul", "ıstanbul"]
println(cconv(data = cities, to = "label", text = text))
```

Output:

```text
["dotted", "other", "other", "other"]
```

NFC turns `I` followed by a combining dot (U+0307) into `İ`, but `i` followed by the same dot remains two characters. Neither rule consumes the extra dot.

## [6. Writing and Reading a Classification File: `json_file`](@id 6-writing-and-reading-a-classification-file-json_file)

With both `data` and `json_file`, the classification is written to the file and the path is returned; with `json_file` alone, the file is read.

```julia
using ConvertU, JSON

regions = [
    JSON.Object("regex" => raw"^(.*czech.*|\s*CZE?\s*)$", "iso3" => "CZE",
                "region" => "Europe"),
    JSON.Object("regex" => raw"^(.*afgh.*|\s*AFG?\s*)$",  "iso3" => "AFG",
                "region" => "Asia"),
    JSON.Object("metadata" => JSON.Object("iso3"   => "ISO 3166-1 alpha-3 code",
                                          "region" => "Continent")),
    JSON.Object("sources" =>
                ["[https://unstats.un.org/unsd/methodology/m49/](UN M49)"]),
]

# write
f = joinpath(mktempdir(), "regions.json")
cconv(data = regions, json_file = f)

# read
println(cconv(json_file = f, to = "region", text = ["CZE", "Afghanistan"]))
println(read(f, String))
```

Output:

```text
["Europe", "Asia"]
[
  {
    "regex": "^(.*czech.*|\\s*CZE?\\s*)$",
    "iso3": "CZE",
    "region": "Europe"
  },
  {
    "regex": "^(.*afgh.*|\\s*AFG?\\s*)$",
    "iso3": "AFG",
    "region": "Asia"
  },
  {
    "metadata": {
      "iso3": "ISO 3166-1 alpha-3 code",
      "region": "Continent"
    }
  },
  {
    "sources": [
      "[https://unstats.un.org/unsd/methodology/m49/](UN M49)"
    ]
  }
]
```

pyconvertu, rconvertu, and mconvertu write the same bytes, and Stata's `pyconvertu __dump` writes the same layout from data in memory; the file can be read by every version. The keys of a `Dict` would be written in the order of the `Dict`, not in the order in which they were given.

## [7. Validating a Classification: `check_classification`](@id 7-validating-a-classification-check_classification)

`check_classification()` accepts either the vector layout of a classification file or a dictionary with the keys `records`, `metadata`, and `sources`, as `cconv()` does for `data`; it throws a `ConvertUError` for an invalid one.

```julia
using ConvertU, JSON

regions = [
    JSON.Object("regex" => raw"^(.*czech.*|\s*CZE?\s*)$", "iso3" => "CZE",
                "region" => "Europe"),
    JSON.Object("regex" => raw"^(.*afgh.*|\s*AFG?\s*)$",  "iso3" => "AFG",
                "region" => "Asia"),
    JSON.Object("metadata" => JSON.Object("iso3"   => "ISO 3166-1 alpha-3 code",
                                          "region" => "Continent")),
    JSON.Object("sources" =>
                ["[https://unstats.un.org/unsd/methodology/m49/](UN M49)"]),
]

# the vector layout and the dictionary layout
println(check_classification(regions))
println(check_classification(Dict("records"  => regions[1:2],
                                  "metadata" => regions[3]["metadata"],
                                  "sources"  => regions[4]["sources"])))

# an invalid classification: no metadata
try
    check_classification(regions[[1, 2, 4]])
catch e
    e isa ConvertUError || rethrow()
    println(e.message)
end
```

Output:

```text
true
true
exactly one `metadata`
```
