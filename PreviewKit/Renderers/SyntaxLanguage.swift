import Foundation

struct SyntaxLanguage {
    let keywords: Set<String>
    let lineComment: String?
    let hasBlockComments: Bool

    init(fileExtension ext: String) {
        var words: Set<String> = []
        var line: String? = nil
        var block = false

        switch ext.lowercased() {
        case "swift":
            words = [
                "actor", "any", "as", "associatedtype", "async", "await", "break",
                "case", "catch", "class", "continue", "convenience", "default",
                "defer", "deinit", "do", "else", "enum", "extension", "fallthrough",
                "false", "fileprivate", "final", "for", "func", "guard", "if",
                "import", "in", "indirect", "init", "inout", "internal", "is",
                "lazy", "let", "mutating", "nil", "nonmutating", "open", "operator",
                "optional", "override", "precedencegroup", "private", "protocol",
                "public", "repeat", "required", "return", "self", "some", "static",
                "struct", "subscript", "super", "switch", "throw", "throws", "true",
                "try", "typealias", "unowned", "var", "weak", "where", "while"
            ]
            line = "//"
            block = true

        case "js", "jsx", "mjs", "cjs", "ts", "tsx", "vue", "svelte", "astro":
            words = [
                "as", "async", "await", "break", "case", "catch", "class", "const",
                "continue", "debugger", "default", "delete", "do", "else", "enum",
                "export", "extends", "false", "finally", "for", "from", "function",
                "if", "implements", "import", "in", "instanceof", "interface", "let",
                "new", "null", "of", "private", "protected", "public", "return",
                "static", "super", "switch", "this", "throw", "true", "try", "type",
                "typeof", "undefined", "var", "void", "while", "with", "yield"
            ]
            line = "//"
            block = true

        case "py", "pyw":
            words = [
                "and", "as", "assert", "async", "await", "break", "case", "class",
                "continue", "def", "del", "elif", "else", "except", "False",
                "finally", "for", "from", "global", "if", "import", "in", "is",
                "lambda", "match", "None", "nonlocal", "not", "or", "pass",
                "raise", "return", "True", "try", "while", "with", "yield"
            ]
            line = "#"
            block = false

        case "go":
            words = [
                "break", "case", "chan", "const", "continue", "default", "defer",
                "else", "fallthrough", "false", "for", "func", "go", "goto", "if",
                "import", "interface", "map", "nil", "package", "range", "return",
                "select", "struct", "switch", "true", "type", "var"
            ]
            line = "//"
            block = true

        case "rs":
            words = [
                "as", "async", "await", "box", "break", "const", "continue", "crate",
                "dyn", "else", "enum", "extern", "false", "fn", "for", "if", "impl",
                "in", "let", "loop", "match", "mod", "move", "mut", "pub", "ref",
                "return", "self", "Self", "static", "struct", "super", "trait",
                "true", "type", "unsafe", "use", "where", "while"
            ]
            line = "//"
            block = true

        case "java", "kt", "kts", "scala", "cs", "fs", "dart":
            words = [
                "abstract", "as", "async", "await", "boolean", "break", "byte",
                "case", "catch", "char", "class", "companion", "const", "continue",
                "data", "default", "do", "double", "else", "enum", "extends",
                "false", "final", "finally", "float", "for", "fun", "if",
                "implements", "import", "in", "instanceof", "int", "interface",
                "is", "long", "namespace", "new", "null", "object", "open", "override",
                "package", "private", "protected", "public", "return", "sealed",
                "short", "static", "struct", "super", "switch", "this", "throw",
                "throws", "trait", "true", "try", "type", "using", "val", "var",
                "virtual", "void", "when", "while"
            ]
            line = "//"
            block = true

        case "c", "h", "cc", "cpp", "cxx", "hpp", "hh", "m", "mm":
            words = [
                "auto", "bool", "break", "case", "catch", "char", "class", "const",
                "constexpr", "continue", "default", "delete", "do", "double", "else",
                "enum", "explicit", "extern", "false", "float", "for", "goto", "if",
                "inline", "int", "long", "namespace", "new", "nullptr", "operator",
                "private", "protected", "public", "register", "return", "short",
                "signed", "sizeof", "static", "struct", "switch", "template",
                "this", "throw", "true", "try", "typedef", "typename", "union",
                "unsigned", "using", "virtual", "void", "volatile", "while"
            ]
            line = "//"
            block = true

        case "sh", "bash", "zsh", "fish", "csh", "ksh", "tcsh":
            words = [
                "case", "do", "done", "elif", "else", "esac", "export", "fi",
                "for", "function", "if", "in", "local", "readonly", "return",
                "select", "then", "until", "while"
            ]
            line = "#"
            block = false

        case "rb":
            words = [
                "alias", "and", "begin", "break", "case", "class", "def", "do",
                "else", "elsif", "end", "ensure", "false", "for", "if", "in",
                "module", "next", "nil", "not", "or", "redo", "rescue", "retry",
                "return", "self", "super", "then", "true", "undef", "unless",
                "until", "when", "while", "yield"
            ]
            line = "#"
            block = false

        case "php":
            words = [
                "abstract", "and", "as", "break", "case", "catch", "class", "const",
                "continue", "default", "do", "echo", "else", "elseif", "extends",
                "false", "final", "finally", "for", "foreach", "function", "if",
                "implements", "include", "interface", "namespace", "new", "null",
                "or", "print", "private", "protected", "public", "require", "return",
                "static", "switch", "throw", "trait", "true", "try", "use", "while"
            ]
            line = "//"
            block = true

        case "json", "jsonc", "json5", "jsonl":
            words = ["true", "false", "null"]
            line = nil
            block = false

        case "yaml", "yml", "toml", "ini", "conf", "cfg", "properties":
            words = ["true", "false", "null"]
            line = "#"
            block = false

        case "sql":
            words = [
                "add", "alter", "and", "as", "asc", "begin", "by", "case", "column",
                "commit", "create", "delete", "desc", "distinct", "drop", "else",
                "end", "exists", "false", "foreign", "from", "group", "having",
                "if", "in", "index", "inner", "insert", "into", "join", "key",
                "left", "like", "limit", "not", "null", "offset", "on", "or",
                "order", "outer", "primary", "references", "right", "rollback",
                "select", "set", "table", "then", "true", "union", "update",
                "values", "view", "when", "where"
            ]
            line = "--"
            block = true

        case "lua":
            words = [
                "and", "break", "do", "else", "elseif", "end", "false", "for",
                "function", "goto", "if", "in", "local", "nil", "not", "or",
                "repeat", "return", "then", "true", "until", "while"
            ]
            line = "--"
            block = true

        case "r":
            words = [
                "break", "else", "FALSE", "for", "function", "if", "in", "Inf",
                "NA", "NaN", "next", "NULL", "repeat", "return", "TRUE", "while"
            ]
            line = "#"
            block = false

        case "hs", "lhs":
            words = [
                "case", "class", "data", "default", "deriving", "do", "else",
                "if", "import", "in", "instance", "let", "module", "newtype",
                "of", "then", "type", "where"
            ]
            line = "--"
            block = true

        case "ex", "exs", "erl", "hrl", "clj", "cljs", "edn":
            words = [
                "case", "catch", "def", "defmodule", "defp", "do", "else", "end",
                "fn", "for", "if", "import", "let", "receive", "require", "try",
                "unless", "when"
            ]
            line = "#"
            block = false

        case "vim":
            words = [
                "augroup", "autocmd", "call", "else", "elseif", "endfunction",
                "endif", "endfor", "endwhile", "for", "function", "if", "let",
                "return", "set", "while"
            ]
            line = "\""
            block = false

        case "ps1", "psm1", "bat", "cmd":
            words = [
                "begin", "break", "catch", "continue", "do", "else", "elseif",
                "end", "exit", "filter", "finally", "for", "foreach", "function",
                "if", "in", "param", "process", "return", "switch", "throw", "try",
                "until", "while"
            ]
            line = "#"
            block = true

        default:
            words = []
            line = nil
            block = false
        }

        keywords = words
        lineComment = line
        hasBlockComments = block
    }
}
