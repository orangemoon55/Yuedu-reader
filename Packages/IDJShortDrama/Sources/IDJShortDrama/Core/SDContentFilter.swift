// SPDX-License-Identifier: GPL-3.0-only
// Video-only immutable seed rules from iDuanJu ContentFilterStore.swift; no shared defaults/UI.
import Foundation

struct SDVideoFilterRules {
    var cjk: [String]
    var latin: [String]
    var nonConsent: [String]
    /// nil when `latin` is empty — an empty alternation would match every string.
    let latinRegex: NSRegularExpression?

    init(cjk: [String], latin: [String], nonConsent: [String]) {
        self.cjk = cjk
        self.latin = latin
        self.nonConsent = nonConsent
        let alt = latin
            .map { NSRegularExpression.escapedPattern(for: $0).replacingOccurrences(of: " ", with: "\\s+") }
            .joined(separator: "|")
        latinRegex = alt.isEmpty ? nil
            : try? NSRegularExpression(pattern: "(?<![a-z0-9])(" + alt + ")(?![a-z0-9])", options: [.caseInsensitive])
    }

    /// Anything tagged or titled as involving minors is dropped.
    func blocks(_ texts: [String]) -> Bool {
        for t in texts where !t.isEmpty {
            let s = t.replacingOccurrences(of: "-", with: " ").replacingOccurrences(of: "_", with: " ")
            if cjk.contains(where: { s.localizedCaseInsensitiveContains($0) }) { return true }
            if let latinRegex, latinRegex.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil { return true }
        }
        return false
    }

    /// Same rule as Android `Huangguo.blocked`: the minors list plus non-consent themes.
    func blocksWithTheme(_ texts: [String]) -> Bool {
        if blocks(texts) { return true }
        return texts.contains { t in
            !t.isEmpty && nonConsent.contains { !$0.isEmpty && t.localizedCaseInsensitiveContains($0) }
        }
    }
}

enum SDContentFilter {
    static let defaultCJK: [String] = ["未成年", "幼女", "幼童", "幼儿", "幼児", "儿童", "兒童", "萝莉", "蘿莉", "ロリ", "ショタ", "正太", "小学生", "小學生",
                                       "中学生", "中學生", "初中", "女子中学", "女子小学", "童女", "炼铜", "煉銅", "女高中生", "高中生", "女子校生", "女子高生", "女子中学生", "学生妹", "學生妹", "JK制服"]
    static let defaultLatin: [String] = ["loli", "lolis", "lolicon", "shota", "shotacon", "toddler", "toddlers", "underage", "under age", "preteen", "pre teen",
                                         "child", "children", "kid", "kids", "minor", "minors", "jailbait", "elementary school", "middle school", "junior high",
                                         "schoolgirl", "schoolgirls", "school girl", "school girls", "schoolboy", "school boy", "jk", "jc", "teen", "teens", "age regression", "high school girl", "highschool girl", "joshikousei", "joshi kousei", "jogakusei", "jogakuin", "joshikou", "joshi chuugakusei", "little girl", "little boy"]
    static let defaultNonConsent: [String] = ["强奸", "強姦", "强暴", "強暴", "迷奸", "迷姦", "轮奸", "輪姦", "下药", "下藥", "迷药", "迷藥", "催眠", "胁迫", "脅迫", "强迫", "強迫", "被迫",
                                              "肉偿", "肉償", "凌辱", "侵犯", "猥亵", "猥褻", "非自愿", "囚禁", "绑架", "綁架", "偷拍", "盗摄", "醉奸", "睡奸", "性奴", "调教", "調教", "rape", "forced", "drugged", "hypno"]
    static let rules = SDVideoFilterRules(cjk: defaultCJK, latin: defaultLatin, nonConsent: defaultNonConsent)
    static func blocks(_ values: [String]) -> Bool { rules.blocksWithTheme(values) }
}
