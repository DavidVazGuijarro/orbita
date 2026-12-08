import Foundation

/// Palabras para autocompletar según el lenguaje (además de las del propio archivo).
enum Completions {
    private static func list(_ text: String) -> [String] {
        text.split(whereSeparator: { $0 == " " || $0 == "\n" }).map(String.init)
    }

    private static let php = list("""
        array_key_exists array_keys array_values array_map array_filter array_merge array_search array_slice
        array_splice array_unique array_reverse array_column array_combine array_fill in_array count implode
        explode str_replace str_contains str_starts_with str_ends_with strpos stripos substr strlen strtolower
        strtoupper ucfirst ucwords trim ltrim rtrim sprintf printf number_format nl2br htmlspecialchars
        html_entity_decode strip_tags addslashes json_encode json_decode serialize unserialize isset unset empty
        is_array is_string is_numeric is_int is_null is_bool intval floatval strval boolval date time strtotime
        mktime checkdate date_default_timezone_set microtime file_get_contents file_put_contents file_exists
        is_file is_dir mkdir rmdir unlink rename copy fopen fclose fwrite fread fgets glob scandir basename
        dirname pathinfo realpath header http_response_code session_start session_destroy setcookie
        password_hash password_verify hash md5 sha1 random_bytes random_int bin2hex uniqid filter_var
        preg_match preg_match_all preg_replace preg_split preg_quote mb_strlen mb_substr mb_strtolower
        mb_strtoupper urlencode urldecode rawurlencode base64_encode base64_decode http_build_query
        curl_init curl_setopt curl_exec curl_close curl_error var_dump print_r var_export error_log
        PDO PDOException PDOStatement prepare execute fetch fetchAll fetchColumn lastInsertId
        beginTransaction commit rollBack bindParam bindValue SQLite3 $_GET $_POST $_SESSION $_SERVER
        $_FILES $_COOKIE $_REQUEST $this __construct __DIR__ __FILE__ require_once include_once
        """)

    private static let javascript = list("""
        console log warn error document window querySelector querySelectorAll getElementById
        addEventListener removeEventListener createElement appendChild removeChild classList
        setAttribute getAttribute innerHTML textContent dataset style preventDefault stopPropagation
        fetch then catch finally async await Promise resolve reject JSON stringify parse localStorage
        sessionStorage getItem setItem removeItem setTimeout setInterval clearTimeout clearInterval
        requestAnimationFrame Array Object String Number Boolean Math Date RegExp Map Set WeakMap
        forEach map filter reduce find findIndex some every includes indexOf push pop shift unshift
        slice splice concat join split replace replaceAll trim toLowerCase toUpperCase startsWith
        endsWith padStart keys values entries assign freeze isArray from length undefined null
        export import default function return const let class extends constructor super this new
        """)

    private static let css = list("""
        display flex grid block inline-block none position relative absolute fixed sticky top right bottom
        left width height min-width max-width min-height max-height margin padding border border-radius
        background background-color color font-family font-size font-weight line-height text-align
        text-decoration justify-content align-items align-content flex-direction flex-wrap gap
        grid-template-columns grid-template-rows overflow opacity transform transition animation
        box-shadow z-index cursor content var calc rgba hsl important media keyframes hover focus active
        """)

    private static let swift = list("""
        import struct class enum protocol extension func var let return guard defer switch case default
        String Int Double Float Bool Array Dictionary Set Optional Result Error URL Data Date UUID
        print debugPrint fatalError precondition assert DispatchQueue Task async await MainActor
        Observable ObservableObject Published State Binding Environment View Text Image Button VStack
        HStack ZStack List ForEach NavigationStack NavigationSplitView padding frame foregroundStyle
        """)

    private static let python = list("""
        def class return import from as if elif else for while try except finally with lambda yield
        print len range enumerate zip map filter sorted reversed list dict set tuple str int float bool
        open isinstance hasattr getattr setattr super self None True False append extend items keys values
        """)

    private static let sql = list("""
        SELECT FROM WHERE INSERT INTO VALUES UPDATE SET DELETE CREATE TABLE INDEX DROP ALTER ADD COLUMN
        PRIMARY KEY FOREIGN REFERENCES NOT NULL DEFAULT UNIQUE AUTOINCREMENT INTEGER TEXT REAL BLOB
        JOIN LEFT INNER ON GROUP ORDER BY HAVING LIMIT OFFSET DISTINCT COUNT SUM AVG MIN MAX
        """)

    private static let html = list("""
        html head body title meta link script style div span section article header footer nav main
        aside form input button select option textarea label table thead tbody tr th td ul ol li
        img picture source video audio canvas svg path href src alt class id type name value placeholder
        required disabled checked selected action method target rel charset viewport content
        """)

    static func words(for language: Language) -> [String] {
        switch language {
        case .php: return php + html
        case .javascript, .typescript: return javascript
        case .css: return css
        case .html: return html + css
        case .swift: return swift
        case .python: return python
        case .sql: return sql
        case .kotlin: return list("fun val var class object interface override private suspend return when listOf mapOf println")
        default: return []
        }
    }
}
