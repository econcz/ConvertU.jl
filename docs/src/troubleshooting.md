# Troubleshooting and Limitations

## [Warnings and Troubleshooting](@id warnings-and-troubleshooting)

ConvertU.jl issues one warning, for a match that PCRE could not finish; an input that matches nothing is not an error and is returned unchanged, and a record whose `regex` does not compile is skipped without notice. Invalid inputs throw a `ConvertUError`.

### [Warnings](@id warnings)

| Message | Cause and remedy |
|:---|:---|
| PCRE could not finish matching *n* input(s) against a pattern (match limit exceeded); they were treated as not matching it. | PCRE stopped matching an input against a pattern at its match limit (or at its depth or heap limit, or the limit of its JIT stack), typically by catastrophic backtracking on a long input: e.g., a pattern such as `^(.*a.+s.moa*\|.*s.moa.+a.*)$` cannot be finished on 8,000 *a*s (`"a"^8000`), and a call with it returns that input unchanged with this warning; the bundled patterns of version 1.1.0 finish on that input. Such an input does not match that pattern and is tried against the later records, so it is converted by one of them or returned unchanged; *n* counts these inputs, and the warning is issued once per call. Compilation and matching thus fail differently: a pattern that does not compile is skipped for the whole call without notice, one that cannot be finished only for that input. Shorten or clean the input, or simplify the pattern (e.g., fewer nested `.*` and `.+`). |

### [Errors (`ConvertUError`)](@id errors-convertuerror-1)

| Message | Cause and remedy |
|:---|:---|
| the key \`…\` appears twice in one object | Two keys of one dictionary in `data` (or in the argument of `check_classification()`) give the same string when they are converted with `string(k)`, e.g., `:x` and `"x"`, or a key is given twice (e.g., to a `Base.ImmutableDict`, or to the constructor of pairs of `JSON.Object`, which keeps both); the keys of every dictionary are converted before the other checks. |
| distinct IdSet members become identical after key conversion | Two members of a `Base.IdSet` would be identical (`===`) after converting dictionary keys. Use String keys in the shared dictionary, or supply a vector if both entries should be written regardless of identity. |
| \`data\` must be a vector or a dictionary / a dictionary \`data\` needs the keys \`records\`, \`metadata\`, and \`sources\` | `data` (or the argument of `check_classification()`) is neither of the two accepted shapes ([The Classification Format](@ref the-classification-format)), or a dictionary lacks one of the three keys (the keys are looked up exactly after their conversion to strings: `:records` is `"records"`, but `"Records"` is not). |
| exactly one \`metadata\` / exactly one \`sources\` | The vector has no or several `metadata` or `sources` entries. |
| \`metadata\` must be a non-empty dictionary / \`sources\` must be a non-empty vector of strings | The metadata is empty or not a dictionary, or the sources are empty or not strings (a single string is accepted). |
| need at least one record | The classification has no records (or `records` is not a vector). |
| a record cannot have a \`metadata\` or \`sources\` key | A record of the dictionary shape has a `metadata` or `sources` key, which would make it a wrapper (a `metadata` or `sources` entry) in the vector shape. |
| at least one record needs non-empty \`regex\` | No record has a pattern. |
| Classification file not found: … / Unable to read …: … / Invalid JSON in …: … | `json_file` does not exist (or is a folder), cannot be read, is not valid JSON, is not valid UTF-8, or contains `NaN` or `Infinity`; the last two messages end with the error of Julia or JSON.jl, or with *not valid UTF-8*. |
| Mapping JSON must be a list of objects | The file is valid JSON but not an array (e.g., a single record). |
| Unable to write to …: … | The file of `cconv(data = ..., json_file = ...)` cannot be written (e.g., its folder does not exist or does not allow a new file, *cannot create a temporary file in its folder: …*; the file is read-only or a folder; or the disk is full), or a value cannot be written as JSON: a complex number anywhere in `data`, also in a field of a struct (*complex numbers are not valid JSON*, also for one with a `NaN` part or after a `NaN`), `NaN` or `Inf` (also `-Inf`) anywhere in `data` (*NaN and Infinity are not valid JSON*), a value that contains itself (*circular references are not valid JSON*), or a string that is not valid UTF-8 (*a string is not valid UTF-8*); or more than 40 symbolic links lead to the file (*Too many levels of symbolic links*). The text is written to a temporary file in the folder of the destination, owner-only until it is written and closed, which is then renamed over it (a symbolic link is written through, a read-only file is refused, and a path in `/dev` or `/proc`, e.g., `/dev/stdout`, or a named pipe is written directly); after any failure, an existing file is left unchanged, no file is created, and no temporary file is left. |
| \`to\` must be a non-empty string | A conversion was requested without a field, e.g., `to = ""`, no `to`, or a `to` that is not a string (e.g., a `Symbol`). |
| \`text\` must be a string, a vector of strings, or nothing | `text` is of another type, e.g., a number, a tuple, or a vector with a number. |
| \`info\` must be true or false / \`dump\` must be true or false | The flag is not `true`, `false`, `1`, or `0`. |

The checks of `data` in `cconv()` and of `check_classification()` are the same, made in the order of the table. A `json_file` that is not a string throws Julia's own `MethodError`.

## [Limitations](@id limitations)

- **Patterns, not a dictionary.** The conversion is as good as the regular expressions: a misspelling or a variant they do not cover is returned unchanged, and an ambiguous name goes to the record that takes it (*Korea* gives `KOR`, *Congo* gives `COG`). There is no fuzzy matching and no transliteration (*Chekhiya* is returned unchanged).
- **Current countries only.** The bundled classification is the current ISO 3166-1 list. Names of former countries are returned unchanged (*Czechoslovakia*, *Yugoslavia*, *USSR*) or matched to a current country where a pattern takes them (*East Germany* gives `DEU`); check historical data before converting it.
- **Seven languages.** Names are recognized in English, French, Spanish, Russian, Czech, Arabic, and Chinese ([Example 2](@ref 2-names-in-seven-languages)); a name in another language is returned unchanged unless a pattern takes its spelling (*Litauen* gives `LTU`, *Deutschland* is returned unchanged).
- **Normalization.** Only NFC and outer whitespace are normalized; inner whitespace, punctuation, and compatibility forms (e.g., full-width letters) are left to the patterns.
- **Regular-expression dialects.** The same pattern can behave differently in Python's `re`, PCRE2 (R, Julia), ICU (Stata's `cconv`), and MATLAB's `regexp`, e.g., `\b`, `\u` escapes, word characters, or special case folds; the portable subset of [The Classification Format](@ref the-classification-format) avoids most of these differences.
