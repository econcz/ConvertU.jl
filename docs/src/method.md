# [How Matching Works](@id how-matching-works)

## [In Plain Terms](@id in-plain-terms)

`cconv()` converts each input string in four steps:

1. **Clean copy.** The input is put into Unicode normalization form C (NFC) and stripped of leading and trailing whitespace: the characters Python's `str.strip()` removes (U+0009–U+000D, U+001C–U+0020, U+0085, U+00A0, U+1680, U+2000–U+200A, U+2028, U+2029, U+202F, U+205F, U+3000), which include U+001C–U+001F, U+2028, and U+2029, unlike Julia's `isspace()`. Decomposed accents (`e` followed by U+0301) and padding therefore give the same result as the composed, trimmed text.
2. **Patterns.** Every record with a non-empty `regex` and the field `to` is compiled case-insensitively (`Regex(p, "i")`, a PCRE2 pattern with Unicode `\w`, `\W`, and `\s`) and without a multiline flag, so `^` and `$` anchor the whole input. Named characters `\N{NAME}` of Python's `re`, which PCRE lacks, are first written as code points (`\uHHHH`) with the table of mconvertu, `data/unicode_names.txt` (Latin, Greek, and Cyrillic letters, punctuation, and currency and letterlike symbols; the name in any case, without outer spaces). As in Python, `i`, `I`, `İ`, and `ı` match each other. Use `(?-i:İ)` to require the dotted capital. A word character (`\w`) is a letter, a number, or an underscore. A pattern that does not compile, e.g., one with an unknown name, is skipped without notice.
3. **First match wins.** The records are tried in the order of the file; the value of the field `to` of the first record whose pattern matches is returned (the input itself if that value is `null`). A pattern that PCRE cannot finish matching on an input (its match limit is exceeded, e.g., by catastrophic backtracking on a long string) does not match that input; the call goes on and issues one warning ([Warnings and Troubleshooting](@ref warnings-and-troubleshooting)).
4. **Unmatched input.** An input that matches nothing is returned unchanged, not normalized or trimmed. `missing` and `nothing` are kept, and a string that is not valid UTF-8 is never matched.

Three properties matter most in practice:

- **The order of the records matters.** The first matching record wins, so a broad pattern placed early takes the inputs of the records after it. In the bundled classification, every code and every name in the seven languages matches exactly one record, also decomposed and padded.
- **Unmatched text passes through.** The output can mix converted values and unconverted inputs; compare it with the values of the field (e.g., from `dump = true`) to find the inputs that were not converted ([Example 3](@ref 3-accents-padding-and-unmatched-text)).
- **The patterns are Python `re` patterns** in every version: Julia and R run them with PCRE2 (with named characters `\N{NAME}` written as code points; Julia's `Regex` is always PCRE2, and rconvertu always sets `perl = TRUE`, so nothing has to be switched on), Stata's `cconv` with ICU, and MATLAB after a translation. A classification meant for all versions should use the portable subset described in [The Classification Format](@ref the-classification-format).

## [The Bundled Classification](@id the-bundled-classification)

`data/classification.json` is the ISO 3166-1 list of countries and territories (250 records), the same file as the default classification of the Python, R, MATLAB, and Stata versions; `ConvertU.default_json()` returns its path:

| Field | Content | Recognized as input |
|:---|:---|:---|
| `iso2` | alpha-2 code, e.g., `"AF"` | yes |
| `iso3` | alpha-3 code, e.g., `"AFG"` | yes |
| `isoN` | numeric code, three digits as text, e.g., `"004"` (empty for Kosovo) | yes |
| `name_en` | English short name, e.g., `"Afghanistan"` | yes |
| `name_fr` | French short name, e.g., `"Afghanistan (l')"` | yes |
| `name_es` | Spanish short name, e.g., `"Afganistán"` | yes |
| `name_ru`, `name_cs` | Russian and Czech short names, e.g., `"Афганистан"` and `"Afghánistán"` | yes |
| `name_ar`, `name_zh` | Arabic and Chinese short names, e.g., `"أفغانستان"` and `"阿富汗"` | yes |

The regular expressions take the three codes and the names in all seven languages: English, French, Spanish, Russian, Czech, Arabic, and Chinese (with common variants such as *Ivory Coast*, *Burma*, or *Holland*). Every name field is thus recognized as input and available as output. The metadata describe the fields, and the four sources are listed by `info = true` ([Example 4](@ref 4-metadata-and-records-info-and-dump)). Five ancillary classifications in the same format are in the same folder and are read with `json_file`: `iso0639-2_all.json` (ISO 639 languages, 487 records), `iso4217-2026_all.json` (ISO 4217 currencies, 182), `isogroups-un_m49.json` (regions of the United Nations M49 standard, 251), `isogroups-imf_weo.json` (country groups of the International Monetary Fund, 196), and `isogroups-eu_ea.json` (European Union and euro area, 28). Their codes and their names in the seven languages are recognized in the same way; `joinpath(dirname(ConvertU.default_json()), "iso4217-2026_all.json")` gives the path of one.

## [The Classification Format](@id the-classification-format)

A classification is a JSON array of records, each with a `regex` and any other fields, followed by one `metadata` object (descriptions of the fields) and one `sources` array:

```json
[
  {
    "regex": "^(.*afgh.*|\\s*AFG\\s*|\\s*AF\\s*|\\s*004\\s*)$",
    "iso2": "AF",
    "iso3": "AFG",
    "isoN": "004",
    "name_en": "Afghanistan",
    "name_fr": "Afghanistan (l')"
  },
  {
    "metadata": {
      "iso3": "ISO 3166-1 alpha-3 code",
      "name_en": "English short name"
    }
  },
  {
    "sources": [
      "[https://www.iso.org/obp/ui/#search](ISO 3166-1)"
    ]
  }
]
```

- **Records.** Only `regex` has a meaning; the other fields are the classifications to convert into. A record without the field `to` is skipped for that conversion.
- **Metadata and sources.** Exactly one of each (an element with a `metadata` or `sources` key is one of them, so a record cannot have such a key); `check_classification()` checks the structure ([Example 7](@ref 7-validating-a-classification-check_classification)), and `cconv()` checks `data` with the same rules.
- **Portable patterns.** For a file that works alike in all versions, write the characters themselves (a literal `é`, `č`, `я`, or `中`) rather than `\xe9`, `\u00e9`, or `\N{...}` escapes (PCRE has no `\u`), `[0-9]` rather than `\d`, and a written-out class such as `[^a-z0-9_À-ɏͰ-ӿḀ-ỿ]` rather than `\W` or `\b`, as in the bundled files; look-aheads such as `(?!...)` work in every version (Julia's `Regex` is always PCRE2, and rconvertu always uses PCRE2 in R), and the bundled patterns stay within 2,045 bytes. For older versions, use `[iIİı]` to match all four forms of `i`. Unicode versions can differ on newly assigned letters, and special case folds vary (ICU matches `ß` with `ss` and the ligature U+FB06 with `st`). For portable patterns, use numbered groups instead of `(?P<name>...)` and literal letters instead of Python's octal escapes.

`cconv(data = ..., json_file = ...)` writes the file as Python's `json.dump(..., ensure_ascii=False, indent=2)` does (UTF-8, quotes and backslashes escaped, no final newline), so a regular expression needs no extra escaping ([Example 6](@ref 6-writing-and-reading-a-classification-file-json_file)); the bundled classification files are reproduced byte for byte. Numbers keep their value, but JSON.jl spells some differently (`1.0e-8` for Python's `1e-08`, `1.0e20` for `1e+20`), and `NaN`, `Inf`, and `-Inf`, which JSON lacks, cannot be written: a `NaN` or an infinite number anywhere in `data` throws `Unable to write to …: NaN and Infinity are not valid JSON`; nor can a complex number (`Unable to write to …: complex numbers are not valid JSON`, also when it has a `NaN` part; this message wins over that for a `NaN` anywhere) or a value that contains itself, e.g., a vector that holds itself, a view of a vector that holds the view, or a collection whose iteration gives the collection itself (`Unable to write to …: circular references are not valid JSON`; JSON.jl would write the inner reference as `null`). These values are searched for anywhere in `data`, also in the fields of structs (which JSON.jl writes as objects of their fields), at any depth. The JSON text is built first, so a value that cannot be written throws before anything is written. The text is then written to a new temporary file in the folder of the destination, which is renamed over the destination in one step: a failed write — a value that cannot be written, or an error in writing, closing, or renaming, e.g., a full disk — leaves an existing file unchanged (or creates none) and leaves no temporary file. A symbolic link is written through (the file it points to is replaced, and the link stays a link): a chain of up to 40 links (more throw `Unable to write to …: Too many levels of symbolic links`) is followed one link at a time, by the text of each link, which is joined to the folder of the link without resolving `..` or dropping a final `/`, so the system decides: a link to `absent/../file` without a folder `absent`, or to `file/`, fails and leaves `file` unchanged. An existing file keeps its permission bits: the temporary file is created owner-only (0600) and gets them only after it was written and closed, so the staged text gets no broader group or other access than the destination (a new file has the permissions of any new file). A file that cannot be written to (e.g., read-only) is refused, as renaming over it would bypass its permissions; the folder must allow a new file to be created. A path in a folder of devices, `/dev` or `/proc` (the path given or one reached through a link, e.g., `/dev/stdout`, also when the standard output is redirected to a file, or `/dev/null`; its links are not followed further, so the file behind `/dev/stdout` is written to, not replaced), and a named pipe, which cannot be replaced, are written directly, and an error in writing or closing them throws `Unable to write to …: …` too; `/dev/../<file>` is not in `/dev` (its folder is `/`). Elements that are not dictionaries (e.g., numbers, strings, `nothing`, or vectors) are left out of the file. A `sources` entry given as one string is written as an array of one string. A classification file must be UTF-8: a file that is not throws `Invalid JSON in …: not valid UTF-8`; a file with the tokens `NaN`, `Infinity`, or `-Infinity`, which are not JSON, throws `Invalid JSON in …:` followed by the error of JSON.jl.
