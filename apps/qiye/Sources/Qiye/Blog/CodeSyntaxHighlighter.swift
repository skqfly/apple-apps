import SwiftUI

/// Lightweight, offline, zero-dependency syntax highlighter and language detector
/// tailored for technical articles, shell scripts, configs, and scientific computing.
enum CodeSyntaxHighlighter {
    enum Language: String, Sendable {
        case shell = "Shell"
        case python = "Python"
        case swift = "Swift"
        case javascript = "JavaScript"
        case typescript = "TypeScript"
        case json = "JSON"
        case yaml = "YAML"
        case nginx = "Nginx"
        case latex = "LaTeX"
        case matlab = "MATLAB"
        case freefem = "FreeFEM"
        case cFamily = "C / C++"
        case rust = "Rust"
        case go = "Go"
        case sql = "SQL"
        case html = "HTML"
        case css = "CSS"
        case markdown = "Markdown"
        case plain = "Code"
    }

    struct Recognition: Sendable {
        let language: Language
        let displayLabel: String
        let isAutoDetected: Bool
    }

    static func recognize(hint: String, source: String) -> Recognition {
        let trimmedHint = hint.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedHint.isEmpty {
            let mapped = mapHint(trimmedHint)
            let label = mapped == .plain ? trimmedHint : mapped.rawValue
            return Recognition(language: mapped, displayLabel: label, isAutoDetected: false)
        }
        let detected = detectLanguage(from: source)
        return Recognition(
            language: detected,
            displayLabel: detected == .plain ? "代码" : detected.rawValue,
            isAutoDetected: detected != .plain
        )
    }

    private static func mapHint(_ raw: String) -> Language {
        switch raw.lowercased() {
        case "sh", "bash", "zsh", "shell", "console", "terminal", "fish", "ps1", "powershell", "pwsh":
            return .shell
        case "py", "python", "python3":
            return .python
        case "swift":
            return .swift
        case "js", "javascript", "mjs", "cjs", "jsx":
            return .javascript
        case "ts", "typescript", "tsx", "astro":
            return .typescript
        case "json", "jsonc", "jsonl":
            return .json
        case "yaml", "yml", "toml", "ini", "systemd", "service", "conf", "env", "dockerfile", "docker":
            return .yaml
        case "nginx":
            return .nginx
        case "latex", "tex", "math", "katex":
            return .latex
        case "matlab", "octave", "m":
            return .matlab
        case "freefem", "freefem++", "edp":
            return .freefem
        case "c", "h", "cpp", "c++", "cc", "hpp", "cxx", "java", "cs", "csharp":
            return .cFamily
        case "rs", "rust":
            return .rust
        case "go", "golang":
            return .go
        case "sql", "sqlite", "mysql", "postgres", "postgresql":
            return .sql
        case "html", "htm", "xml", "svg", "vue":
            return .html
        case "css", "scss", "less":
            return .css
        case "md", "markdown", "mdx":
            return .markdown
        default:
            return .plain
        }
    }

    static func detectLanguage(from source: String) -> Language {
        let trimmed = source.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .plain }

        if (trimmed.hasPrefix("{") || trimmed.hasPrefix("[")),
           trimmed.contains("\":") {
            return .json
        }
        if trimmed.hasPrefix("$$") || trimmed.hasPrefix("\\[") ||
            containsAny(trimmed, ["\\begin{", "\\end{", "\\frac{", "\\sum_", "\\int_", "\\partial"]) {
            return .latex
        }
        if trimmed.hasPrefix("<!DOCTYPE") || trimmed.hasPrefix("<html") || trimmed.hasPrefix("<svg") ||
            (trimmed.hasPrefix("<") && trimmed.contains("</")) {
            return .html
        }
        if containsAny(trimmed, ["proxy_pass ", "server_name ", "ssl_certificate ", "location /"]) {
            return .nginx
        }
        if containsAny(trimmed, ["[Unit]", "[Service]", "[Install]", "ExecStart=", "WantedBy="]) {
            return .yaml
        }
        if containsAny(trimmed, ["import SwiftUI", "import Foundation", "@MainActor", "var body: some View", "guard let "]) {
            return .swift
        }
        if containsAny(trimmed, ["border ", "mesh ", "fespace ", "func ", "solve ", "int2d("]) && trimmed.contains("fespace") {
            return .freefem
        }
        if containsAny(trimmed, ["linspace(", "meshgrid(", "fprintf(", "hold on", "xlabel("]) {
            return .matlab
        }
        if containsAny(trimmed, ["def ", "elif ", "import numpy", "import torch", "if __name__ ==", "from "]) &&
            (trimmed.contains("def ") || trimmed.contains("import ")) {
            return .python
        }
        if containsAny(trimmed, ["fn main(", "let mut ", "impl ", "pub struct ", "println!("]) {
            return .rust
        }
        if containsAny(trimmed, ["package main", "func main()", "fmt.Println", "go func("]) {
            return .go
        }
        if containsAny(trimmed, ["#include <", "std::", "int main("]) {
            return .cFamily
        }
        if containsAny(trimmed, ["SELECT ", "INSERT INTO ", "CREATE TABLE ", "ALTER TABLE "]) &&
            containsAny(trimmed.uppercased(), [" FROM ", " WHERE ", " VALUES "]) {
            return .sql
        }
        if containsAny(trimmed, ["const ", "export default", "function ", "console.log(", "=> {"]) {
            return .typescript
        }
        if trimmed.hasPrefix("#!/") || containsAny(trimmed, [
            "sudo ", "apt ", "systemctl ", "curl ", "chmod ", "mkdir ",
            "git ", "docker ", "ufw ", "dig ", "certbot ", "uname ", "ss -"
        ]) {
            return .shell
        }
        let lines = trimmed.components(separatedBy: "\n")
        let yamlLikeLines = lines.prefix(8).filter { line in
            let s = line.trimmingCharacters(in: .whitespaces)
            guard !s.isEmpty, !s.hasPrefix("#"), let colon = s.firstIndex(of: ":") else { return false }
            let key = s[..<colon]
            return !key.isEmpty && key.allSatisfy { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" }
        }
        if yamlLikeLines.count >= 2 { return .yaml }
        return .plain
    }

    private static func containsAny(_ text: String, _ needles: [String]) -> Bool {
        needles.contains { text.contains($0) }
    }

    // MARK: - Highlighting Palette & Tokenizer

    struct Palette {
        let plain: Color
        let keyword: Color
        let command: Color
        let typeName: Color
        let string: Color
        let number: Color
        let comment: Color
        let attribute: Color

        static func resolve(for scheme: ColorScheme) -> Palette {
            if scheme == .dark {
                return Palette(
                    plain: Color(red: 0.90, green: 0.92, blue: 0.96),
                    keyword: Color(red: 1.00, green: 0.52, blue: 0.72),
                    command: Color(red: 0.44, green: 0.86, blue: 0.76),
                    typeName: Color(red: 0.50, green: 0.80, blue: 1.00),
                    string: Color(red: 0.95, green: 0.65, blue: 0.46),
                    number: Color(red: 0.90, green: 0.73, blue: 0.42),
                    comment: Color(red: 0.50, green: 0.56, blue: 0.64),
                    attribute: Color(red: 0.74, green: 0.63, blue: 0.97)
                )
            } else {
                return Palette(
                    plain: Color(red: 0.14, green: 0.16, blue: 0.21),
                    keyword: Color(red: 0.65, green: 0.14, blue: 0.52),
                    command: Color(red: 0.10, green: 0.46, blue: 0.37),
                    typeName: Color(red: 0.11, green: 0.38, blue: 0.68),
                    string: Color(red: 0.72, green: 0.27, blue: 0.11),
                    number: Color(red: 0.62, green: 0.40, blue: 0.02),
                    comment: Color(red: 0.43, green: 0.48, blue: 0.54),
                    attribute: Color(red: 0.38, green: 0.22, blue: 0.68)
                )
            }
        }
    }

    static func highlight(_ source: String, language: Language, scheme: ColorScheme) -> AttributedString {
        let palette = Palette.resolve(for: scheme)
        var base = AttributedString(source)
        base.foregroundColor = palette.plain
        guard !source.isEmpty else { return base }

        let ns = source as NSString
        let fullLength = ns.length
        guard fullLength <= 60_000 else { return base }

        func apply(_ pattern: String, options: NSRegularExpression.Options = [], color: Color, group: Int = 0) {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { return }
            for match in regex.matches(in: source, range: NSRange(location: 0, length: fullLength)) {
                let targetRange = match.range(at: group)
                guard targetRange.location != NSNotFound,
                      let stringRange = Range(targetRange, in: source),
                      let attrRange = Range(stringRange, in: base) else { continue }
                base[attrRange].foregroundColor = color
            }
        }

        // 1. Numbers, versions, ports
        apply(#"\b\d+(?:\.\d+)*\b"#, color: palette.number)

        // 2. Language-specific keywords, commands, flags, keys
        switch language {
        case .shell:
            apply(#"(?:^|[|;&\s])(sudo|apt|apt-get|systemctl|journalctl|curl|wget|chmod|chown|mkdir|rm|cp|mv|cd|ls|cat|echo|export|source|git|docker|ufw|certbot|nginx|dig|ss|uname|tar|unzip|ssh|scp|python3?|npm|pnpm|node)\b"#, options: [.anchorsMatchLines], color: palette.command, group: 1)
            apply(#"\b(if|then|else|elif|fi|for|in|do|done|while|case|esac|function|return|exit|set|local|true|false)\b"#, color: palette.keyword)
            apply(#"(?<=\s)--?[A-Za-z0-9][A-Za-z0-9_-]*"#, color: palette.attribute)
            apply(#"\$[A-Za-z_][A-Za-z0-9_]*|\$\{[^}]+\}"#, color: palette.typeName)

        case .python:
            apply(#"\b(def|class|return|if|elif|else|for|while|in|not|and|or|is|import|from|as|with|try|except|finally|raise|yield|async|await|lambda|pass|break|continue|True|False|None)\b"#, color: palette.keyword)
            apply(#"\b(print|len|range|enumerate|zip|map|filter|sum|min|max|abs|open|dict|list|set|tuple|int|float|str)\b"#, color: palette.command)
            apply(#"@[A-Za-z_][A-Za-z0-9_.]*"#, color: palette.attribute)
            apply(#"(?<=\bdef\s)[A-Za-z_][A-Za-z0-9_]*|(?<=\bclass\s)[A-Za-z_][A-Za-z0-9_]*"#, color: palette.typeName)

        case .swift:
            apply(#"\b(import|struct|class|enum|protocol|extension|actor|func|var|let|if|else|guard|switch|case|default|for|while|in|return|throw|throws|try|async|await|private|public|internal|fileprivate|static|final|override|init|self|Self|some|any|true|false|nil)\b"#, color: palette.keyword)
            apply(#"@[A-Za-z_][A-Za-z0-9_]*"#, color: palette.attribute)
            apply(#"\b[A-Z][A-Za-z0-9_]*\b"#, color: palette.typeName)

        case .javascript, .typescript:
            apply(#"\b(import|export|from|default|const|let|var|function|return|if|else|switch|case|for|while|of|in|new|class|extends|interface|type|async|await|try|catch|finally|throw|true|false|null|undefined)\b"#, color: palette.keyword)
            apply(#"\b[A-Z][A-Za-z0-9_]*\b"#, color: palette.typeName)
            apply(#"\b[a-zA-Z_$][a-zA-Z0-9_$]*(?=\s*\()"#, color: palette.command)

        case .json:
            apply(#""([^"\\]|\\.)*"\s*(?=:)"#, color: palette.typeName)
            apply(#"\b(true|false|null)\b"#, color: palette.keyword)

        case .yaml:
            apply(#"^[\t ]*([A-Za-z0-9_.-]+)(?=\s*[:=])"#, options: [.anchorsMatchLines], color: palette.typeName, group: 1)
            apply(#"^\[[^\]]+\]"#, options: [.anchorsMatchLines], color: palette.keyword)
            apply(#"\b(true|false|yes|no|null|on|off)\b"#, options: [.caseInsensitive], color: palette.keyword)

        case .nginx:
            apply(#"\b(server|location|upstream|http|events|if|return|rewrite)\b"#, color: palette.keyword)
            apply(#"\b(listen|server_name|proxy_pass|proxy_set_header|ssl_certificate|ssl_certificate_key|root|index|include|try_files|add_header|client_max_body_size)\b"#, color: palette.command)
            apply(#"\$[a-z_]+"#, color: palette.attribute)

        case .latex:
            apply(#"\\[A-Za-z]+"#, color: palette.command)
            apply(#"(\$\$|\$|\\\[|\\\]|\\\(|\\\))"#, color: palette.keyword)
            apply(#"\{([^{}]+)\}"#, color: palette.typeName, group: 1)

        case .matlab, .freefem:
            apply(#"\b(function|end|if|elseif|else|for|while|switch|case|otherwise|return|global|border|mesh|fespace|Vh|Wh|solve|problem|int2d|int1d|on|dx|dy|plot|real|int)\b"#, color: palette.keyword)
            apply(#"\b(linspace|meshgrid|zeros|ones|eye|sin|cos|exp|sqrt|norm|abs|disp|fprintf|figure|hold)\b"#, color: palette.command)

        case .cFamily, .rust, .go:
            apply(#"\b(int|float|double|char|void|bool|auto|const|static|struct|class|enum|namespace|template|typename|public|private|protected|return|if|else|for|while|switch|case|break|continue|fn|let|mut|pub|impl|use|mod|match|package|func|defer|go|chan|select|true|false|nullptr|nil)\b"#, color: palette.keyword)
            apply(#"^\s*#[a-zA-Z_]+"#, options: [.anchorsMatchLines], color: palette.attribute)
            apply(#"\b[A-Z][A-Za-z0-9_]*\b"#, color: palette.typeName)

        case .sql:
            apply(#"\b(SELECT|FROM|WHERE|JOIN|LEFT|RIGHT|INNER|OUTER|ON|GROUP|BY|ORDER|HAVING|LIMIT|INSERT|INTO|VALUES|UPDATE|SET|DELETE|CREATE|ALTER|DROP|TABLE|INDEX|VIEW|AS|AND|OR|NOT|NULL|PRIMARY|KEY|DEFAULT|DISTINCT)\b"#, options: [.caseInsensitive], color: palette.keyword)

        case .html, .css:
            apply(#"</?[A-Za-z][A-Za-z0-9-]*"#, color: palette.keyword)
            apply(#"\b[A-Za-z-]+(?=\s*=)"#, color: palette.attribute)
            apply(#"#[0-9A-Fa-f]{3,8}\b"#, color: palette.number)

        case .markdown:
            apply(#"^#{1,6}\s+.*$"#, options: [.anchorsMatchLines], color: palette.keyword)
            apply(#"`[^`\n]+`"#, color: palette.command)
            apply(#"\*\*[^*\n]+\*\*"#, color: palette.typeName)

        case .plain:
            apply(#"\b(if|else|for|while|return|function|def|class|import|from|const|let|var|true|false|null)\b"#, color: palette.keyword)
            apply(#"(?<=\s)--?[A-Za-z0-9_-]+"#, color: palette.attribute)
        }

        // 3. Strings (applied after keywords so string contents stay string-colored; skip JSON keys before ':')
        if language == .json {
            apply(#":\s*("([^"\\]|\\.)*")"#, color: palette.string, group: 1)
        } else if language != .latex {
            apply(#""([^"\\]|\\.)*"|'([^'\\]|\\.)*'"#, color: palette.string)
        }

        // 4. Comments (applied last so comments always override inner keywords/strings)
        switch language {
        case .shell, .python, .yaml, .nginx:
            apply(#"(?:^|(?<=\s))#.*$"#, options: [.anchorsMatchLines], color: palette.comment)
        case .matlab:
            apply(#"%.*$"#, options: [.anchorsMatchLines], color: palette.comment)
        case .latex:
            apply(#"(?<!\\)%.*$"#, options: [.anchorsMatchLines], color: palette.comment)
        case .sql:
            apply(#"--.*$"#, options: [.anchorsMatchLines], color: palette.comment)
        case .html:
            apply(#"<!--[\s\S]*?-->"#, color: palette.comment)
        case .swift, .javascript, .typescript, .cFamily, .rust, .go, .freefem, .css:
            apply(#"//.*$"#, options: [.anchorsMatchLines], color: palette.comment)
            apply(#"/\*[\s\S]*?\*/"#, color: palette.comment)
        default:
            break
        }

        return base
    }
}
