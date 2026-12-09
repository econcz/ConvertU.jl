using Documenter
using ConvertU

makedocs(;
    sitename = "ConvertU.jl",
    authors = "Ilya Bolotov",
    modules = [ConvertU],
    repo = Remotes.GitHub("econcz", "ConvertU.jl"),
    format = Documenter.HTML(;
        prettyurls = get(ENV, "CI", "false") == "true",
        canonical = "https://econcz.github.io/ConvertU.jl",
        edit_link = "main",
        size_threshold = 400 * 2^10,
    ),
    pages = [
        "Home" => "index.md",
        "How Matching Works" => "method.md",
        "Examples" => "examples.md",
        "User Reference" => "reference.md",
        "Troubleshooting and Limitations" => "troubleshooting.md",
        "Differences and Changes" => "versions.md",
        "Citing and License" => "citing.md",
        "API" => "api.md",
    ],
    checkdocs = :exports,
)

deploydocs(;
    repo = "github.com/econcz/ConvertU.jl",
    devbranch = "main",
)
